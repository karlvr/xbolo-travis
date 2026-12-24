#!/usr/bin/env python3
"""Plays other goals from the decision points of recorded games, and scores
each goal by what the first player won in the next minutes.

A simulated game is deterministic: the same seed and the same robots give the
same game. So a game that runs again with the same seed reaches each
decision of the first robot in the same situation. This tool replays games
that ran with XBDECISIONS=1 (for example by duel.py with --vary-starts) up
to chosen decisions, and from each one plays the robot's own goal and up to
two other goals that the decision record lists. The environment variable
XBFORCEGOAL makes the first robot take the other goal at that tick
(ForcedGoal in DecisionLog.swift). The opponent keeps its own play.

Each branch runs for --window ticks after the decision (default 6000, two
minutes). Its score is:

    pillbox takes - pillbox losses + armour shot off pillboxes / 15 - 0.5 * deaths

over the window, from the events of the first player. The tool also checks
that the branch of the robot's own goal repeats the play of the recorded
game up to the end of the window.

Usage:
  Simulator/branch.py --sim SIM --robot BUNDLE --runs DIR [--points N] [--jobs N] [--out DIR]

DIR is the output folder of duel.py. The robot bundle must be the one that
played both sides of the recorded duels.
"""
import argparse
import collections
import concurrent.futures
import json
import os
import random
import subprocess
import sys
import time

# The goal kinds that a test can force, and the option group of each.
GROUPS = {"enemyBase": "enemyBases", "neutralBase": "neutralBases", "pill": "pills", "refuel": "refuel"}


def read_events(path, last_tick=None):
    """Returns the events of events.jsonl at `path` up to `last_tick`."""
    out = []
    with open(path) as f:
        for line in f:
            event = json.loads(line)
            if last_tick is not None and event["tick"] > last_tick:
                break
            out.append(event)
    return out


def state_at(events, tick):
    """Returns the owners and armour of the pillboxes, the owners of the
    bases and the deaths of the first player at `tick`, from `events`."""
    owners, armour, bases = {}, {}, {}
    deaths = 0
    for e in events:
        if e["tick"] > tick:
            break
        kind = e["event"]
        if kind == "pill":
            owners[e["pill"]] = e["owner"]
        elif kind == "pillstate":
            armour[e["pill"]] = e["armour"]
        elif kind == "base":
            bases[e["base"]] = e["owner"]
        elif kind == "death":
            deaths += 1
    return owners, armour, bases, deaths


def ours(owner):
    return owner in ("friendly", "carried")


def score(events, start, end):
    """Returns the score of the window from `start` to `end` and its parts."""
    o0, a0, b0, d0 = state_at(events, start)
    o1, a1, b1, d1 = state_at(events, end)
    takes = sum(1 for p in o1 if ours(o1[p]) and not ours(o0.get(p, "neutral")))
    losses = sum(1 for p in o1 if not ours(o1[p]) and ours(o0.get(p, "neutral")))
    knocked = 0
    for p, before in a0.items():
        after = a1.get(p, before)
        if not ours(o0.get(p, "neutral")) and not ours(o1.get(p, "neutral")) and before >= 0 and after >= 0:
            knocked += max(0, before - after)
    deaths = d1 - d0
    bases = sum(1 for b in b1.values() if b == "friendly") - sum(1 for b in b0.values() if b == "friendly")
    total = takes - losses + knocked / 15 - 0.5 * deaths
    return {"score": round(total, 3), "takes": takes, "losses": losses, "knocked": knocked, "deaths": deaths,
            "bases": bases}


# The rules after which the robot must refuel: another goal ends at once.
REFUEL_RULES = {"retreat", "pillDelivery", "parkForShells", "park", "topUp"}

# The shells below which the robot does not raid a base (kLowShellsThreshold).
LOW_SHELLS = 5


def alternatives(record, null=False):
    """Returns the forced goals to compare at a decision: the robot's own
    goal first, as None, then up to two other goals of other kinds that the
    robot could choose in the situation, each as (label, XBFORCEGOAL kind,
    target). With `null`, a last branch forces the robot's own goal again,
    which only plans its path anew."""
    goal = record["goal"]
    options = record["options"]
    s = record["situation"]
    out = [("own " + goal["kind"], None, goal.get("target"))]
    picks = []
    # A live pillbox needs the armour and the shells for an attack.
    live = [p for p in options.get("pills", []) if not p.get("blocked") and (s["readyForPills"] or p["armour"] == 0)]
    if live and goal["kind"] != "pill":
        best = min(live, key=lambda p: p["cost"])
        picks.append(("pill", "pill", best["id"]))
    open_enemy = [b for b in options.get("enemyBases", []) if not b.get("covered") and not b.get("blocked")]
    if open_enemy and goal["kind"] != "enemyBase" and s["shells"] > LOW_SHELLS:
        best = min(open_enemy, key=lambda b: b["cost"])
        picks.append(("enemyBase", "base", best["id"]))
    refuel = options.get("refuel", [])
    if refuel and goal["kind"] != "refuel" and (s["armour"] < 30 or s["shells"] < 30):
        picks.append(("refuel", "refuel", refuel[0]["id"]))
    neutral = [b for b in options.get("neutralBases", []) if not b.get("blocked")]
    if neutral and goal["kind"] != "neutralBase":
        best = min(neutral, key=lambda b: b["cost"])
        picks.append(("neutralBase", "base", best["id"]))
    out += picks[:2]
    if null and goal["kind"] in GROUPS and goal.get("target") is not None:
        kind = {"enemyBase": "base", "neutralBase": "base"}.get(goal["kind"], goal["kind"])
        out.append(("null", kind, goal["target"]))
    return out


