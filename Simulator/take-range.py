#!/usr/bin/env python3
"""Measures how fast and how cheaply the robot takes neutral pillboxes.

The take range plays many short games alone. Each game has a start next to a
friendly base, open grass, and one or two neutral pillboxes in a place that
the seed chooses. The setups are:

  open    one pillbox 14 to 22 tiles from the base, on open grass
  near    one pillbox 9 to 12 tiles from the base, on open grass
  forest  one pillbox with a block of forest 3 to 6 tiles from it, on the
          side of the base
  pair    two pillboxes 3 to 5 tiles apart, so that they cover each other
  swamp   one pillbox 14 to 22 tiles from the base, with swamp on every
          tile within 11 tiles of it, where a tank drives at a quarter of
          its speed on grass

For each setup the tool reports the share of games in which the robot took
every pillbox, and for those takes: the seconds from the first entry into
the range of a pillbox to the last capture, the armour that the tank lost,
the deaths, and the shells that it fired in that time. Less of each is
better.

Usage:
  Simulator/take-range.py --sim PATH --robot PATH [--seeds 24] [--setups open,near,forest,pair]
                          [--compare OTHER_ROBOT] [--params FILE] [--out DIR] [--keep]

With --params, a tuning build (Simulator/build-tuning.sh) reads the take
parameters of the robot under test from that JSON file.
"""
import argparse
import concurrent.futures
import json
import math
import os
import random
import statistics
import subprocess
import tempfile

WIDTH, HEIGHT = 44, 18
START = (2, 9)
BASE = (3, 9)
PILL_RANGE = 8.5
TICKS = 9000
SETUPS = ("open", "near", "forest", "pair", "swamp")


def make_map(setup, seed):
    """Returns the map rows and the pillbox tiles of `setup` for `seed`."""
    rng = random.Random(f"{setup}-{seed}")
    g = [["." for _ in range(WIDTH)] for _ in range(HEIGHT)]
    for x in range(WIDTH):
        g[0][x] = g[HEIGHT - 1][x] = "-"
    for y in range(HEIGHT):
        g[y][0] = g[y][WIDTH - 1] = "-"
    g[START[1]][START[0]] = "s"
    g[BASE[1]][BASE[0]] = "B"

    def at_distance(lo, hi):
        while True:
            d = rng.uniform(lo, hi)
            angle = rng.uniform(-0.5, 0.5)
            x = round(BASE[0] + d * math.cos(angle))
            y = round(BASE[1] + d * math.sin(angle))
            if 2 <= x < WIDTH - 2 and 2 <= y < HEIGHT - 2:
                return x, y

    pills = []
    if setup in ("open", "swamp"):
        pills = [at_distance(14, 22)]
    elif setup == "near":
        pills = [at_distance(9, 12)]
    elif setup == "forest":
        pills = [at_distance(15, 22)]
        px, py = pills[0]
        gap = rng.randint(3, 6)
        w, h = rng.randint(2, 4), rng.randint(3, 5)
        fx = px - gap - w + 1
        fy = py - h // 2 + rng.randint(-1, 1)
        for y in range(fy, fy + h):
            for x in range(fx, fx + w):
                if 1 <= x < WIDTH - 1 and 1 <= y < HEIGHT - 1 and (x, y) != (px, py):
                    g[y][x] = "T"
    elif setup == "pair":
        a = at_distance(15, 21)
        while True:
            d = rng.uniform(3, 5)
            angle = rng.uniform(0, 2 * math.pi)
            b = (round(a[0] + d * math.cos(angle)), round(a[1] + d * math.sin(angle)))
            if 2 <= b[0] < WIDTH - 2 and 2 <= b[1] < HEIGHT - 2 and b != a \
                    and math.dist(b, BASE) > 10:
                break
        pills = [a, b]
    if setup == "swamp":
        px, py = pills[0]
        for y in range(1, HEIGHT - 1):
            for x in range(1, WIDTH - 1):
                if (x, y) != (px, py) and math.dist((x, y), (px, py)) <= 11 and g[y][x] == ".":
                    g[y][x] = "%"
    for x, y in pills:
        g[y][x] = "P"
    return ["".join(r) for r in g], pills


