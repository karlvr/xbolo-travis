#!/usr/bin/env python3
"""Tunes the weights of the choice of targets and refuel bases in duels.

The search is the separable CMA-ES of `tune-fight.py`. Each candidate is a
set of take parameters (TARGET_PARAMETERS). It plays duels on Everard Island
against the same robot with the values of the normal build, once in each
seat on each seed, and its fitness is its mean lead per game in pillboxes
held over the game, counted `--pill-weight` times, plus bases held over the
game. All candidates of a generation play the same seeds, so the difference
between two candidates has much less noise than the fitness of each. A new
generation plays new seeds.

The robot must be built with the compilation condition FIGHT_TUNING
(`Simulator/build-tuning.sh`): it reads the take parameters of the candidate
from the JSON file that XBTAKEPARAMS names, and the simulator gives the
opponent the file that XBOPPONENTTAKEPARAMS names (none here, so the opponent
plays with the values of the normal build).

The tool appends each generation to log.jsonl in --out and writes the mean of
the search distribution to mean.json. `--resume` goes on from the log.

Usage:
  Simulator/tune-targets.py --sim SIM --robot TUNING_ROBOT --out DIR [--seeds 16] [--population 8]
"""
import argparse
import concurrent.futures
import importlib.util
import json
import math
import os
import random
import shutil
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import gamestats  # noqa: E402

spec = importlib.util.spec_from_file_location("tune_fight", os.path.join(HERE, "tune-fight.py"))
tune_fight = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tune_fight)
SepCMA = tune_fight.SepCMA

# The take parameters to tune: name, value of the normal build, lowest and
# highest value.
TARGET_PARAMETERS = [
    ("baseCoverTiles", 40, 5, 100),
    ("baseArmourTiles", 0.5, 0, 2),
    ("nearAreaTiles", 15, 0, 40),
    ("pillArmourTiles", 2, 0, 6),
    ("pillCoverTiles", 40, 5, 100),
    ("unfinishedPillTiles", 30, 0, 60),
    ("targetPathWeight", 1, 0, 2),
    ("missedShellTicks", 40, 0, 120),
    ("missedArmourTicks", 40, 0, 120),
]
NAMES = [p[0] for p in TARGET_PARAMETERS]
INITIAL = [p[1] for p in TARGET_PARAMETERS]
LOW = [p[2] for p in TARGET_PARAMETERS]
HIGH = [p[3] for p in TARGET_PARAMETERS]


def to_values(x):
    return {n: LOW[i] + min(1.0, max(0.0, x[i])) * (HIGH[i] - LOW[i]) for i, n in enumerate(NAMES)}


def to_point(values):
    return [(values[n] - LOW[i]) / (HIGH[i] - LOW[i]) for i, n in enumerate(NAMES)]


def play_duel(args, params, seed, first, run_dir):
    """Plays one duel with the candidate as the first player when `first`,
    and returns its lead (pillboxes held over the game, bases held over the
    game), or None when the simulator gives no result."""
    os.makedirs(run_dir, exist_ok=True)
    env = dict(os.environ)
    env.pop("XBTAKEPARAMS", None)
    if first:
        env["XBTAKEPARAMS"] = params
        env["XBOPPONENTTAKEPARAMS"] = ""
    else:
        env["XBOPPONENTTAKEPARAMS"] = params
    command = [args.sim, "--scenario", args.scenario, "--seed", str(seed), "--out", run_dir, "--opponents", "1",
               "--robot", args.robot, "--opponent-robot", args.robot, "--vary-starts", "--trace-every", "1000"]
    if args.ticks:
        command += ["--ticks", str(args.ticks)]
    subprocess.run(command, capture_output=True, text=True, env=env)
    summary_path = os.path.join(run_dir, "summary.json")
    if not os.path.exists(summary_path):
        # The simulator stopped, for example on an assertion of the engine.
        # The duel does not count.
        print(f"no result for seed {seed} ({'first' if first else 'second'} seat) of {params}", flush=True)
        shutil.rmtree(run_dir, ignore_errors=True)
        return None
    with open(summary_path) as f:
        summary = json.load(f)
    stats = gamestats.holdings(run_dir, summary["ticks"])
    shutil.rmtree(run_dir, ignore_errors=True)
    sign = 1 if first else -1
    return sign * stats["pills"], sign * stats["bases"]


