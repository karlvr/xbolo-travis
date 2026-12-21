#!/usr/bin/env python3
"""Plays robots against an opponent that steals weak pillboxes.

A duel of two standard robots does not show if a robot leaves weak pillboxes
to the enemy, because neither robot waits for them. In these games the
opponent has the play style `thief`: it stays near damaged hostile pillboxes,
takes those that have little armour left, and leaves hostile bases alone.

Each robot under test plays the same seeds. The first robot is the baseline:
for the other robots, the tool also reports the paired difference and its
standard error.

Usage:
  Simulator/thief.py --sim PATH --thief ROBOT --seeds 64 NAME=ROBOT [NAME=ROBOT ...]
                     [--map FILE] [--ticks 90000] [--out DIR]

ROBOT is the path of a "Standard Autopilot.xbolorobot" bundle. The thief must
be a build that has the play style. With --out, finished games are not played
again.
"""
import argparse
import concurrent.futures
import json
import os
import statistics
import subprocess
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
EVERARD = os.path.join(ROOT, "Shared", "Resources", "Everard Island.bmap")
COLUMNS = ["captures", "stolen", "pills held", "pills at end", "deaths", "thief deaths", "bases"]
OWN = ("friendly", "carried")


def play(args, out, name, robot, seed):
    """Plays one game, unless its results are in `out`, and returns its measures in the order of COLUMNS."""
    folder = os.path.join(out, f"{name}-{seed}")
    if not os.path.exists(os.path.join(folder, "summary.json")):
        os.makedirs(folder, exist_ok=True)
        environment = dict(os.environ, XBSTYLE="", XBOPPONENTSTYLE="thief")
        subprocess.run([args.sim, "--vary-starts", "--map", args.map, "--robot", robot,
                        "--opponents", "1", "--opponent-robot", args.thief, "--seed", str(seed),
                        "--ticks", str(args.ticks), "--game-type", "open", "--trace-every", "50", "--out", folder],
                       env=environment, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        trace = os.path.join(folder, "trace.jsonl")
        if os.path.exists(trace):
            os.remove(trace)
    summary = json.load(open(os.path.join(folder, "summary.json")))
    thief = json.load(open(os.path.join(folder, "opponent-1.json")))
    owners, stolen, held, last = {}, 0, 0, 0
    for line in open(os.path.join(folder, "events.jsonl")):
        event = json.loads(line)
        if event["event"] != "pill":
            continue
        held += (event["tick"] - last) * sum(o in OWN for o in owners.values())
        last = event["tick"]
        stolen += event["owner"] == "hostile" and owners.get(event["pill"]) != "hostile"
        owners[event["pill"]] = event["owner"]
    at_end = sum(o in OWN for o in owners.values())
    held += (args.ticks - last) * at_end
    return [len(summary["pillCaptures"]), stolen, held / args.ticks, at_end,
            summary["deaths"], thief["deaths"], summary["bases"]["friendly"]]


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("robots", nargs="+", metavar="NAME=ROBOT")
    parser.add_argument("--sim", required=True)
    parser.add_argument("--thief", required=True)
    parser.add_argument("--seeds", type=int, default=64)
    parser.add_argument("--ticks", type=int, default=90000)
    parser.add_argument("--map", default=EVERARD)
    parser.add_argument("--out")
    args = parser.parse_args()
    robots = [item.split("=", 1) for item in args.robots]
    with tempfile.TemporaryDirectory() as temporary, \
            concurrent.futures.ThreadPoolExecutor(os.cpu_count()) as pool:
        games = {name: [pool.submit(play, args, args.out or temporary, name, robot, seed)
                        for seed in range(1, args.seeds + 1)] for name, robot in robots}
        results = {name: [game.result() for game in played] for name, played in games.items()}
    baseline = results[robots[0][0]]
    print(" " * 12 + "".join(f"{column:>20}" for column in COLUMNS))
    for name, rows in results.items():
        line = f"{name:12}"
        for i in range(len(COLUMNS)):
            cell = f"{statistics.mean(row[i] for row in rows):.2f}"
            if rows is not baseline and len(rows) > 1:
                gaps = [row[i] - base[i] for row, base in zip(rows, baseline)]
                cell += f" {statistics.mean(gaps):+.2f}±{statistics.stdev(gaps) / len(gaps) ** 0.5:.2f}"
            line += f"{cell:>20}"
        print(line)


if __name__ == "__main__":
    main()
