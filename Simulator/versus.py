#!/usr/bin/env python3
"""Plays two robots against the same opponent and compares how each does.

Use this to judge a change of the brain against an opponent that plays in
another way than the robot itself, for example a robot in the fortifier
style (`--style fortifier`). The candidate (--a) and the baseline (--b) each
play the opponent on the same seeds, once as the first player and once as
the second. The tool pairs the games of the two robots by seed and order and
prints the mean difference per game, candidate minus baseline, with its
standard error.

The measures are those of each robot against the opponent: the defended
bases, the pillboxes and the bases that it holds over the game, minus those
of the opponent; the bases and pillboxes that it loses; its deaths; and the
shells that the opponent draws from its bases. A robot that cuts the supply
of the opponent makes that number smaller.

Usage:
  Simulator/versus.py --sim SIM --a PATH --b PATH --opponent PATH [--style NAME]
                      [--scenario FILE] [--seeds N] [--game-type TYPE] [--ticks N]
                      [--seats both|first|second]
"""
import argparse
import concurrent.futures
import json
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import gamestats  # noqa: E402

MEASURES = [
    ("defended", "defended bases held"),
    ("pills", "pillboxes held"),
    ("bases", "bases held"),
    ("baseLosses", "bases lost"),
    ("pillLosses", "pillboxes lost"),
    ("deaths", "deaths"),
    ("otherDeaths", "deaths of the opponent"),
    ("otherShells", "shells the opponent drew from its bases"),
    ("reserve", "shells in its defended bases (reserve)"),
    ("otherReserve", "shells in the opponent's defended bases"),
]


def play(sim, robot, opponent, style, scenario, seed, order, run_dir, game_type, ticks):
    """Plays one game of `robot` against `opponent` and returns the measures of
    `robot`, or None when the game stopped early. With order "first",
    `robot` is the first player."""
    os.makedirs(run_dir, exist_ok=True)
    first, second = (robot, opponent) if order == "first" else (opponent, robot)
    command = [sim, "--scenario", scenario, "--seed", str(seed), "--out", run_dir, "--opponents", "1",
               "--robot", first, "--opponent-robot", second]
    if game_type:
        command += ["--game-type", game_type]
    if ticks:
        command += ["--ticks", str(ticks)]
    env = dict(os.environ)
    # The opponent plays in `style`; the robot under test plays in the
    # standard style. An empty XBOPPONENTSTYLE removes XBSTYLE for the
    # opponent process.
    env["XBSTYLE"] = "" if order == "first" else style
    env["XBOPPONENTSTYLE"] = style if order == "first" else ""
    subprocess.run(command, capture_output=True, text=True, env=env)
    if not os.path.exists(os.path.join(run_dir, "summary.json")):
        # The simulator stopped before the end of the game.
        return None
    trace = os.path.join(run_dir, "trace.jsonl")
    if os.path.exists(trace):
        os.remove(trace)
    with open(os.path.join(run_dir, "summary.json")) as f:
        summary = json.load(f)
    with open(os.path.join(run_dir, "opponent-1.json")) as f:
        other = json.load(f)
    stats = gamestats.holdings(run_dir, summary["ticks"])
    if order == "first":
        return {"defended": stats["defended"], "pills": stats["pills"], "bases": stats["bases"],
                "baseLosses": stats["baseLosses"], "pillLosses": stats["pillLosses"],
                "deaths": summary["deaths"], "otherDeaths": other["deaths"],
                "otherShells": stats["otherShellsDrawn"],
                "reserve": stats["reserve"], "otherReserve": stats["otherReserve"]}
    return {"defended": -stats["defended"], "pills": -stats["pills"], "bases": -stats["bases"],
            "baseLosses": stats["baseTakes"], "pillLosses": stats["pillTakes"],
            "deaths": other["deaths"], "otherDeaths": summary["deaths"],
            "otherShells": stats["shellsDrawn"],
            "reserve": stats["otherReserve"], "otherReserve": stats["reserve"]}


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--sim", required=True, help="the xbolo-sim tool")
    p.add_argument("--a", required=True, help="the bundle of the candidate robot")
    p.add_argument("--b", required=True, help="the bundle of the baseline robot")
    p.add_argument("--opponent", required=True, help="the bundle of the opponent robot")
    p.add_argument("--style", default="fortifier", help="the play style of the opponent (default fortifier)")
    p.add_argument("--scenario", default=os.path.join(HERE, "Scenarios", "everard-duel.json"),
                   help="the scenario to play (default: Scenarios/everard-duel.json)")
    p.add_argument("--seeds", type=int, default=64, help="the number of seeds (default 64)")
    p.add_argument("--first-seed", type=int, default=101, help="the first seed (default 101)")
    p.add_argument("--game-type", choices=["open", "tournament", "strict"],
                   help="the game type (default: the scenario's type)")
    p.add_argument("--seats", choices=["both", "first", "second"], default="both",
                   help="the seats in which the robots play: both (the default), or only first or second. "
                        "Use first for a drill whose map gives player 0 the role under test")
    p.add_argument("--ticks", type=int, help="the length of each game in ticks, 50 a second (default: the scenario's)")
    p.add_argument("--out", help="the folder for the runs (default: a new temporary folder)")
    p.add_argument("--jobs", type=int, default=os.cpu_count() or 4, help="the number of runs at the same time")
    args = p.parse_args()

    out_dir = args.out or tempfile.mkdtemp(prefix="xbolo-versus-")
    orders = ("first", "second") if args.seats == "both" else (args.seats,)
    games = [(seed, order) for seed in range(args.first_seed, args.first_seed + args.seeds) for order in orders]
    jobs = [(name, robot, seed, order) for seed, order in games for name, robot in (("A", args.a), ("B", args.b))]

    def run(job):
        name, robot, seed, order = job
        return job, play(args.sim, robot, args.opponent, args.style, args.scenario, seed, order,
                         os.path.join(out_dir, f"{name}-{order}-{seed}"), args.game_type, args.ticks)

    results = {}
    with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as pool:
        for (name, _, seed, order), measures in pool.map(run, jobs):
            results[(name, seed, order)] = measures

    failed = sorted({(s, o) for (_, s, o), m in results.items() if m is None})
    games = [g for g in games if g not in failed]
    if failed:
        print(f"Left out {len(failed)} seeds and seats in which a game stopped early: "
              + ", ".join(f"{o} {s}" for s, o in failed))
    print(f"{len(games)} games for each robot against the {args.style} opponent. Runs in {out_dir}")
    print(f"{'measure per game':42s} {'A':>8s} {'B':>8s}   A minus B")
    for key, label in MEASURES:
        a = [results[("A", s, o)][key] for s, o in games]
        b = [results[("B", s, o)][key] for s, o in games]
        mean, error = gamestats.mean_and_error([x - y for x, y in zip(a, b)])
        print(f"{label:42s} {sum(a) / len(a):8.2f} {sum(b) / len(b):8.2f}   {mean:+.2f} ± {error:.2f}")


if __name__ == "__main__":
    main()