def evaluate_all(args, candidates, first_seed, work):
    """Plays the duels of all `candidates` (dictionaries of values) in one
    pool of jobs and returns the fitness, the pillbox lead and the base lead of
    each."""
    paths = []
    for k, values in enumerate(candidates):
        path = os.path.join(work, f"candidate-{k}.json")
        with open(path, "w") as f:
            json.dump(values, f)
        paths.append(path)
    plan = [(k, seed, first) for k in range(len(candidates)) for seed in range(first_seed, first_seed + args.seeds)
            for first in (True, False)]
    results = [[] for _ in candidates]

    def run(item):
        k, seed, first = item
        return k, play_duel(args, paths[k], seed, first, os.path.join(work, f"run-{k}-{seed}-{int(first)}"))

    with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as pool:
        for k, result in pool.map(run, plan):
            if result is not None:
                results[k].append(result)
    out = []
    for r in results:
        pills = sum(x[0] for x in r) / len(r)
        bases = sum(x[1] for x in r) / len(r)
        out.append((args.pill_weight * pills + bases, pills, bases))
    return out


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--sim", required=True)
    p.add_argument("--robot", required=True, help="the robot bundle of the tuning build")
    p.add_argument("--out", required=True)
    p.add_argument("--scenario", default=os.path.join(HERE, "Scenarios", "everard-duel-long.json"))
    p.add_argument("--ticks", type=int, default=0, help="the ticks of a duel (default: the scenario's)")
    p.add_argument("--generations", type=int, default=12)
    p.add_argument("--population", type=int, default=8)
    p.add_argument("--seeds", type=int, default=16, help="the seeds of each evaluation, two duels each")
    p.add_argument("--first-seed", type=int, default=500000)
    p.add_argument("--sigma", type=float, default=0.2)
    p.add_argument("--pill-weight", type=float, default=2.0)
    p.add_argument("--jobs", type=int, default=max(1, (os.cpu_count() or 4) // 2))
    p.add_argument("--seed", type=int, default=1)
    p.add_argument("--resume", action="store_true")
    args = p.parse_args()

    os.makedirs(args.out, exist_ok=True)
    work = os.path.join(args.out, "work")
    os.makedirs(work, exist_ok=True)
    log_path = os.path.join(args.out, "log.jsonl")
    cma = SepCMA(to_point(dict(zip(NAMES, INITIAL))), args.sigma, args.population, random.Random(args.seed))
    start = 0
    if args.resume and os.path.exists(log_path):
        with open(log_path) as f:
            lines = [json.loads(line) for line in f]
        if lines:
            last = lines[-1]
            cma.mean, cma.sigma, cma.c = last["mean"], last["sigma"], last["c"]
            cma.p_sigma, cma.p_c, cma.generation = last["p_sigma"], last["p_c"], last["generation"]
            cma.rng = random.Random(args.seed * 1000 + last["generation"])
            start = last["generation"]
    for generation in range(start, args.generations):
        began = time.time()
        first_seed = args.first_seed + generation * args.seeds
        points = cma.ask()
        # The mean of the distribution plays too, as a reference.
        results = evaluate_all(args, [to_values(x) for x in points] + [to_values(cma.mean)], first_seed, work)
        fits = [r[0] for r in results[:-1]]
        reference = results[-1]
        best = max(range(len(points)), key=lambda k: fits[k])
        cma.tell(fits)
        entry = {"generation": cma.generation, "firstSeed": first_seed, "meanBefore": reference,
                 "best": results[best], "bestValues": to_values(points[best]),
                 "candidates": [{"values": to_values(x), "result": r} for x, r in zip(points, results)],
                 "mean": cma.mean, "sigma": cma.sigma, "c": cma.c, "p_sigma": cma.p_sigma, "p_c": cma.p_c,
                 "meanValues": to_values(cma.mean), "seconds": time.time() - began}
        with open(log_path, "a") as f:
            f.write(json.dumps(entry) + "\n")
        with open(os.path.join(args.out, "mean.json"), "w") as f:
            json.dump(to_values(cma.mean), f, indent=1)
        print(f"generation {cma.generation}: the mean before the update led by {reference[1]:+.2f} pillboxes and "
              f"{reference[2]:+.2f} bases; the best candidate {results[best][1]:+.2f} and {results[best][2]:+.2f}; "
              f"sigma {cma.sigma:.3f}; {time.time() - began:.0f} s", flush=True)


if __name__ == "__main__":
    main()
