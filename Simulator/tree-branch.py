#!/usr/bin/env python3
"""Plays a short trip for trees, and no trip, from the decision points of
recorded games, and scores each by what the first player held in the next
minutes.

A simulated game is deterministic, so a game that runs again with the same
seed reaches each decision of the first robot in the same situation (see
branch.py). This tool chooses decisions at which the decision record says
that a trip for trees is possible ("treeStock" in the options: the tank is
ready for a trip, and a path to safe forest is short: "trip"). From each decision it plays two
branches:

- own: the robot's own goal;
- trees: XBFORCEGOAL=<tick>:trees:<trees> makes the robot start a trip to
  the nearest safe forest for that many trees.

The score of a branch over a window of W ticks after the decision is the
mean over the window of the pillboxes of the first player minus those of the
opponent ("pills") and the same for bases ("bases"), and the deaths of the
first player in the window. The tool gives these after each of the --windows.

Each point goes as one line of JSON to points.jsonl in --out, with the
situation and the options of the decision record and the scores of both
branches, so that other tools can look for the situations in which a trip
helps.

Usage:
  Simulator/tree-branch.py --sim SIM --robot BUNDLE --runs DIR [--points N] [--out DIR]

DIR holds recorded games, one folder for each seed whose name ends in
"-<seed>", played with XBDECISIONS=1 and --vary-starts by the same robot on
both sides.
"""
import argparse
import concurrent.futures
import json
import os
import random
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from branch import read_events, REFUEL_RULES  # noqa: E402


def window_holdings(events, start, end):
    """Returns the mean pillboxes and bases of the first player minus those of
    the opponent from `start` to `end`, and its deaths in that time."""
    pills, bases = {}, {}
    totals = {"pills": 0.0, "bases": 0.0}
    deaths = 0
    last = start

    def add(dt):
        if dt <= 0:
            return
        totals["pills"] += (sum(o in ("friendly", "carried") for o in pills.values())
                            - sum(o == "hostile" for o in pills.values())) * dt
        totals["bases"] += (sum(o == "friendly" for o in bases.values())
                            - sum(o == "hostile" for o in bases.values())) * dt

    for e in events:
        tick = e["tick"]
        if tick > end:
            break
        kind = e["event"]
        if kind not in ("pill", "base", "death"):
            continue
        if tick > start:
            add(tick - last)
            last = tick
        if kind == "pill":
            pills[e["pill"]] = e["owner"]
        elif kind == "base":
            bases[e["base"]] = e["owner"]
        elif tick > start:
            deaths += 1
    add(end - last)
    span = end - start
    return {"pills": round(totals["pills"] / span, 4), "bases": round(totals["bases"] / span, 4), "deaths": deaths}


def choose_points(runs_dir, count, low, high, below, rng, enemy_within=None, skip_goals=()):
    """Returns up to `count` points (run folder, record): decisions between
    minutes `low` and `high` at which a trip for trees is possible, the tank
    has fewer than `below` trees and the robot chose another goal, not one
    of `skip_goals`. With `enemy_within`, an enemy tank must be at most that
    many tiles away. At most two points come from each game, two minutes
    apart."""
    by_run = []
    for name in sorted(os.listdir(runs_dir)):
        path = os.path.join(runs_dir, name, "events.jsonl")
        if not os.path.exists(path):
            continue
        records = []
        for e in read_events(path):
            if e["event"] != "decision":
                continue
            stock = e["options"].get("treeStock", {})
            if (low <= e["situation"]["minute"] < high and stock.get("ready") and "trip" in stock
                    and e["situation"]["trees"] < below and e["goal"]["kind"] != "trees"
                    and e.get("rule") not in REFUEL_RULES and e["goal"]["kind"] not in skip_goals
                    and (enemy_within is None or float(e["situation"].get("enemyDistance", 1e9)) <= enemy_within)):
                records.append(e)
        if records:
            by_run.append((os.path.join(runs_dir, name), records))
    rng.shuffle(by_run)
    points = []
    for run, records in by_run:
        chosen = []
        for record in rng.sample(records, len(records)):
            if all(abs(record["tick"] - other["tick"]) >= 6000 for other in chosen):
                chosen.append(record)
            if len(chosen) == 2:
                break
        points += [(run, r) for r in chosen]
    rng.shuffle(points)
    return points[:count]


def run_branch(sim, robot, scenario, seed, record, forced, ticks, out_dir, params):
    """Plays one branch to `ticks` and returns its folder."""
    os.makedirs(out_dir, exist_ok=True)
    command = [sim, "--scenario", scenario, "--seed", str(seed), "--out", out_dir, "--opponents", "1",
               "--robot", robot, "--opponent-robot", robot, "--game-type", "tournament", "--ticks", str(ticks + 1),
               "--trace-every", "1000000", "--vary-starts"]
    env = dict(os.environ, XBDECISIONS="1", XBOPPONENTFORCEGOAL="")
    env.pop("XBFORCEGOAL", None)
    if params:
        env["XBTAKEPARAMS"] = params
        env["XBOPPONENTTAKEPARAMS"] = params
    if forced:
        env["XBFORCEGOAL"] = f"{record['gameTick']}:trees:{forced}"
    subprocess.run(command, capture_output=True, text=True, env=env)
    trace = os.path.join(out_dir, "trace.jsonl")
    if os.path.exists(trace):
        os.remove(trace)
    return out_dir