def play(sim, robot, setup, seed, out, keep, params=None, carry=0):
    """Plays one take and returns its measures, or None when the run failed."""
    run_dir = os.path.join(out, f"{setup}-{seed}")
    os.makedirs(run_dir, exist_ok=True)
    rows, pills = make_map(setup, seed)
    if carry:
        # The tank starts with `carry` pillboxes in it.
        rows[2] = rows[2][:2] + "C" * carry + rows[2][2 + carry:]
    scenario = {"description": f"Take range: {setup}", "startDir": 0, "ticks": TICKS, "map": rows}
    path = os.path.join(run_dir, "scenario.json")
    with open(path, "w") as f:
        json.dump(scenario, f)
    env = dict(os.environ)
    if params:
        env["XBTAKEPARAMS"] = params
    subprocess.run([sim, "--scenario", path, "--seed", str(seed), "--out", run_dir, "--robot", robot],
                   capture_output=True, text=True, env=env)
    try:
        with open(os.path.join(run_dir, "summary.json")) as f:
            summary = json.load(f)
        origin = None
        with open(os.path.join(run_dir, "events.jsonl")) as f:
            for line in f:
                e = json.loads(line)
                if e.get("event") == "pill" and e.get("initial") and e.get("owner") != "carried":
                    origin = origin or []
                    origin.append((e["x"] + 0.5, e["y"] + 0.5))
        captures = sorted(c["tick"] for c in summary.get("pillCaptures", []))
        took = len(captures) >= len(pills)
        end = captures[len(pills) - 1] if took else TICKS
        first = None
        armour = deaths = shells = 0
        last = None
        with open(os.path.join(run_dir, "trace.jsonl")) as f:
            for line in f:
                r = json.loads(line)
                t = r["t"]
                if t > end:
                    break
                if first is None and r["alive"] and any(math.dist((r["x"], r["y"]), p) <= PILL_RANGE
                                                        for p in origin):
                    first = t
                if last is not None and first is not None:
                    if last["alive"] and not r["alive"]:
                        deaths += 1
                        armour += last["arm"]
                    elif r["alive"] and last["alive"]:
                        armour += max(0, last["arm"] - r["arm"])
                        shells += max(0, last["sh"] - r["sh"])
                last = r
    except (FileNotFoundError, json.JSONDecodeError):
        return None
    finally:
        if not keep:
            for name in ("trace.jsonl", "events.jsonl", "robot.log", "map.png"):
                try:
                    os.remove(os.path.join(run_dir, name))
                except FileNotFoundError:
                    pass
    return {"setup": setup, "seed": seed, "took": took,
            "seconds": (end - first) / 50 if took and first is not None else None,
            "armour": armour, "deaths": deaths, "shells": shells}


def run(sim, robot, setups, seeds, out, keep, jobs, params=None, carry=0):
    with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as pool:
        futures = [pool.submit(play, sim, robot, s, seed, out, keep, params, carry) for s in setups for seed in range(1, seeds + 1)]
        return [r for r in (f.result() for f in futures) if r]


def summarise(results, setup):
    games = [r for r in results if r["setup"] == setup]
    took = [r for r in games if r["took"] and r["seconds"] is not None]
    if not took:
        return {"games": len(games), "took": 0}
    return {"games": len(games), "took": len(took),
            "seconds": statistics.median(r["seconds"] for r in took),
            "meanSeconds": statistics.mean(r["seconds"] for r in took),
            "armour": statistics.mean(r["armour"] for r in took),
            "deaths": statistics.mean(r["deaths"] for r in took),
            "deathFree": sum(1 for r in took if r["deaths"] == 0),
            "shells": statistics.mean(r["shells"] for r in took)}


def report(name, results, setups):
    print(name)
    print(f"  {'setup':7s} {'taken':>7s} {'median s':>8s} {'mean s':>7s} {'armour':>7s} {'deaths':>7s} "
          f"{'no death':>8s} {'shells':>7s}")
    for s in setups:
        m = summarise(results, s)
        if not m["took"]:
            print(f"  {s:7s} {0:3d}/{m['games']:<3d}")
            continue
        print(f"  {s:7s} {m['took']:3d}/{m['games']:<3d} {m['seconds']:8.1f} {m['meanSeconds']:7.1f} "
              f"{m['armour']:7.1f} {m['deaths']:7.2f} {m['deathFree']:4d}/{m['took']:<3d} {m['shells']:7.1f}")


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--sim", required=True)
    p.add_argument("--robot", required=True)
    p.add_argument("--compare", help="a second robot to measure on the same takes")
    p.add_argument("--seeds", type=int, default=24)
    p.add_argument("--setups", default=",".join(SETUPS))
    p.add_argument("--carry", type=int, default=0, help="pillboxes in the tank at the start")
    p.add_argument("--out", help="the folder for the runs (default: a new temporary folder)")
    p.add_argument("--keep", action="store_true", help="keep the traces and logs of the runs")
    p.add_argument("--jobs", type=int, default=os.cpu_count() or 4)
    p.add_argument("--params", help="a JSON file of take parameters for a tuning build (XBTAKEPARAMS)")
    args = p.parse_args()
    setups = args.setups.split(",")
    out = args.out or tempfile.mkdtemp(prefix="take-range-")
    params = os.path.abspath(args.params) if args.params else None
    a = run(args.sim, args.robot, setups, args.seeds, os.path.join(out, "A"), args.keep, args.jobs, params, args.carry)
    report(f"A: {args.robot}", a, setups)
    if args.compare:
        b = run(args.sim, args.compare, setups, args.seeds, os.path.join(out, "B"), args.keep, args.jobs)
        report(f"B: {args.compare}", b, setups)
    print(f"Runs in {out}")


if __name__ == "__main__":
    main()
