#!/usr/bin/env python3
"""Measures how fast and how cheaply the robot takes each pillbox of a real map.

The Everard take range plays short games alone on a copy of a .bmap map
(Everard Island unless --map names another). Each game has one target: one
neutral pillbox. In the copy, the player owns every other pillbox and every
base, so the robot attacks only the target, and other pillboxes do not fire
at it. The tank starts on foot on the friendly base nearest to the target
that is out of its range.

For each pillbox the tool reports the share of games in which the robot took
it, and for those takes: the seconds from the first entry into its range to
the capture, the armour that the tank lost, the hits that it took, the
deaths, and the shells that it fired in that time. Less of each is better.
It also reports each sortie of the attacking tank into the range: the median
seconds from the entry to the first shot ("to shot"), the mean armour lost in
that time ("arm"), and the sorties per game.

Usage:
  Simulator/everard-range.py --sim PATH --robot PATH [--seeds 6] [--pills 0,13,14]
                             [--map FILE] [--params FILE] [--out DIR] [--keep]

With --params, a tuning build (Simulator/build-tuning.sh) reads the take
parameters of the robot under test from that JSON file.
"""
import argparse
import concurrent.futures
import json
import math
import os
import statistics
import struct
import subprocess
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
EVERARD = os.path.join(ROOT, "Shared", "Resources", "Everard Island.bmap")
PILL_RANGE = 8.5
TICKS = 30000
PLAYER = 0
NEUTRAL = 0xFF


def read_map(path):
    """Returns the bytes of the map, and its pillboxes, bases and starts as lists of byte lists."""
    data = bytearray(open(path, "rb").read())
    assert data[:8] == b"BMAPBOLO", "not a Bolo map"
    npills, nbases, nstarts = data[9], data[10], data[11]
    offset = 12
    pills = [list(data[offset + 5 * i: offset + 5 * i + 5]) for i in range(npills)]
    offset += 5 * npills
    bases = [list(data[offset + 6 * i: offset + 6 * i + 6]) for i in range(nbases)]
    offset += 6 * nbases
    starts = [list(data[offset + 3 * i: offset + 3 * i + 3]) for i in range(nstarts)]
    return data, pills, bases, starts


def target_map(data, pills, bases, target, carry=0):
    """Returns a copy of the map in which the player owns every pillbox but
    `target` and every base, and `target` is neutral. The tank carries the
    `carry` pillboxes furthest from `target` at the start."""
    out = bytearray(data)
    for i, p in enumerate(pills):
        out[12 + 5 * i + 2] = NEUTRAL if i == target else PLAYER
    others = sorted((i for i in range(len(pills)) if i != target),
                    key=lambda i: -math.dist(pills[i][:2], pills[target][:2]))
    for i in others[:carry]:
        out[12 + 5 * i + 3] = 0xFF
    offset = 12 + 5 * len(pills)
    for i in range(len(bases)):
        out[offset + 6 * i + 2] = PLAYER
    return bytes(out)


def spawn_for(pills, bases, target):
    """Returns the friendly base nearest to the target that is out of its range."""
    tx, ty = pills[target][0], pills[target][1]
    far = [b for b in bases if math.dist((b[0], b[1]), (tx, ty)) > PILL_RANGE + 1]
    best = min(far, key=lambda b: math.dist((b[0], b[1]), (tx, ty)))
    return best[0], best[1]


def play(sim, robot, map_path, target, seed, out, keep, params=None, carry=0):
    """Plays one take and returns its measures, or None when the run failed."""
    data, pills, bases, _ = read_map(map_path)
    run_dir = os.path.join(out, f"pill{target}-{seed}")
    os.makedirs(run_dir, exist_ok=True)
    path = os.path.join(run_dir, "map.bmap")
    with open(path, "wb") as f:
        f.write(target_map(data, pills, bases, target, carry))
    sx, sy = spawn_for(pills, bases, target)
    env = dict(os.environ)
    if params:
        env["XBTAKEPARAMS"] = params
    subprocess.run([sim, "--map", path, "--seed", str(seed), "--ticks", str(TICKS), "--spawn", f"{sx},{sy}",
                    "--out", run_dir, "--robot", robot], capture_output=True, text=True, env=env)
    centre = (pills[target][0] + 0.5, pills[target][1] + 0.5)
    try:
        end = None
        with open(os.path.join(run_dir, "events.jsonl")) as f:
            for line in f:
                e = json.loads(line)
                if e.get("event") == "pill" and e.get("pill") == target and e.get("owner") == "carried":
                    end = e["tick"]
                    break
        took = end is not None
        end = end if took else TICKS
        first = None
        armour = deaths = shells = 0
        last = None
        # Each sortie: from the tick at which the attacking tank enters the
        # pillbox's range to its first shot, and the armour lost meanwhile.
        sortie = None
        to_shot = []
        before_shot = []
        with open(os.path.join(run_dir, "trace.jsonl")) as f:
            for line in f:
                r = json.loads(line)
                if r["t"] > end:
                    break
                dist = math.dist((r["x"], r["y"]), centre)
                if first is None and r["alive"] and dist <= PILL_RANGE:
                    first = r["t"]
                if sortie is None:
                    if r["alive"] and dist <= PILL_RANGE and r["s"].split("/")[0] == "attackingPill":
                        sortie = {"start": r["t"], "arm": r["arm"], "shot": False}
                elif not r["alive"] or dist > PILL_RANGE + 0.5:
                    sortie = None
                elif not sortie["shot"] and "F" in r["keys"]:
                    sortie["shot"] = True
                    to_shot.append((r["t"] - sortie["start"]) / 50)
                    before_shot.append(max(0, sortie["arm"] - r["arm"]))
                if last is not None and first is not None:
                    if last["alive"] and not r["alive"]:
                        deaths += 1
                        armour += last["arm"]
                    elif r["alive"] and last["alive"]:
                        armour += max(0, last["arm"] - r["arm"])
                        shells += max(0, last["sh"] - r["sh"])
                last = r
        hits = sum(1 for line in open(os.path.join(run_dir, "robot.log")) if f"Hit by pillbox {target} " in line)
        walls = sum(1 for line in open(os.path.join(run_dir, "robot.log")) if f"Walls for pillbox {target}:" in line)
    except (FileNotFoundError, json.JSONDecodeError):
        return None
    finally:
        if not keep:
            for name in ("trace.jsonl", "events.jsonl", "robot.log", "map.png", "map.bmap"):
                try:
                    os.remove(os.path.join(run_dir, name))
                except FileNotFoundError:
                    pass
    return {"pill": target, "seed": seed, "took": took,
            "seconds": (end - first) / 50 if took and first is not None else None,
            "armour": armour, "hits": hits, "deaths": deaths, "shells": shells, "wallPlans": walls,
            "toShot": to_shot, "beforeShot": before_shot}


