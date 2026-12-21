#!/usr/bin/env python3
"""Plays four-player games to compare a robot with a baseline robot.

On each seed the tool plays two games: one with robot A as the first player
and one with robot B as the first player, each time against three B robots.
Only the first player differs, so the difference between the two games is
the effect of A in that seat. The tool prints the mean difference per game
of the first player's bases held over the game, with its standard error. The
bases held count the first player's bases minus a third of the other
players' bases.

Four players leave each player fewer bases, and more of them in the range of
neutral pillboxes, than a duel does. Games against people often have three
robots and one person.

The tool deletes the trace of each game. Give --keep-traces to keep them.

Usage:
  Simulator/ffa.py --a PATH [--b PATH] [--scenario FILE] [--seeds N] [--game-type TYPE]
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
OPPONENTS = 3


def build_sim():
    out = subprocess.run([os.path.join(HERE, "build.sh")], capture_output=True, text=True)
    if out.returncode != 0:
        raise SystemExit(out.stdout + out.stderr)
    return out.stdout.strip().splitlines()[-1]


def run_one(sim, first, others, scenario, seed, run_dir, game_type, keep_trace, vary_starts=False):
    """Plays one game and returns (the holdings of the first player, its deaths)."""
    os.makedirs(run_dir, exist_ok=True)
    command = [sim, "--scenario", scenario, "--seed", str(seed), "--out", run_dir, "--opponents", str(OPPONENTS)]
    if first:
        command += ["--robot", first]
    if others:
        command += ["--opponent-robot", others]
    if game_type:
        command += ["--game-type", game_type]
    if vary_starts:
        command += ["--vary-starts"]
    subprocess.run(command, capture_output=True, text=True)
    if not keep_trace:
        trace = os.path.join(run_dir, "trace.jsonl")
        if os.path.exists(trace):
            os.remove(trace)
    with open(os.path.join(run_dir, "summary.json")) as f:
        summary = json.load(f)
    stats = gamestats.holdings(run_dir, summary["ticks"], OPPONENTS)
    # The builder deaths of the first player and of the other players.
    stats["builderDeaths"] = summary.get("builderDeaths", 0)
    stats["otherBuilderDeaths"] = 0
    for i in range(1, OPPONENTS + 1):
        try:
            with open(os.path.join(run_dir, f"opponent-{i}.json")) as f:
                stats["otherBuilderDeaths"] += json.load(f).get("builderDeaths", 0)
        except FileNotFoundError:
            pass
    return stats, summary["deaths"]


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--sim", help="the xbolo-sim tool (default: build it with build.sh)")
    p.add_argument("--a", help="the bundle of robot A (default: the Standard Autopilot next to the tool)")
    p.add_argument("--b", help="the bundle of robot B, the baseline (default: the Standard Autopilot next to the tool)")
    p.add_argument("--scenario", default=os.path.join(HERE, "Scenarios", "everard-duel.json"),
                   help="the scenario to play; its map needs 4 starts (default: Scenarios/everard-duel.json)")
    p.add_argument("--seeds", type=int, default=64, help="the number of seeds (default 64)")
    p.add_argument("--first-seed", type=int, default=101, help="the first seed (default 101)")
    p.add_argument("--out", help="the folder for the runs (default: a new temporary folder)")
    p.add_argument("--jobs", type=int, default=os.cpu_count() or 4, help="the number of runs at the same time")
    p.add_argument("--game-type", choices=["open", "tournament", "strict"],
                   help="the game type (default: the scenario's type)")
    p.add_argument("--keep-traces", action="store_true", help="keep the trace of each game")
    p.add_argument("--vary-starts", action="store_true", help="move each start by a few sea tiles, by the seed")
    args = p.parse_args()

    sim = args.sim or build_sim()
    out_dir = args.out or tempfile.mkdtemp(prefix="xbolo-ffa-")
    seeds = range(args.first_seed, args.first_seed + args.seeds)
    jobs = [(seed, first) for seed in seeds for first in ("a", "b")]

    def play(job):
        seed, first = job
        robot = args.a if first == "a" else args.b
        return job, run_one(sim, robot, args.b, args.scenario, seed, os.path.join(out_dir, f"{first}-{seed}"),
                            args.game_type, args.keep_traces, args.vary_starts)

    results = {}
    with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as pool:
        for job, result in pool.map(play, jobs):
            results[job] = result
    def difference(key):
        return gamestats.mean_and_error([results[(s, "a")][0][key] - results[(s, "b")][0][key] for s in seeds])

    def per_game(first, key):
        return sum(results[(s, first)][0][key] for s in seeds) / len(seeds)

    mean, error = difference("bases")
    defended_mean, defended_error = difference("defended")
    pill_mean, pill_error = difference("pills")
    loss_mean, loss_error = difference("baseLosses")
    deaths_a = sum(results[(s, "a")][1] for s in seeds)
    deaths_b = sum(results[(s, "b")][1] for s in seeds)
    print(f"{2 * len(seeds)} games. Runs in {out_dir}")
    print(f"First player A: {deaths_a} deaths. First player B: {deaths_b} deaths.")
    print(f"A minus B per game, as the first of four players: {defended_mean:+.2f} ± {defended_error:.2f} defended "
          f"bases held over the game (bases that a pillbox of the owner covers)")
    print(f"A minus B per game, as the first of four players: {mean:+.2f} ± {error:.2f} bases held over the game, "
          f"{pill_mean:+.2f} ± {pill_error:.2f} pillboxes held over the game")
    print(f"Bases lost per game as the first player: A {per_game('a', 'baseLosses'):.2f}, "
          f"B {per_game('b', 'baseLosses'):.2f}; A minus B {loss_mean:+.2f} ± {loss_error:.2f}")
    print(f"Builders lost per game: by the first player A {per_game('a', 'builderDeaths'):.2f}, "
          f"B {per_game('b', 'builderDeaths'):.2f}; by the other players with A first "
          f"{per_game('a', 'otherBuilderDeaths'):.2f}, with B first {per_game('b', 'otherBuilderDeaths'):.2f}")
    shares = {first: gamestats.share([results[(s, first)][0]["cover"] for s in seeds]) for first in ("a", "b")}
    print("Time in which a pillbox of the first player covers its base: "
          + ", ".join(f"{name.upper()} {shares[name]:.0f}%" if shares[name] is not None else f"{name.upper()} -"
                      for name in ("a", "b")))


if __name__ == "__main__":
    main()
