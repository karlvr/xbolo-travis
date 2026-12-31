#!/usr/bin/env python3
"""Checks that a change of the code did not change how the robot plays.

Plays a fixed set of games with a reference build and with a new build, and
compares each game: every tick of the trace, every event, and every line of
the robot's log. The set has each scenario and drill, Everard Island alone,
and duels in which the robot plays with each file of parameters in Pool/, with
each play style, and with the parameters in ALL_RULES, so that it also covers
rules that are off by default. The robots must come from build-tuning.sh.

Use it after a refactoring. A change that is meant to change the play needs
duels instead (duel.py).

  Simulator/same-play.py --save FILE BUILD       play the reference games
  Simulator/same-play.py --compare FILE BUILD    compare with the reference

BUILD is the folder with xbolo-sim and Travis.xbolorobot. The exit code is 0
when all games are the same. --keep keeps the runs, to look at a difference.
"""

import argparse
import concurrent.futures
import glob
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time

from tools import HERE

DUEL_TICKS = 30000
# The ticks of the duel with each play style. The thief can search a path on
# every tick, which makes its games very slow.
STYLES = {"fortifier": DUEL_TICKS, "hunter": DUEL_TICKS, "thief": 3000}
# The value 1 switches on the rules that are off by default, all at once.
ALL_RULES = "all-rules"


def off_parameters():
    """Returns the names of the parameters with the default 0 or false."""
    names = set()
    for path in glob.glob(os.path.join(HERE, "..", "Travis", "Foundation", "Parameters", "*.swift")):
        names.update(re.findall(r"^    @\w+ var (\w+)(?:: Float)? = (?:0|false)$", open(path).read(), re.M))
    return sorted(names)


def games(work):
    """Returns (name, arguments, environment) for each game."""
    result = []
    for folder in ("Scenarios", "Drills", "Takes"):
        for path in sorted(glob.glob(os.path.join(HERE, folder, "*.json"))):
            name = os.path.splitext(os.path.basename(path))[0]
            if not name.startswith("everard"):
                result.append((f"{folder}/{name}", ["--scenario", path, "--seed", "1"], {}))
    duel = os.path.join(HERE, "Scenarios", "everard-duel-long.json")
    base = ["--scenario", duel, "--vary-starts", "--game-type", "tournament", "--ticks", str(DUEL_TICKS)]
    result.append(("everard/alone", ["--scenario", os.path.join(HERE, "Scenarios", "everard-pills.json"),
                                     "--seed", "2", "--ticks", "60000"], {}))
    result += [(f"duel/{seed}", base + ["--seed", str(seed)], {}) for seed in range(1, 7)]
    result += [(f"four/{seed}", base + ["--seed", str(seed), "--opponents", "3"], {}) for seed in (11, 12)]
    for path in sorted(glob.glob(os.path.join(HERE, "Pool", "*.json"))):
        name = os.path.splitext(os.path.basename(path))[0]
        result.append((f"pool/{name}", base + ["--seed", "21"], {"XBTAKEPARAMS": path}))
    result += [(f"style/{style}", base + ["--seed", "22", "--ticks", str(ticks)], {"XBSTYLE": style})
               for style, ticks in STYLES.items()]
    names = off_parameters()
    for part in range(4):
        path = os.path.join(work, f"rules-{part}.json")
        with open(path, "w") as f:
            json.dump({name: 1 for name in names[part::4]}, f)
        result.append((f"{ALL_RULES}/{part}", base + ["--seed", str(31 + part)], {"XBTAKEPARAMS": path}))
    result.append(("decisions", base + ["--seed", "41"], {"XBDECISIONS": "1"}))
    return result


def digest(path, clean=None):
    """Returns the hash of a file, or None when the game did not write it."""
    if not os.path.exists(path):
        return None
    total = hashlib.sha256()
    with open(path, errors="replace") as f:
        for line in f:
            total.update((clean(line) if clean else line).encode())
    return total.hexdigest()


def play(build, work, keep, verbose, game):
    """Plays one game and returns the hashes of what it wrote."""
    name, arguments, environment = game
    out = os.path.join(work, name.replace("/", "-"))
    robot = os.path.join(build, "Travis.xbolorobot")
    started = time.time()
    done = subprocess.run([os.path.join(build, "xbolo-sim"), "--robot", robot, "--opponent-robot", robot,
                           "--out", out] + arguments,
                          env={**os.environ, **environment}, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    result = {"played": os.path.exists(os.path.join(out, "summary.json")), "crashed": done.returncode < 0,
              "trace": digest(os.path.join(out, "trace.jsonl")), "events": digest(os.path.join(out, "events.jsonl")),
              # Without the time and the process in front of each line.
              "log": digest(os.path.join(out, "robot.log"), lambda line: re.sub(r"^.*?\] ", "", line, count=1))}
    if not keep:
        shutil.rmtree(out, ignore_errors=True)
    if verbose:
        print(f"{time.time() - started:6.1f} s  {name}", flush=True)
    return name, result


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("build", help="the folder with xbolo-sim and Travis.xbolorobot of a tuning build")
    group = p.add_mutually_exclusive_group(required=True)
    group.add_argument("--save", help="save the games of the reference to this file")
    group.add_argument("--compare", help="compare the games with the reference in this file")
    p.add_argument("--keep", help="keep the runs in this folder")
    p.add_argument("--times", action="store_true", help="print the time of each game")
    p.add_argument("--jobs", type=int, default=max(1, (os.cpu_count() or 4) - 4), help="the games at the same time")
    args = p.parse_args()

    work = args.keep or tempfile.mkdtemp(prefix="xbolo-same-")
    os.makedirs(work, exist_ok=True)
    with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as pool:
        # The long games first, so that they do not run alone at the end.
        results = dict(pool.map(lambda game: play(os.path.abspath(args.build), work, args.keep, args.times, game),
                                reversed(games(work))))
    if not args.keep:
        shutil.rmtree(work, ignore_errors=True)
    bad = [name for name, r in results.items() if not r["played"] or r["crashed"]]
    if bad:
        print("no result or a crash:", ", ".join(sorted(bad)))
    if args.save:
        with open(args.save, "w") as f:
            json.dump(results, f, indent=1, sort_keys=True)
        print(f"{len(results)} games saved")
        sys.exit(1 if bad else 0)
    with open(args.compare) as f:
        reference = json.load(f)
    differ = {name: [key for key in ("trace", "events", "log") if reference.get(name, {}).get(key) != r[key]]
              for name, r in sorted(results.items())}
    differ = {name: keys for name, keys in differ.items() if keys}
    for name, keys in differ.items():
        print(f"{name}: different {', '.join(keys)}")
    print(f"{len(results) - len(differ)} of {len(results)} games are the same")
    sys.exit(1 if bad or differ or set(reference) != set(results) else 0)


if __name__ == "__main__":
    main()
