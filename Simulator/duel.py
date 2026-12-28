#!/usr/bin/env python3
"""Plays duels between two robots and prints the totals of each robot.

Each seed runs twice: once with robot A as the first player and B as the
opponent, and once the other way round. The second player of a duel tends to
hold more bases, so only a duel in both directions compares two robots
fairly. The totals are the deaths of each robot and the bases that each
holds at the end.

The tool deletes the trace of each duel after the duel, because 256 traces
take about 1.6 GB. Give --keep-traces to keep them.

The bases at the end of one duel vary much, so the tool also prints the
mean difference per game between A and B of the bases that each held over
the whole game, with its standard error.

Usage:
  Simulator/duel.py --a PATH [--b PATH] [--scenario FILE] [--seeds N] [--game-type TYPE]
"""
import argparse
import concurrent.futures
import json
import math
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import gamestats  # noqa: E402


def build_sim():
    out = subprocess.run([os.path.join(HERE, "build.sh")], capture_output=True, text=True)
    if out.returncode != 0:
        raise SystemExit(out.stdout + out.stderr)
    return out.stdout.strip().splitlines()[-1]


def robot_environment(first_env, second_env):
    """Returns the environment of a simulator process in which the first
    robot gets the variables `first_env` and the opponent gets `second_env`.
    The simulator gives the opponent the variable XBOPPONENT<name> in place
    of XB<name>, and an empty value removes the variable for the opponent."""
    env = dict(os.environ)
    for name in set(first_env) | set(second_env):
        env.pop(name, None)
        if name in first_env:
            env[name] = first_env[name]
        env["XBOPPONENT" + name[2:]] = second_env.get(name, "")
    return env