def forced_duration(folder):
    """Returns the ticks for which the forced goal of a branch lasted, until
    the next decision, or None when the robot did not take it."""
    records = [json.loads(line) for line in open(os.path.join(folder, "events.jsonl")) if '"event":"decision"' in line]
    for i, record in enumerate(records):
        if record.get("rule") == "forced":
            return records[i + 1]["tick"] - record["tick"] if i + 1 < len(records) else 10 ** 9
    return None


def choose_points(runs_dir, count, low, high, rng):
    """Returns up to `count` decision points: (run folder, record), at most
    two per game and a minute apart, between minutes `low` and `high`."""
    by_run = []
    seeds = set()
    for name in sorted(os.listdir(runs_dir)):
        path = os.path.join(runs_dir, name, "events.jsonl")
        # With one robot on both sides, the "ab" and "ba" duels of a seed
        # are the same game, so each seed counts once.
        seed = name.split("-")[-1]
        if not os.path.exists(path) or seed in seeds:
            continue
        seeds.add(seed)
        records = [e for e in read_events(path) if e["event"] == "decision"
                   and low <= e["situation"]["minute"] < high and e["goal"]["kind"] in GROUPS
                   and e.get("rule") not in REFUEL_RULES and len(alternatives(e)) > 1]
        if records:
            by_run.append((os.path.join(runs_dir, name), records))
    rng.shuffle(by_run)
    points = []
    for run, records in by_run:
        chosen = []
        for record in rng.sample(records, len(records)):
            if all(abs(record["tick"] - other["tick"]) >= 3000 for other in chosen):
                chosen.append(record)
            if len(chosen) == 2:
                break
        points += [(run, r) for r in chosen]
        if len(points) >= count:
            break
    return points[:count]


