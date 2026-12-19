#!/usr/bin/env python3
"""Measures how well a robot shoots, on a shooting range in the arena.

Each game puts the robot and a target tank in the walled square of
`arena.py`, 4 to 6.4 tiles apart. The simulator drives the target in a
pattern at a set speed (the scenario field `opponentScript`): still,
straight (it turns left away from walls), circle (it turns left all the
time) or zigzag (it turns left and right in turns of one second). The target
never fires. The robot starts with full stocks, and the target with 40
armour, so 9 hits kill it: a tank dies on the hit that would take its armour
below 0. A game ends when a tank dies or after `--ticks`
ticks.

For each pattern and speed, the tool prints the share of the robot's shells
that hit, the share of the games in which the robot kills the target, the
seconds that a kill takes, and the shells for each kill. A robot built for
tuning takes its fight values (`--params`) or its fight network (`--net`)
from a JSON file.

Usage:
  Simulator/range.py --sim SIM --robot PATH [--games N] [--ticks N] [--params JSON] [--net JSON]
"""
import argparse
import concurrent.futures
import json
import os
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import arena  # noqa: E402

# The patterns of the target and their speeds in tiles per second. The top
# speed of a tank on grass is 2.34 tiles per second.
TARGETS = [("still", 0.0), ("straight", 1.5), ("straight", 2.3), ("circle", 1.5), ("circle", 2.3),
           ("zigzag", 1.5), ("zigzag", 2.3)]
TARGET_ARMOUR = 40


def play(sim, robot, pattern, speed, seed, run_dir, ticks, params, net, keep):
    """Plays one game and returns (shells, hits, killed, ticks) of the robot."""
    os.makedirs(run_dir, exist_ok=True)
    fight = arena.make_fight(seed, "grass", varied=False)
    scenario = {
        "description": "A shooting range: the simulator drives the target.",
        "map": fight["map"], "origin": list(arena.ORIGIN), "startDirs": fight["startDirs"],
        "spawns": [list(s) for s in fight["spawns"]], "ticks": ticks, "opponents": 1, "gameType": "open",
        "fixedStarts": True, "endOnDeath": True, "opponentScript": f"{pattern}:{speed}",
        "stocks": [[40, 40, 0], [TARGET_ARMOUR, 0, speed]],
    }
    path = os.path.join(run_dir, "scenario.json")
    with open(path, "w") as f:
        json.dump(scenario, f)
    env = dict(os.environ)
    for name, value in (("XBFIGHTPARAMS", params), ("XBFIGHTNET", net)):
        env.pop(name, None)
        if value:
            env[name] = value
    subprocess.run([sim, "--scenario", path, "--seed", str(seed), "--out", run_dir, "--robot", robot],
                   capture_output=True, text=True, env=env)
    try:
        with open(os.path.join(run_dir, "summary.json")) as f:
            summary = json.load(f)
        with open(os.path.join(run_dir, "opponent-1.json")) as f:
            target = json.load(f)
    except FileNotFoundError:
        return None
    finally:
        if not keep:
            for name in ("trace.jsonl", "events.jsonl", "robot.log", "opponent-1.log", "map.png"):
                try:
                    os.remove(os.path.join(run_dir, name))
                except FileNotFoundError:
                    pass
    # A tank dies on the hit that would take its armour below 0, and its
    # `hits` count only the hits while it lives, so the kill adds one.
    killed = target["player"] in summary["deadPlayers"]
    return summary["shellsFired"], target["hits"] + killed, killed, summary["ticks"]


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--sim", required=True, help="the xbolo-sim tool")
    p.add_argument("--robot", required=True, help="the robot bundle that shoots")
    p.add_argument("--games", type=int, default=24, help="the games for each pattern and speed (default 24)")
    p.add_argument("--first-seed", type=int, default=1, help="the seed of the first game (default 1)")
    p.add_argument("--ticks", type=int, default=1500, help="the time limit of a game in ticks (default 1500)")
    p.add_argument("--params", help="the fight values (JSON) of a robot built for tuning")
    p.add_argument("--net", help="the fight network (JSON) of a robot built for tuning")
    p.add_argument("--out", help="the folder for the runs (default: a new temporary folder, deleted at the end)")
    p.add_argument("--keep-traces", action="store_true", help="keep the trace and the log of each game")
    p.add_argument("--jobs", type=int, default=os.cpu_count() or 4)
    args = p.parse_args()

    temporary = args.out is None
    out = args.out or tempfile.mkdtemp(prefix="xbolo-range-")
    plan = [(pattern, speed, args.first_seed + i) for pattern, speed in TARGETS for i in range(args.games)]

    def one(item):
        pattern, speed, seed = item
        run_dir = os.path.join(out, f"{pattern}-{speed}-{seed}")
        return item, play(args.sim, args.robot, pattern, speed, seed, run_dir, args.ticks, args.params, args.net,
                          args.keep_traces)

    results = {}
    try:
        with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as pool:
            for (pattern, speed, _), result in pool.map(one, plan):
                if result:
                    results.setdefault((pattern, speed), []).append(result)
    finally:
        if temporary:
            shutil.rmtree(out, ignore_errors=True)

    print(f"{'target':16s} {'games':>5s} {'hit rate':>9s} {'kills':>6s} {'s to kill':>9s} {'shells/kill':>11s}")
    totals = [0, 0, 0, 0, 0]
    for pattern, speed in TARGETS:
        games = results.get((pattern, speed), [])
        shells = sum(g[0] for g in games)
        hits = sum(g[1] for g in games)
        kills = [g for g in games if g[2]]
        kill_ticks = sum(g[3] for g in kills)
        kill_shells = sum(g[0] for g in kills)
        totals = [totals[0] + len(games), totals[1] + shells, totals[2] + hits, totals[3] + len(kills),
                  totals[4] + kill_shells]
        print(f"{pattern + ' ' + format(speed, '.1f'):16s} {len(games):5d} "
              f"{(hits / shells if shells else 0):9.2f} {len(kills) / max(1, len(games)):6.0%} "
              f"{(kill_ticks / len(kills) / 50 if kills else float('nan')):9.1f} "
              f"{(kill_shells / len(kills) if kills else float('nan')):11.1f}")
    games, shells, hits, kills, kill_shells = totals
    print(f"{'all':16s} {games:5d} {(hits / shells if shells else 0):9.2f} {kills / max(1, games):6.0%} "
          f"{'':9s} {(kill_shells / kills if kills else float('nan')):11.1f}")


if __name__ == "__main__":
    main()
