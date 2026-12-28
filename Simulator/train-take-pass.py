#!/usr/bin/env python3
"""Trains a pass network of NeuralTakePass or SteeredTakePass in the take
pass arena.

The search is the evolution strategy of `train-fighter.py`: mirrored random
directions, centred ranks and Adam. Each generation plays every candidate in
the same `--episodes` episodes of `take-pass-arena.py`, so the difference
between two candidates has less noise than the score of each. A new
generation plays new episodes. The fitness of a candidate is its mean
episode score (`take-pass-arena.score`): a death ranks below everything,
then less time to kill the pillbox, then more armour left, then more shells
left.

With `--shape keys`, the network adds its outputs to the choice of the
scripted pass (NeuralTakePass in TakePassController.swift). With `--shape
steer`, the network moves the heading and the speed of the scripted pass
(SteeredTakePass in SteeredTakePass.swift). The output layer starts at 0, so
the search starts from the scripted pass.

Each `--check-every` generations, the current network plays a fixed set of
`--check-episodes` episodes, the same each time. The best network by this
check goes to best.json. The tool appends each generation to log.jsonl,
writes the current network to network.json and its state to state.json.
`--resume` goes on from state.json.

The robot must be built with the compilation condition FIGHT_TUNING
(`Simulator/build-tuning.sh`).

Usage:
  Simulator/train-take-pass.py --sim SIM --robot TUNING_ROBOT --out DIR [--params JSON]
                               [--generations 1] [--pairs 24] [--episodes 96]
"""
import argparse
import importlib.util
import json
import math
import os
import random
import shutil
import statistics
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))


def load(name, file):
    spec = importlib.util.spec_from_file_location(name, os.path.join(HERE, file))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


arena = load("take_pass_arena", "take-pass-arena.py")
fighter = load("train_fighter", "train-fighter.py")

# The inputs and the outputs of each shape of network. They must be
# TakePassFeatures.count and TakePassChoice.optionCount for "keys", and
# SteeredTakePassFeatures.count and SteeredTakePass.outputCount for "steer".
SHAPES = {"keys": (26, 8), "steer": (24, 2)}
INPUTS, OUTPUTS = SHAPES["keys"]
# The first seed of the episodes of the check, far from the seeds of the
# generations.
CHECK_FIRST_SEED = 900000


def parameter_count(hidden):
    return hidden * INPUTS + hidden + OUTPUTS * hidden + OUTPUTS


def initial_parameters(hidden, rng):
    """Returns random weights for the hidden layer and zeros for its biases and
    for the output layer, in the order of FightNetwork."""
    scale = 1.0 / math.sqrt(INPUTS)
    return [rng.gauss(0.0, scale) for _ in range(hidden * INPUTS)] + [0.0] * (hidden + OUTPUTS * hidden + OUTPUTS)


def write_network(path, hidden, parameters):
    with open(path, "w") as f:
        json.dump({"inputs": INPUTS, "hidden": hidden, "outputs": OUTPUTS, "parameters": parameters}, f)


def evaluate(args, networks, seeds, work):
    """Plays each network of `networks` (JSON files) in the episodes of
    `seeds`, all in one pool of jobs, and returns the results of each."""
    import concurrent.futures
    plan = [(n, s) for n in range(len(networks)) for s in seeds]
    with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as pool:
        results = list(pool.map(lambda item: arena.play(args.sim, args.robot, item[1], work, args.params,
                                                        networks[item[0]]), plan))
    out = [[] for _ in networks]
    for (n, _), r in zip(plan, results):
        if r:
            r["score"] = arena.score(r, args.hit_seconds)
        out[n].append(r)
    failed = sum(r is None for r in results)
    if failed * 2 > len(results):
        raise SystemExit(f"{failed} of {len(results)} episodes failed: check that the network fits the robot "
                         f"({INPUTS} inputs, {OUTPUTS} outputs) and that the robot is a tuning build")
    return out