def run_branch(sim, robot, scenario, seed, vary_starts, record, forced, window, out_dir):
    """Plays one branch and returns its folder and wall time."""
    os.makedirs(out_dir, exist_ok=True)
    end = record["tick"] + window
    command = [sim, "--scenario", scenario, "--seed", str(seed), "--out", out_dir, "--opponents", "1",
               "--robot", robot, "--opponent-robot", robot, "--game-type", "tournament", "--ticks", str(end + 1),
               "--trace-every", "1000000"]
    if vary_starts:
        command.append("--vary-starts")
    env = dict(os.environ, XBDECISIONS="1", XBOPPONENTFORCEGOAL="")
    env.pop("XBFORCEGOAL", None)
    if forced:
        env["XBFORCEGOAL"] = f"{record['gameTick']}:{forced[0]}:{forced[1]}"
    started = time.time()
    subprocess.run(command, capture_output=True, text=True, env=env)
    return out_dir, time.time() - started


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--sim", required=True, help="the xbolo-sim tool that played the recorded games")
    p.add_argument("--robot", required=True, help="the robot bundle that played both sides")
    p.add_argument("--runs", required=True, help="the output folder of duel.py, with XBDECISIONS=1")
    p.add_argument("--scenario", default=os.path.join(os.path.dirname(os.path.abspath(__file__)), "Scenarios",
                                                       "everard-duel-long.json"))
    p.add_argument("--points", type=int, default=20, help="the number of decision points (default 20)")
    p.add_argument("--from-minute", type=float, default=3)
    p.add_argument("--to-minute", type=float, default=10)
    p.add_argument("--window", type=int, default=6000, help="the ticks of each branch (default 6000)")
    p.add_argument("--jobs", type=int, default=os.cpu_count() or 4)
    p.add_argument("--out", required=True, help="the folder for the branches")
    p.add_argument("--random-seed", type=int, default=1)
    p.add_argument("--no-vary-starts", action="store_true", help="the recorded games ran without --vary-starts")
    p.add_argument("--null", action="store_true",
                   help="also force the robot's own goal again, to see how much a new path plan alone changes")
    p.add_argument("--min-hold", type=int, default=250,
                   help="the ticks that a forced goal must last to count (default 250, 5 seconds)")
    args = p.parse_args()

    rng = random.Random(args.random_seed)
    points = choose_points(args.runs, args.points, args.from_minute, args.to_minute, rng)
    jobs = []
    for i, (run, record) in enumerate(points):
        # In a "ba" duel the first player is robot B. With one robot on both
        # sides, the game is the same as an "ab" duel of the seed.
        seed = int(os.path.basename(run).split("-")[-1])
        for label, kind, target in alternatives(record, args.null):
            forced = (kind, target) if kind else None
            folder = os.path.join(args.out, f"p{i:02d}-{label.replace(' ', '_')}")
            jobs.append((i, run, record, seed, label, forced, folder))

    def play(job):
        i, run, record, seed, label, forced, folder = job
        folder, seconds = run_branch(args.sim, args.robot, args.scenario, seed, not args.no_vary_starts, record, forced,
                                     args.window, folder)
        return job, seconds

    results = collections.defaultdict(dict)
    times = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as pool:
        for (i, run, record, seed, label, forced, folder), seconds in pool.map(play, jobs):
            times.append((record["tick"] + args.window, seconds))
            end = record["tick"] + args.window
            events = read_events(os.path.join(folder, "events.jsonl"), end)
            result = score(events, record["tick"], end)
            if forced is not None:
                result["held"] = forced_duration(folder)
            if forced is None:
                # The robot's own goal repeats the play of the recorded game
                # before the last tick of the branch. The decision records
                # can differ between builds of the robot.
                def play_events(path):
                    return [e for e in read_events(path, end - 1) if e["event"] != "decision"]
                result["repeats"] = play_events(os.path.join(run, "events.jsonl")) == play_events(
                    os.path.join(folder, "events.jsonl"))
            trace = os.path.join(folder, "trace.jsonl")
            if os.path.exists(trace):
                os.remove(trace)
            results[i][label] = result

    print(f"{len(points)} decision points, {len(jobs)} branches of {args.window} ticks")

    differs = compared = repeats = 0
    margins = []
    nulls = []
    held = [r["held"] for b in results.values() for label, r in b.items() if label not in ("null",) and "held" in r]
    for i, (run, record) in enumerate(points):
        branch = results[i]
        own_label = next(label for label in branch if label.startswith("own"))
        own = branch[own_label]["score"]
        repeats += 1 if branch[own_label].get("repeats") else 0
        if "null" in branch:
            nulls.append(abs(branch["null"]["score"] - own))
        others = {label: r for label, r in branch.items() if label not in (own_label, "null")
                  and r.get("held") is not None and r["held"] >= args.min_hold}
        if others:
            compared += 1
            top_label = max(others, key=lambda label: others[label]["score"])
            if others[top_label]["score"] > own:
                differs += 1
                margins.append(others[top_label]["score"] - own)

        def cell(label, r):
            hold = "" if "held" not in r else (" not taken" if r["held"] is None else f" held {r['held']}")
            return (f"{label} {r['score']:+.2f} (t{r['takes']} l{r['losses']} k{r['knocked']} d{r['deaths']} "
                    f"b{r['bases']:+d}{hold})")
        print(f"p{i:02d} {os.path.basename(run)} minute {record['situation']['minute']:.1f} "
              f"rule {record.get('rule', '-')}: " + "  ".join(cell(label, r) for label, r in branch.items()))
    print(f"\nThe own branch repeats the play of the recorded game in {repeats} of {len(points)} points")
    if held:
        kept = sum(1 for h in held if h is not None and h >= args.min_hold)
        print(f"Forced goals that lasted {args.min_hold} ticks or more: {kept} of {len(held)}")
    print(f"Points with another goal that lasted: {compared}. In {differs} of them another goal scores higher than "
          "the robot's own" + (f", by {sum(margins) / len(margins):.2f} on average" if margins else ""))
    if nulls:
        print(f"Null branches (the own goal forced again): the score differs from the own branch in "
              f"{sum(1 for n in nulls if n > 0)} of {len(nulls)}, by {sum(nulls) / len(nulls):.2f} on average")
    totals = collections.defaultdict(list)
    for branch in results.values():
        for label, r in branch.items():
            if "held" in r and (r["held"] is None or r["held"] < args.min_hold) and label != "null":
                continue
            totals["own" if label.startswith("own") else label].append(r["score"])
    print("Mean score by branch (forced goals that lasted): "
          + ", ".join(f"{k} {sum(v) / len(v):+.2f} (n={len(v)})" for k, v in totals.items()))
    rate = sum(t for t, _ in times) / sum(s for _, s in times)
    print(f"Wall time: {sum(s for _, s in times):.0f} s in all, {rate:.0f} ticks a second per branch, "
          f"{args.window / rate:.1f} s for the window alone")


if __name__ == "__main__":
    sys.exit(main())