def run_one(sim, first, second, scenario, seed, run_dir, game_type, keep_trace, hidden_mines=False,
            vary_starts=False, env=None):
    """Plays one duel and returns (first deaths, first bases, second deaths,
    second bases, the holdings of the first player). The holdings
    (`gamestats.holdings`) also give the builder deaths of each player as
    `builderDeaths` and `otherBuilderDeaths`."""
    os.makedirs(run_dir, exist_ok=True)
    command = [sim, "--scenario", scenario, "--seed", str(seed), "--out", run_dir, "--opponents", "1"]
    if first:
        command += ["--robot", first]
    if second:
        command += ["--opponent-robot", second]
    if game_type:
        command += ["--game-type", game_type]
    if hidden_mines:
        command += ["--hidden-mines"]
    if vary_starts:
        command += ["--vary-starts"]
    subprocess.run(command, capture_output=True, text=True, env=env)
    if not keep_trace:
        trace = os.path.join(run_dir, "trace.jsonl")
        if os.path.exists(trace):
            os.remove(trace)
    with open(os.path.join(run_dir, "summary.json")) as f:
        summary = json.load(f)
    with open(os.path.join(run_dir, "opponent-1.json")) as f:
        opponent = json.load(f)
    stats = gamestats.holdings(run_dir, summary["ticks"])
    stats["builderDeaths"] = summary.get("builderDeaths", 0)
    stats["otherBuilderDeaths"] = opponent.get("builderDeaths", 0)
    return summary["deaths"], summary["bases"]["friendly"], opponent["deaths"], summary["bases"]["hostile"], stats


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--sim", help="the xbolo-sim tool (default: build it with build.sh)")
    p.add_argument("--a", help="the bundle of robot A (default: the Standard Autopilot next to the tool)")
    p.add_argument("--b", help="the bundle of robot B (default: the Standard Autopilot next to the tool)")
    p.add_argument("--scenario", default=os.path.join(HERE, "Scenarios", "everard-duel.json"),
                   help="the scenario to play (default: Scenarios/everard-duel.json)")
    p.add_argument("--a-env", action="append", default=[], metavar="NAME=VALUE",
                   help="a variable such as XBSTYLE or XBTAKEPARAMS for robot A only, on both sides")
    p.add_argument("--b-env", action="append", default=[], metavar="NAME=VALUE",
                   help="a variable such as XBSTYLE or XBTAKEPARAMS for robot B only, on both sides")
    p.add_argument("--seeds", type=int, default=32, help="the number of seeds (default 32)")
    p.add_argument("--first-seed", type=int, default=101, help="the first seed (default 101)")
    p.add_argument("--out", help="the folder for the runs (default: a new temporary folder)")
    p.add_argument("--jobs", type=int, default=os.cpu_count() or 4, help="the number of runs at the same time")
    p.add_argument("--game-type", choices=["open", "tournament", "strict"],
                   help="the game type (default: the scenario's type)")
    p.add_argument("--keep-traces", action="store_true", help="keep the trace of each duel")
    p.add_argument("--hidden-mines", action="store_true", help="hide the mines of other players")
    p.add_argument("--vary-starts", action="store_true", help="move each start by a few sea tiles, by the seed")
    args = p.parse_args()

    sim = args.sim or build_sim()
    out_dir = args.out or tempfile.mkdtemp(prefix="xbolo-duels-")
    seeds = range(args.first_seed, args.first_seed + args.seeds)
    jobs = [(seed, "ab") for seed in seeds] + [(seed, "ba") for seed in seeds]

    a_env = dict(item.split("=", 1) for item in args.a_env)
    b_env = dict(item.split("=", 1) for item in args.b_env)
    for name in list(a_env) + list(b_env):
        if not name.startswith("XB") or name.startswith("XBOPPONENT"):
            p.error(f"{name}: give a robot variable that starts with XB, such as XBSTYLE")

    def play(job):
        seed, order = job
        first, second = (args.a, args.b) if order == "ab" else (args.b, args.a)
        env = None
        if a_env or b_env:
            env = robot_environment(a_env, b_env) if order == "ab" else robot_environment(b_env, a_env)
        return order, run_one(sim, first, second, args.scenario, seed, os.path.join(out_dir, f"{order}-{seed}"),
                              args.game_type, args.keep_traces, args.hidden_mines, args.vary_starts, env)

    totals = {"A": [0, 0], "B": [0, 0]}
    end_differences = []
    held_differences = []
    pill_differences = []
    defended_differences = []
    # The losses and the base cover of each robot in each duel. In a duel, the
    # takes of the first player are the losses of the second.
    losses = {"A": [], "B": []}
    cover = {"A": [], "B": []}
    builders = {"A": [], "B": []}
    with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as pool:
        for order, (d1, b1, d2, b2, stats) in pool.map(play, jobs):
            a, b = ("A", "B") if order == "ab" else ("B", "A")
            totals[a][0] += d1
            totals[a][1] += b1
            totals[b][0] += d2
            totals[b][1] += b2
            sign = 1 if order == "ab" else -1
            end_differences.append(sign * (b1 - b2))
            held_differences.append(sign * stats["bases"])
            pill_differences.append(sign * stats["pills"])
            defended_differences.append(sign * stats["defended"])
            losses[a].append((stats["baseLosses"], stats["pillLosses"]))
            losses[b].append((stats["baseTakes"], stats["pillTakes"]))
            cover[a].append(stats["cover"])
            cover[b].append(stats["otherCover"])
            builders[a].append(stats["builderDeaths"])
            builders[b].append(stats["otherBuilderDeaths"])

    print(f"{len(jobs)} duels. Runs in {out_dir}")
    for name in ("A", "B"):
        deaths, bases = totals[name]
        print(f"{name}: {deaths} deaths, {bases} bases held at the end")
    end_mean, end_error = gamestats.mean_and_error(end_differences)
    held_mean, held_error = gamestats.mean_and_error(held_differences)
    pill_mean, pill_error = gamestats.mean_and_error(pill_differences)
    defended_mean, defended_error = gamestats.mean_and_error(defended_differences)
    print(f"A minus B per game: {defended_mean:+.2f} ± {defended_error:.2f} defended bases held over the game "
          f"(bases that a pillbox of the owner covers)")
    print(f"A minus B per game: {end_mean:+.2f} ± {end_error:.2f} bases at the end, "
          f"{held_mean:+.2f} ± {held_error:.2f} bases held over the game, "
          f"{pill_mean:+.2f} ± {pill_error:.2f} pillboxes held over the game")
    base_loss = [a[0] - b[0] for a, b in zip(losses["A"], losses["B"])]
    pill_loss = [a[1] - b[1] for a, b in zip(losses["A"], losses["B"])]
    per_game = {name: [sum(x[k] for x in losses[name]) / len(losses[name]) for k in (0, 1)] for name in ("A", "B")}
    base_mean, base_error = gamestats.mean_and_error(base_loss)
    loss_mean, loss_error = gamestats.mean_and_error(pill_loss)
    print(f"Lost per game: A {per_game['A'][0]:.2f} bases and {per_game['A'][1]:.2f} pillboxes, "
          f"B {per_game['B'][0]:.2f} and {per_game['B'][1]:.2f}; A minus B {base_mean:+.2f} ± {base_error:.2f} bases, "
          f"{loss_mean:+.2f} ± {loss_error:.2f} pillboxes")
    builder_mean, builder_error = gamestats.mean_and_error([a - b for a, b in zip(builders["A"], builders["B"])])
    print(f"Builders lost per game: A {sum(builders['A']) / len(builders['A']):.2f}, "
          f"B {sum(builders['B']) / len(builders['B']):.2f}; A minus B {builder_mean:+.2f} ± {builder_error:.2f}")
    shares = {name: gamestats.share(cover[name]) for name in ("A", "B")}
    print("Time in which a pillbox of the owner covers a base: "
          + ", ".join(f"{name} {shares[name]:.0f}%" if shares[name] is not None else f"{name} -" for name in ("A", "B")))


if __name__ == "__main__":
    main()