def summary(results):
    """Returns the mean score, the kills, the deaths and the median seconds of a kill."""
    good = [r for r in results if r]
    kills = [r["seconds"] for r in good if r["killed"]]
    return {"score": statistics.mean(r["score"] if r else 0.0 for r in results),
            "kills": len(kills), "deaths": sum(r["died"] for r in good),
            "median": statistics.median(kills) if kills else None,
            "hits": statistics.mean(r["hits"] for r in good) if good else None}


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--sim", required=True)
    p.add_argument("--robot", required=True)
    p.add_argument("--params", help="the take parameters (JSON); they must turn takeNet on")
    p.add_argument("--out", required=True)
    p.add_argument("--hidden", type=int, default=16)
    p.add_argument("--generations", type=int, default=1)
    p.add_argument("--pairs", type=int, default=24)
    p.add_argument("--episodes", type=int, default=96, help="the episodes of each candidate (default 96)")
    p.add_argument("--sigma", type=float, default=0.1)
    p.add_argument("--rate", type=float, default=0.02)
    p.add_argument("--decay", type=float, default=0.005)
    p.add_argument("--check-every", type=int, default=10)
    p.add_argument("--check-episodes", type=int, default=384)
    p.add_argument("--first-seed", type=int, default=1000)
    p.add_argument("--jobs", type=int, default=os.cpu_count() or 4)
    p.add_argument("--seed", type=int, default=1)
    p.add_argument("--resume", action="store_true")
    p.add_argument("--shape", choices=sorted(SHAPES), default="keys")
    p.add_argument("--hit-seconds", type=float, default=0.0,
                   help="the seconds that each hit on the tank costs in the score of a kill (default 0)")
    args = p.parse_args()
    args.params = os.path.abspath(args.params) if args.params else None

    os.makedirs(args.out, exist_ok=True)
    global INPUTS, OUTPUTS
    INPUTS, OUTPUTS = SHAPES[args.shape]
    work = tempfile.mkdtemp(prefix="take-pass-train-")
    nets = os.path.join(args.out, "work")
    os.makedirs(nets, exist_ok=True)
    state_path = os.path.join(args.out, "state.json")
    n = parameter_count(args.hidden)
    adam = fighter.Adam(n, args.rate, args.decay)
    if args.resume and os.path.exists(state_path):
        with open(state_path) as f:
            state = json.load(f)
        theta, adam.m, adam.v, adam.t = state["theta"], state["m"], state["v"], state["t"]
        start, best_check = state["generation"], state["bestCheck"]
    else:
        theta = initial_parameters(args.hidden, random.Random(args.seed))
        start, best_check = 0, None

    for generation in range(start, args.generations):
        began = time.time()
        rng = random.Random(args.seed * 1000003 + generation)
        directions = [[rng.gauss(0.0, 1.0) for _ in range(n)] for _ in range(args.pairs)]
        paths = []
        for k, eps in enumerate(directions):
            for sign in (1, -1):
                path = os.path.join(nets, f"candidate-{k}-{'p' if sign > 0 else 'm'}.json")
                write_network(path, args.hidden, [t + sign * args.sigma * e for t, e in zip(theta, eps)])
                paths.append(path)
        current = os.path.join(nets, "current.json")
        write_network(current, args.hidden, theta)
        first = args.first_seed + generation * args.episodes
        results = evaluate(args, paths + [current], range(first, first + args.episodes), work)
        stats = [summary(r) for r in results]
        fits = [s["score"] for s in stats[:-1]]
        ranks = fighter.centred_ranks(fits)
        gradient = [0.0] * n
        for k, eps in enumerate(directions):
            weight = (ranks[2 * k] - ranks[2 * k + 1]) / (2 * args.pairs * args.sigma)
            for j, e in enumerate(eps):
                gradient[j] += weight * e
        adam.step(theta, gradient)

        entry = {"generation": generation + 1, "firstSeed": first, "before": stats[-1],
                 "meanOfScores": statistics.mean(fits), "bestScore": max(fits),
                 "norm": math.sqrt(sum(t * t for t in theta))}
        if (generation + 1) % args.check_every == 0:
            write_network(current, args.hidden, theta)
            check = summary(evaluate(args, [current], range(CHECK_FIRST_SEED, CHECK_FIRST_SEED + args.check_episodes),
                                     work)[0])
            entry["check"] = check
            if best_check is None or check["score"] > best_check:
                best_check = check["score"]
                write_network(os.path.join(args.out, "best.json"), args.hidden, theta)
        entry["seconds"] = time.time() - began
        with open(os.path.join(args.out, "log.jsonl"), "a") as f:
            f.write(json.dumps(entry) + "\n")
        write_network(os.path.join(args.out, "network.json"), args.hidden, theta)
        with open(state_path, "w") as f:
            json.dump({"generation": generation + 1, "theta": theta, "m": adam.m, "v": adam.v, "t": adam.t,
                       "bestCheck": best_check}, f)
        b = stats[-1]
        line = (f"generation {generation + 1}: before the step {b['score']:.1f} ({b['kills']} kills, "
                f"{b['deaths']} deaths), candidates {entry['meanOfScores']:.1f} on average, best {entry['bestScore']:.1f}")
        if "check" in entry:
            c = entry["check"]
            line += f"; check {c['score']:.1f} ({c['kills']} kills, {c['deaths']} deaths, median {c['median']})"
        print(line + f"; {entry['seconds']:.0f} s", flush=True)
    shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    main()
