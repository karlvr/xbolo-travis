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
# The builder targets: the target tank stands 9 to 9.5 tiles from the robot,
# out of the reach of a fight, and its builder builds road this many tiles
# from it, between the tanks. The farther the builder works from its tank,
# the nearer it comes to the robot.
BUILDER_REACHES = [4.5, 5.5, 6.5]
BUILDER_DISTANCE = (9.0, 9.5)
# The worker arena: on the mixed layout, the target tank stands 9 to 9.5
# tiles from the robot, and its builder goes on random jobs up to this many
# tiles from it: trees from forest, and road on swamp, craters, rubble and
# grass. The robot's own builder goes for a tree every this many seconds in
# the games with errands.
WORKER_REACH = 7
ROBOT_ERRAND_SECONDS = 6


def play_workers(sim, robot, errands, seed, run_dir, ticks, keep, trap=False):
    """Plays one game in the worker arena and returns a dictionary: the
    robot's shells, the target's builder deaths and the terrain classes under
    them, the ticks, the robot's ticks in the state shootingBuilder, and the
    deaths of the robot's own builder. With `trap`, the target drives away
    while its new builder is in the air, the game does not end on a death,
    and the dictionary also has the target's builder landings, the new
    builders that got back to its tank, and the robot's wall orders round a
    landing tile."""
    os.makedirs(run_dir, exist_ok=True)
    fight = arena.make_fight(seed, "mixed", min_distance=BUILDER_DISTANCE[0], max_distance=BUILDER_DISTANCE[1],
                             varied=False)
    scenario = {
        "description": "The worker arena: the target's builder works around it.",
        "map": fight["map"], "origin": list(arena.ORIGIN), "startDirs": fight["startDirs"],
        "spawns": [list(s) for s in fight["spawns"]], "ticks": ticks, "opponents": 1, "gameType": "open",
        "fixedStarts": True, "endOnDeath": not trap, "opponentScript": f"{'fleer' if trap else 'worker'}:{WORKER_REACH}",
        "stocks": [[40, 40, 0], [TARGET_ARMOUR, 0, 0]],
        "robotErrands": ROBOT_ERRAND_SECONDS if errands else 0,
    }
    path = os.path.join(run_dir, "scenario.json")
    with open(path, "w") as f:
        json.dump(scenario, f)
    subprocess.run([sim, "--scenario", path, "--seed", str(seed), "--out", run_dir, "--robot", robot],
                   capture_output=True, text=True)
    try:
        with open(os.path.join(run_dir, "summary.json")) as f:
            summary = json.load(f)
        with open(os.path.join(run_dir, "opponent-1.json")) as f:
            target = json.load(f)
        shoot_ticks = 0
        with open(os.path.join(run_dir, "trace.jsonl")) as f:
            for line in f:
                if '"s":"shootingBuilder"' in line:
                    shoot_ticks += 1
        trap_walls = 0
        with open(os.path.join(run_dir, "robot.log"), errors="replace") as f:
            for line in f:
                if "round the landing tile" in line:
                    trap_walls += 1
    except FileNotFoundError:
        return None
    finally:
        if not keep:
            for name in ("trace.jsonl", "events.jsonl", "robot.log", "opponent-1.log", "map.png"):
                try:
                    os.remove(os.path.join(run_dir, name))
                except FileNotFoundError:
                    pass
    return {"shells": summary["shellsFired"], "deaths": target.get("builderDeaths", 0),
            "terrain": target.get("builderDeathTerrain", {}), "ticks": summary["ticks"], "shootTicks": shoot_ticks,
            "ownBuilderDeaths": summary.get("builderDeaths", 0), "landings": target.get("builderLandings", 0),
            "homes": target.get("builderHomes", 0), "stuck": target.get("builderStuck", 0), "trapWalls": trap_walls}


def report_trap(games):
    """Prints the results of the trap arena: the target's builder deaths and
    landings, the new builders that never got back to its tank, and the
    robot's wall orders round a landing tile. A builder that is still on its
    landing tile 30 seconds after the landing counts as stuck."""
    kills = sum(g["deaths"] for g in games)
    landings = sum(g["landings"] for g in games)
    trapped = sum(g["landings"] - g["homes"] for g in games)
    walls = sum(g["trapWalls"] for g in games)
    stuck = sum(g["stuck"] for g in games)
    print(f"{'games':>5s} {'kills':>6s} {'landings':>8s} {'not home':>8s} {'stuck 30 s':>10s} {'wall orders':>11s}")
    print(f"{len(games):5d} {kills:6d} {landings:8d} {trapped:8d} {stuck:10d} {walls:11d}")


