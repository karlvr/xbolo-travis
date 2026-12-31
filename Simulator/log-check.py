#!/usr/bin/env python3
"""Finds likely faults of the brain in the logs of games.

Reads each robot.log in the given folders and their subfolders, and prints:

- dropped goals: a goal that ends within SHORT seconds of its start, with the
  last log line before it ended. A goal that starts and ends at once usually
  means that its rule and its handler disagree about when it fits;
- loops: the same two or more states again and again within a short time;
- stuck tanks: a tank that gets stuck more than once at one place;
- pauses of the agenda: entries that started again and again without progress.

A few of each are normal. Compare the counts per game of two versions, and read
the log at the places that this prints.

Usage:
  Simulator/log-check.py FOLDER [FOLDER...]
  Simulator/log-check.py --compare OLD_FOLDER NEW_FOLDER
"""
import argparse
import collections
import glob
import os
import re

STEPS_PER_SECOND = 50
# A goal that ends sooner than this, in seconds, did nothing useful.
SHORT = 1.0
# A loop is this many starts of one goal within LOOP_SECONDS seconds.
LOOP_STARTS = 4
LOOP_SECONDS = 10
CHANGE = re.compile(r"^(\w+) → (\w+) \(step (\d+)\)$")
STUCK = re.compile(r"^Stuck at \((\d+), (\d+)\)")
# Lines that do not explain why a goal ended.
NOISE = ("Path:", "Goal:", "Hit ", "Off the ", "Enemies took", "Passing ", "Waited ")


def lines(path):
    """Returns the number and the text of each line of the brain in a log."""
    with open(path, errors="replace") as f:
        return [(n, l.split("[Brain] ", 1)[1].rstrip()) for n, l in enumerate(f, 1) if "[Brain] " in l]


def general(line):
    """Returns `line` without its numbers, so that equal reasons count together."""
    return re.sub(r"-?\d+(\.\d+)?", "N", re.sub(r"\([^)]*\)", "(..)", line))[:90]


def check(folders):
    """Returns the number of games and a Counter of findings, each with the
    place of its first example."""
    found, places = collections.Counter(), {}
    logs = sorted({p for folder in folders for p in glob.glob(os.path.join(folder, "**", "robot.log"), recursive=True)})

    def note(kind, what, path, number):
        found[(kind, what)] += 1
        places.setdefault((kind, what), f"{path}:{number}")

    for path in logs:
        state, since, reason = "scanning", 0, None
        starts = collections.defaultdict(collections.deque)
        stuck = collections.Counter()
        for number, line in lines(path):
            if change := CHANGE.match(line):
                _, new, step = change.group(1), change.group(2), int(change.group(3))
                if state != "scanning" and step - since < SHORT * STEPS_PER_SECOND:
                    note("dropped", f"{state}: {reason or 'no reason in the log'}", path, number)
                if new != "scanning":
                    recent = starts[new]
                    recent.append(step)
                    while recent and step - recent[0] > LOOP_SECONDS * STEPS_PER_SECOND:
                        recent.popleft()
                    if len(recent) >= LOOP_STARTS:
                        note("loop", f"{new}: {reason or 'no reason in the log'}", path, number)
                        recent.clear()
                state, since, reason = new, step, None
            elif place := STUCK.match(line):
                stuck[place.groups()] += 1
                if stuck[place.groups()] > 1:
                    note("stuck again", general(line.split("goal: ")[-1]), path, number)
                reason = general(line)
            elif "starts without progress" in line:
                note("agenda pause", "after starts without progress", path, number)
            elif not line.startswith(NOISE):
                reason = general(line)
    return len(logs), found, places


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("folders", nargs="+")
    p.add_argument("--compare", action="store_true", help="compare two folders, the old version first")
    p.add_argument("--top", type=int, default=12, help="the most common findings of each kind to print")
    args = p.parse_args()
    if args.compare and len(args.folders) != 2:
        p.error("--compare needs two folders")

    groups = [[f] for f in args.folders] if args.compare else [args.folders]
    results = [check(group) for group in groups]
    if any(games == 0 for games, _, _ in results):
        p.error("no robot.log found")
    print("Games: " + " and ".join(str(games) for games, _, _ in results))
    kinds = sorted({kind for _, found, _ in results for kind, _ in found})
    for kind in kinds:
        rates = [sum(n for (k, _), n in found.items() if k == kind) / games for games, found, _ in results]
        print(f"\n{kind}: " + " → ".join(f"{r:.2f}" for r in rates) + " a game")
        names = {what: max(found[(kind, what)] / games for games, found, _ in results)
                 for _, f, _ in results for k, what in f if k == kind}
        for what in sorted(names, key=names.get, reverse=True)[:args.top]:
            each = " → ".join(f"{found[(kind, what)] / games:5.2f}" for games, found, _ in results)
            place = next(places[(kind, what)] for _, _, places in reversed(results) if (kind, what) in places)
            print(f"  {each}  {what}\n         {os.path.relpath(place)}")


if __name__ == "__main__":
    main()
