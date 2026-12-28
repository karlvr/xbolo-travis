#!/usr/bin/env python3
"""Plays short pillbox takes on open ground, for the pass controller.

Each episode is a small map of open grass, or grass with road, with one
neutral pillbox in the middle and a friendly base 13 to 16 tiles from it.
The tank of the robot starts 11 to 12 tiles from the pillbox, on a bearing
that the seed chooses, so the approach angle varies. The seed also chooses
the armour of the pillbox (full in half of the episodes, else 4 to 14), its
heat (calm in two thirds of the episodes, else angry with a fire interval of
10 to 30 ticks), and the armour (35 to 40) and the shells (20 to 40) of the
tank. The episode ends when the pillbox has 0 armour, when the tank dies,
or after 2 minutes. The robot refuels on the base between passes, as in a
game. Nothing else is on the map, so the episode measures the take alone.

The score of an episode puts a death below everything, then less time to
kill the pillbox, then more armour left, then more shells left (see
`score`).

A robot built with the compilation condition FIGHT_TUNING
(`Simulator/build-tuning.sh`) reads take parameters from `--params` and a
pass network from `--net`. Without a network, `takeNet` 1 gives the
scripted pass, and `takeNet` 0 the pass of the brain.

Usage:
  Simulator/take-pass-arena.py --sim SIM --robot ROBOT [--params JSON] [--net JSON]
                               [--episodes 64] [--first-seed 1] [--jobs N]
"""
import argparse
import concurrent.futures
import json
import math
import os
import random
import shutil
import statistics
import subprocess
import tempfile
import time

SIZE = 36
PILL = (18, 18)
TICKS = 6000
FAR_SEA = 70
GROUNDS = ("grass", "road")


def make_episode(seed):
    """Returns the scenario of the episode with this seed, and its set-up."""
    rng = random.Random(seed * 7919 + 17)
    ground = GROUNDS[seed % len(GROUNDS)]
    rows = [["-" if x in (0, SIZE - 1) or y in (0, SIZE - 1) else "." for x in range(SIZE)] for y in range(SIZE)]
    bearing = rng.uniform(0, 2 * math.pi)
    d = rng.uniform(11, 12)
    spawn = (round(PILL[0] + math.cos(bearing) * d), round(PILL[1] + math.sin(bearing) * d))
    # The base lies behind the tank, a little to one side.
    base_bearing = bearing + rng.uniform(-0.6, 0.6)
    bd = rng.uniform(13, 16)
    base = (round(PILL[0] + math.cos(base_bearing) * bd), round(PILL[1] + math.sin(base_bearing) * bd))
    base = (min(max(base[0], 2), SIZE - 3), min(max(base[1], 2), SIZE - 3))
    if base == spawn:
        base = (base[0] + 1, base[1])
    if ground == "road":
        # A cross of road through the pillbox, and a road on the line of the
        # approach.
        for i in range(1, SIZE - 1):
            rows[PILL[1]][i] = "="
            rows[i][PILL[0]] = "="
        for k in range(int(d) + 2):
            x = round(PILL[0] + math.cos(bearing) * k)
            y = round(PILL[1] + math.sin(bearing) * k)
            if 0 < x < SIZE - 1 and 0 < y < SIZE - 1:
                rows[y][x] = "="
    rows[PILL[1]][PILL[0]] = "P"
    rows[base[1]][base[0]] = "F"
    # The start, where a dead tank comes back, lies far out at sea, so that a
    # death never refuels the tank for less than a trip to the base.
    rows = [r + ["-"] * FAR_SEA for r in rows]
    rows[0][-1] = "s"
    pill_armour = 15 if rng.random() < 0.5 else rng.randint(4, 14)
    pill_speed = 50 if rng.random() < 2 / 3 else rng.randint(10, 30)
    armour = rng.randrange(35, 41, 5)
    shells = rng.randint(20, 40)
    start_dir = rng.randrange(16)
    setup = {"seed": seed, "ground": ground, "bearing": round(math.degrees(bearing)), "pillArmour": pill_armour,
             "pillSpeed": pill_speed, "armour": armour, "shells": shells}
    scenario = {
        "description": "Take pass arena", "map": ["".join(r) for r in rows], "origin": [100, 100],
        "startDirs": [start_dir], "spawns": [list(spawn)], "fixedStarts": True, "ticks": TICKS,
        "stocks": [[armour, shells, 0]], "pillStocks": [[pill_armour, pill_speed]],
        "endOnPillDeath": True, "endOnDeath": True,
    }
    return scenario, setup