def report_workers(results):
    """Prints the results of the worker arena, without and with errands."""
    print(f"{'own builder':14s} {'games':>5s} {'kills':>6s} {'kills/min':>9s} {'shells/kill':>11s} "
          f"{'forest':>7s} {'slow':>5s} {'grass/road':>10s} {'s shooting/min':>14s} {'own lost':>8s}")
    for errands in (False, True):
        games = results.get(errands, [])
        kills = sum(g["deaths"] for g in games)
        shells = sum(g["shells"] for g in games)
        minutes = sum(g["ticks"] for g in games) / 50 / 60
        terrain = {name: sum(g["terrain"].get(name, 0) for g in games) for name in ("fast", "grass", "forest", "slow")}
        shooting = sum(g["shootTicks"] for g in games) / 50
        print(f"{'out on errands' if errands else 'in the tank':14s} {len(games):5d} {kills:6d} "
              f"{(kills / minutes if minutes else 0):9.2f} {(shells / kills if kills else float('nan')):11.1f} "
              f"{terrain['forest']:7d} {terrain['slow']:5d} {terrain['grass'] + terrain['fast']:10d} "
              f"{(shooting / minutes if minutes else 0):14.1f} {sum(g['ownBuilderDeaths'] for g in games):8d}")
TARGET_ARMOUR = 40


def play(sim, robot, pattern, speed, seed, run_dir, ticks, params, net, keep):
    """Plays one game and returns (shells, hits, killed, ticks) of the robot.
    For the pattern builder, hits and killed count the builder deaths of the
    target."""
    os.makedirs(run_dir, exist_ok=True)
    if pattern == "builder":
        fight = arena.make_fight(seed, "grass", min_distance=BUILDER_DISTANCE[0], max_distance=BUILDER_DISTANCE[1],
                                 varied=False)
    else:
        fight = arena.make_fight(seed, "grass", varied=False)
    scenario = {
        "description": "A shooting range: the simulator drives the target.",
        "map": fight["map"], "origin": list(arena.ORIGIN), "startDirs": fight["startDirs"],
        "spawns": [list(s) for s in fight["spawns"]], "ticks": ticks, "opponents": 1, "gameType": "open",
        "fixedStarts": True, "endOnDeath": True, "opponentScript": f"{pattern}:{speed}",
        # For the pattern builder, `speed` is the reach of the builder, and the
        # target tank starts still.
        "stocks": [[40, 40, 0], [TARGET_ARMOUR, 0, 0 if pattern == "builder" else speed]],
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
    if pattern == "builder":
        deaths = target.get("builderDeaths", 0)
        return summary["shellsFired"], deaths, deaths > 0, summary["ticks"]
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
    p.add_argument("--builders", action="store_true",
                   help="shoot at builders: the target tank stands out of reach and sends its builder out between "
                        "the tanks")
    p.add_argument("--trap", action="store_true",
                   help="the trap arena: the worker arena, but the target drives away while its new builder is in "
                        "the air, and the game goes on after a death (use a longer --ticks)")
    p.add_argument("--workers", action="store_true",
                   help="the worker arena: on mixed terrain, the target's builder goes on random jobs around its "
                        "tank, and in half the games the robot's own builder goes on errands")
    args = p.parse_args()

    temporary = args.out is None
    out = args.out or tempfile.mkdtemp(prefix="xbolo-range-")
    if args.trap:
        def trap_game(seed):
            run_dir = os.path.join(out, f"trap-{seed}")
            return play_workers(args.sim, args.robot, False, seed, run_dir, args.ticks, args.keep_traces, trap=True)

        try:
            with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as pool:
                trap_results = [r for r in pool.map(trap_game, range(args.first_seed, args.first_seed + args.games)) if r]
        finally:
            if temporary:
                shutil.rmtree(out, ignore_errors=True)
        report_trap(trap_results)
        return
    if args.workers:
        jobs = [(errands, args.first_seed + i) for errands in (False, True) for i in range(args.games)]

        def worker_game(item):
            errands, seed = item
            run_dir = os.path.join(out, f"worker-{'errands' if errands else 'plain'}-{seed}")
            return errands, play_workers(args.sim, args.robot, errands, seed, run_dir, args.ticks, args.keep_traces)

        worker_results = {}
        try:
            with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as pool:
                for errands, result in pool.map(worker_game, jobs):
                    if result:
                        worker_results.setdefault(errands, []).append(result)
        finally:
            if temporary:
                shutil.rmtree(out, ignore_errors=True)
        report_workers(worker_results)
        return
    targets = [("builder", reach) for reach in BUILDER_REACHES] if args.builders else TARGETS
    plan = [(pattern, speed, args.first_seed + i) for pattern, speed in targets for i in range(args.games)]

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

    if args.builders:
        print(f"{'builder reach':16s} {'games':>5s} {'kills':>6s} {'kills/min':>9s} {'shells/kill':>11s} "
              f"{'games with one':>14s}")
        for pattern, speed in targets:
            games = results.get((pattern, speed), [])
            shells = sum(g[0] for g in games)
            kills = sum(g[1] for g in games)
            minutes = sum(g[3] for g in games) / 50 / 60
            print(f"{format(speed, '.1f') + ' tiles':16s} {len(games):5d} {kills:6d} "
                  f"{(kills / minutes if minutes else 0):9.2f} {(shells / kills if kills else float('nan')):11.1f} "
                  f"{sum(1 for g in games if g[2]) / max(1, len(games)):14.0%}")
        return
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