def trip_of(folder):
    """Returns the ticks from the forced decision to the next decision, and the
    trees at that next decision, or None when the robot did not start the
    trip."""
    records = [json.loads(line) for line in open(os.path.join(folder, "events.jsonl")) if '"event":"decision"' in line]
    for i, record in enumerate(records):
        if record.get("rule") == "forced":
            if i + 1 >= len(records):
                return {"ticks": None, "trees": None}
            after = records[i + 1]
            return {"ticks": after["tick"] - record["tick"], "trees": after["situation"]["trees"]}
    return None


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--sim", required=True)
    p.add_argument("--robot", required=True)
    p.add_argument("--runs", required=True, help="the folder of recorded games")
    p.add_argument("--params", help="the XBTAKEPARAMS file of both robots in the recorded games")
    p.add_argument("--scenario", default=os.path.join(os.path.dirname(os.path.abspath(__file__)), "Scenarios",
                                                       "everard-duel-long.json"))
    p.add_argument("--points", type=int, default=200)
    p.add_argument("--from-minute", type=float, default=3)
    p.add_argument("--to-minute", type=float, default=22)
    p.add_argument("--below", type=int, default=32, help="choose points with fewer trees than this (default 32)")
    p.add_argument("--trees", type=int, default=32, help="the trees that the forced trip gets (default 32)")
    p.add_argument("--windows", default="15000,30000", help="the score windows in ticks (default 5 and 10 minutes)")
    p.add_argument("--enemy-within", type=float, help="choose points with an enemy tank at most this many tiles away")
    p.add_argument("--skip-goals", default="", help="goal kinds, separated by commas, at which no point is chosen")
    p.add_argument("--jobs", type=int, default=os.cpu_count() or 4)
    p.add_argument("--out", required=True)
    p.add_argument("--random-seed", type=int, default=1)
    args = p.parse_args()

    windows = [int(w) for w in args.windows.split(",")]
    rng = random.Random(args.random_seed)
    points = choose_points(args.runs, args.points, args.from_minute, args.to_minute, args.below, rng,
                           args.enemy_within, tuple(g for g in args.skip_goals.split(",") if g))
    os.makedirs(args.out, exist_ok=True)
    jobs = []
    for i, (run, record) in enumerate(points):
        seed = int(os.path.basename(run).split("-")[-1])
        for label, forced in (("own", None), ("trees", args.trees)):
            jobs.append((i, run, record, seed, label, forced, os.path.join(args.out, f"p{i:03d}-{label}")))

    def play(job):
        i, run, record, seed, label, forced, folder = job
        run_branch(args.sim, args.robot, args.scenario, seed, record, forced, record["tick"] + max(windows), folder,
                   args.params)
        return job

    started = time.time()
    branches = {}
    with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as pool:
        for i, run, record, seed, label, forced, folder in pool.map(play, jobs):
            events = read_events(os.path.join(folder, "events.jsonl"))
            scores = {str(w): window_holdings(events, record["tick"], record["tick"] + w) for w in windows}
            branches.setdefault(i, {})[label] = {"scores": scores, "trip": trip_of(folder) if forced else None}

    with open(os.path.join(args.out, "points.jsonl"), "w") as out:
        for i, (run, record) in enumerate(points):
            line = {"point": i, "run": os.path.basename(run), "tick": record["tick"], "goal": record["goal"],
                    "rule": record.get("rule"), "situation": record["situation"], "options": record["options"],
                    "own": branches[i]["own"], "trees": branches[i]["trees"]}
            out.write(json.dumps(line) + "\n")

    started_trips = [b["trees"] for b in branches.values() if b["trees"]["trip"] is not None]
    print(f"{len(points)} points, {len(jobs)} branches in {time.time() - started:.0f} s. "
          f"The forced trip started in {len(started_trips)} of {len(points)}")
    for w in windows:
        diffs = {k: [] for k in ("pills", "bases", "deaths")}
        for b in branches.values():
            if b["trees"]["trip"] is None:
                continue
            for k in diffs:
                diffs[k].append(b["trees"]["scores"][str(w)][k] - b["own"]["scores"][str(w)][k])
        n = len(diffs["pills"])
        if not n:
            continue
        parts = []
        for k, values in diffs.items():
            mean = sum(values) / n
            error = (sum((v - mean) ** 2 for v in values) / max(1, n - 1) / n) ** 0.5
            parts.append(f"{mean:+.3f} ± {error:.3f} {k}")
        print(f"Trip minus own over {w / 3000:.0f} minutes (n={n}): " + ", ".join(parts))


if __name__ == "__main__":
    sys.exit(main())