def score(result, hit_seconds=0.0):
    """Returns the score of an episode: below 1000 for a death, 1000 to 2000
    for a pillbox that still has armour, and above 2000 for a kill, less the
    seconds that the kill took and `hit_seconds` for each hit on the tank.
    Armour and shells left break ties."""
    if result is None:
        return 0.0
    if result["died"]:
        return 15.0 - result["pillArmour"]
    if not result["killed"]:
        return 1000.0 + 30 * (15 - result["pillArmour"]) + 0.02 * result["armour"]
    return 2000.0 - result["seconds"] - hit_seconds * result["hits"] + 0.02 * result["armour"] + 0.001 * result["shells"]


def play(sim, robot, seed, work, params=None, net=None):
    """Plays one episode and returns its result, or None when the run failed."""
    scenario, setup = make_episode(seed)
    run_dir = tempfile.mkdtemp(prefix=f"ep{seed}-", dir=work)
    try:
        path = os.path.join(run_dir, "scenario.json")
        with open(path, "w") as f:
            json.dump(scenario, f)
        env = dict(os.environ)
        if params:
            env["XBTAKEPARAMS"] = params
        if net:
            env["XBTAKENET"] = net
        subprocess.run([sim, "--scenario", path, "--seed", str(seed), "--out", run_dir, "--robot", robot,
                        "--trace-every", "1000"], capture_output=True, text=True, env=env)
        with open(os.path.join(run_dir, "summary.json")) as f:
            summary = json.load(f)
        died = summary["deaths"] > 0 or summary["player"] in summary["deadPlayers"]
        killed = summary["pillDeathTick"] >= 0 and not died
        result = dict(setup)
        result.update({"died": died, "killed": killed,
                       "seconds": summary["pillDeathTick"] / 50 if killed else TICKS / 50,
                       "armour": summary["endArmour"], "shells": summary["endShells"],
                       "pillArmour": max(0, summary["pillArmour"][0]), "hits": summary["hits"],
                       "wall": summary["wallSeconds"]})
        result["score"] = score(result)
        return result
    except (FileNotFoundError, json.JSONDecodeError, KeyError, IndexError):
        return None
    finally:
        shutil.rmtree(run_dir, ignore_errors=True)


def run(sim, robot, seeds, work, jobs, params=None, net=None):
    with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as pool:
        return list(pool.map(lambda s: play(sim, robot, s, work, params, net), seeds))


def report(results):
    good = [r for r in results if r]
    kills = [r for r in good if r["killed"]]
    deaths = sum(r["died"] for r in good)
    print(f"  {len(good)} episodes ({len(results) - len(good)} failed): {len(kills)} kills, {deaths} deaths, "
          f"mean score {statistics.mean(r['score'] for r in good):.1f}")
    if kills:
        print(f"  kills: median {statistics.median(r['seconds'] for r in kills):.1f} s, "
              f"mean armour left {statistics.mean(r['armour'] for r in kills):.1f}, "
              f"mean hits {statistics.mean(r['hits'] for r in kills):.1f}, "
              f"mean shells left {statistics.mean(r['shells'] for r in kills):.1f}")
    for label, test in (("full calm", lambda r: r["pillArmour0"] == 15 and r["pillSpeed"] == 50),
                        ("full angry", lambda r: r["pillArmour0"] == 15 and r["pillSpeed"] < 50),
                        ("damaged", lambda r: r["pillArmour0"] < 15)):
        group = [r for r in good if test(r)]
        k = [r for r in group if r["killed"]]
        if group:
            med = f"{statistics.median(r['seconds'] for r in k):.1f} s" if k else "-"
            print(f"  {label:10s}: {len(k)}/{len(group)} kills, {sum(r['died'] for r in group)} deaths, "
                  f"median {med}, mean hits {statistics.mean(r['hits'] for r in group):.1f}")


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--sim", required=True)
    p.add_argument("--robot", required=True)
    p.add_argument("--params")
    p.add_argument("--net")
    p.add_argument("--episodes", type=int, default=64)
    p.add_argument("--first-seed", type=int, default=1)
    p.add_argument("--jobs", type=int, default=os.cpu_count() or 4)
    p.add_argument("--hit-seconds", type=float, default=0.0,
                   help="the seconds that each hit on the tank costs in the score of a kill (default 0)")
    args = p.parse_args()
    work = tempfile.mkdtemp(prefix="take-pass-")
    began = time.time()
    seeds = range(args.first_seed, args.first_seed + args.episodes)
    results = run(args.sim, args.robot, seeds, work, args.jobs,
                  os.path.abspath(args.params) if args.params else None,
                  os.path.abspath(args.net) if args.net else None)
    for r, s in zip(results, seeds):
        if r:
            r["pillArmour0"] = make_episode(s)[1]["pillArmour"]
            r["score"] = score(r, args.hit_seconds)
    report(results)
    print(f"  {time.time() - began:.1f} s for {args.episodes} episodes")
    shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    main()