def run(sim, robot, map_path, targets, seeds, out, keep, jobs, params=None, carry=0):
    with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as pool:
        futures = [pool.submit(play, sim, robot, map_path, t, seed, out, keep, params, carry)
                   for t in targets for seed in range(1, seeds + 1)]
        return [r for r in (f.result() for f in futures) if r]


def report(name, results, targets, pills):
    print(name)
    print(f"  {'pillbox':>7s} {'at':>10s} {'taken':>6s} {'median s':>8s} {'armour':>7s} {'hits':>5s} "
          f"{'deaths':>6s} {'shells':>6s} {'walls':>5s} {'to shot':>7s} {'arm':>4s} {'sorties':>7s}")
    totals = {"armour": [], "seconds": [], "hits": []}
    for t in targets:
        games = [r for r in results if r["pill"] == t]
        took = [r for r in games if r["took"] and r["seconds"] is not None]
        at = f"({pills[t][0]}, {pills[t][1]})"
        waits = [w for r in games for w in r["toShot"]]
        lost = [a for r in games for a in r["beforeShot"]]
        shot = (f" {statistics.median(waits):7.1f} {statistics.mean(lost):4.1f} {len(waits) / len(games):7.1f}"
                if waits else "")
        if not took:
            print(f"  {t:7d} {at:>10s} {0:2d}/{len(games):<3d}" + " " * 52 + shot)
            continue
        m = {k: statistics.mean(r[k] for r in took) for k in ("armour", "hits", "deaths", "shells", "wallPlans")}
        seconds = statistics.median(r["seconds"] for r in took)
        for k in ("armour", "hits"):
            totals[k].append(m[k])
        totals["seconds"].append(seconds)
        print(f"  {t:7d} {at:>10s} {len(took):2d}/{len(games):<3d} {seconds:8.1f} {m['armour']:7.1f} {m['hits']:5.1f} "
              f"{m['deaths']:6.2f} {m['shells']:6.1f} {m['wallPlans']:5.1f}" + shot)
    taken = sum(1 for r in results if r["took"])
    if totals["armour"]:
        print(f"  all: {taken}/{len(results)} taken, mean of the pillboxes {statistics.mean(totals['seconds']):.1f} s, "
              f"{statistics.mean(totals['armour']):.1f} armour, {statistics.mean(totals['hits']):.1f} hits")


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--sim", required=True)
    p.add_argument("--robot", required=True)
    p.add_argument("--map", default=EVERARD)
    p.add_argument("--seeds", type=int, default=6)
    p.add_argument("--pills", help="the numbers of the pillboxes to take (default: all)")
    p.add_argument("--out", help="the folder for the runs (default: a new temporary folder)")
    p.add_argument("--keep", action="store_true", help="keep the traces and logs of the runs")
    p.add_argument("--jobs", type=int, default=os.cpu_count() or 4)
    p.add_argument("--params", help="a JSON file of take parameters for a tuning build (XBTAKEPARAMS)")
    p.add_argument("--carry", type=int, default=0, help="pillboxes in the tank at the start")
    args = p.parse_args()
    _, pills, _, _ = read_map(args.map)
    targets = [int(t) for t in args.pills.split(",")] if args.pills else list(range(len(pills)))
    out = args.out or tempfile.mkdtemp(prefix="everard-range-")
    params = os.path.abspath(args.params) if args.params else None
    results = run(args.sim, args.robot, args.map, targets, args.seeds, out, args.keep, args.jobs, params, args.carry)
    report(f"{args.robot}", results, targets, pills)
    print(f"Runs in {out}")


if __name__ == "__main__":
    main()
