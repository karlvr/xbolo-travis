#!/usr/bin/env python3
"""Searches for an opponent that beats the Standard Autopilot in duels.

The opponent is the robot of a tuning build (Simulator/build-tuning.sh) with
a play style and a set of take parameters. The search changes only these
values, so the opponent plays by the same rules as every other robot.

Each generation plays the champion and a few mutants of it on the same new
seeds, both sides of each seed, against the robot with its shipped values.
The score of an opponent is the pillboxes that it holds over the game minus
those of the robot, plus a tenth of the same difference in bases. A mutant
that scores higher than the champion plays again on more new seeds, and it
becomes the champion only when its total over both sets is still higher.

Usage: Simulator/evolve-opponent.py --build FOLDER --out FOLDER [options]
"""

import argparse
import concurrent.futures
import json
import os
import random
import re
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))

# The values that the search may change: name -> (low, high, step).
# A step of 1 on a range of 0 to 1 is an on/off switch.
GENES = {
    "minArmour": (20, 40, 1),
    "ceaseArmour": (8, 25, 1),
    "basesFirst": (0, 6, 1),
    "basesPerPill": (0.2, 2.0, 0.1),
    "ratioWithOpponents": (0, 1, 1),
    "holdCore": (0, 3, 1),
    "corePills": (1, 3, 1),
    "huntBuilders": (0, 24, 1),
    "huntCarriers": (0, 24, 1),
    "huntReach": (0, 20, 1),
    "deathCost": (50, 400, 10),
    "goOnShells": (4, 20, 1),
    "repairTrips": (0, 100, 5),
    "homeDefence": (0, 4, 0.5),
    "clearCover": (0, 24, 1),
    "basePills": (1, 3, 1),
    "pairPills": (0, 4, 1),
    "burstRetryArmour": (10, 35, 1),
    "burstRetryInterval": (10, 60, 5),
    "finishCoolInterval": (20, 100, 5),
    "hostileShellReserve": (0, 20, 1),
    "fightMinShells": (0, 20, 1),
    "reserveBaseTiles": (0, 40, 2),
    "safeBaseBonus": (0, 30, 2),
    "baseCoverTiles": (0, 80, 5),
    "pillCoverTiles": (0, 80, 5),
    "nearAreaTiles": (0, 40, 5),
    "unfinishedPillTiles": (0, 60, 5),
    "fortMines": (0, 24, 2),
    "hardlinerFirst": (0, 1, 1),
    "refuelForPills": (0, 1, 1),
}
STYLES = ["standard", "fortifier", "thief", "hunter"]

# The shipped values of the genes, from TakeParameters.initial.
SHIPPED = {
    "minArmour": 35, "ceaseArmour": 15, "basesFirst": 3, "basesPerPill": 0.5, "ratioWithOpponents": 0,
    "holdCore": 0, "corePills": 2, "huntBuilders": 12, "huntCarriers": 14, "huntReach": 10,
    "deathCost": 150, "goOnShells": 10, "repairTrips": 60, "homeDefence": 2, "clearCover": 12,
    "basePills": 2, "pairPills": 3, "burstRetryArmour": 20, "burstRetryInterval": 30,
    "finishCoolInterval": 50, "hostileShellReserve": 0, "fightMinShells": 0, "reserveBaseTiles": 20,
    "safeBaseBonus": 0, "baseCoverTiles": 40, "pillCoverTiles": 40, "nearAreaTiles": 15,
    "unfinishedPillTiles": 30, "fortMines": 12, "hardlinerFirst": 0, "refuelForPills": 0,
}


def snap(name, value):
    low, high, step = GENES[name]
    value = min(high, max(low, value))
    return round(round((value - low) / step) * step + low, 3)


def mutate(candidate, rng, count):
    """Returns a copy of the candidate with `count` genes changed, and maybe its style."""
    params = dict(candidate["params"])
    style = candidate["style"]
    for name in rng.sample(sorted(GENES), count):
        low, high, step = GENES[name]
        if high - low <= step:
            params[name] = high if params[name] == low else low
        else:
            params[name] = snap(name, params[name] + rng.gauss(0, (high - low) / 4))
    if rng.random() < 0.15:
        style = rng.choice(STYLES)
    return {"style": style, "params": params}


def random_candidate(rng):
    params = {name: snap(name, rng.uniform(low, high)) for name, (low, high, _) in GENES.items()}
    return {"style": rng.choice(STYLES), "params": params}


NUMBER = r"([-+]?[0-9.]+)"


def play(args, candidate, first_seed, seeds, tag):
    """Plays the duels of one candidate and returns its score and the numbers behind it."""
    work = os.path.join(args.out, "work", tag)
    os.makedirs(work, exist_ok=True)
    params_path = os.path.join(work, "params.json")
    with open(params_path, "w") as f:
        json.dump(candidate["params"], f)
    robot = os.path.join(args.build, "Standard Autopilot.xbolorobot")
    command = [
        sys.executable, os.path.join(HERE, "duel.py"), "--vary-starts",
        "--sim", os.path.join(args.build, "xbolo-sim"), "--a", robot, "--b", robot,
        "--a-env", f"XBTAKEPARAMS={args.robot_params}", "--a-env", "XBSTYLE=standard",
        "--b-env", f"XBTAKEPARAMS={params_path}", "--b-env", f"XBSTYLE={candidate['style']}",
        "--seeds", str(seeds), "--first-seed", str(first_seed),
        "--scenario", os.path.join(HERE, "Scenarios", "everard-duel-long.json"),
        "--game-type", "tournament", "--out", os.path.join(work, "runs"), "--jobs", str(args.jobs),
    ]
    output = subprocess.run(command, capture_output=True, text=True, check=True).stdout
    shutil.rmtree(os.path.join(work, "runs"), ignore_errors=True)
    held = re.search(rf"{NUMBER} ± {NUMBER} bases held over the game, {NUMBER} ± {NUMBER} pillboxes held", output)
    lost = re.search(rf"Lost per game: A {NUMBER} bases and {NUMBER} pillboxes, B {NUMBER} and {NUMBER}", output)
    deaths = re.findall(r"([AB]): (\d+) deaths", output)
    result = {
        "bases": -float(held.group(1)), "basesError": float(held.group(2)),
        "pills": -float(held.group(3)), "pillsError": float(held.group(4)),
        "robotPillLosses": float(lost.group(2)), "opponentPillLosses": float(lost.group(4)),
        "deaths": {name: int(count) for name, count in deaths},
        "games": 2 * seeds,
    }
    result["score"] = result["pills"] + 0.1 * result["bases"]
    return result


def play_all(args, candidates, first_seed, seeds, tag):
    """Plays the duels of several candidates at the same time, on the same seeds."""
    with concurrent.futures.ThreadPoolExecutor(max_workers=args.parallel) as pool:
        futures = [pool.submit(play, args, c, first_seed, seeds, f"{tag}-{i}") for i, c in enumerate(candidates)]
        return [f.result() for f in futures]


def log(args, entry):
    with open(os.path.join(args.out, "log.jsonl"), "a") as f:
        f.write(json.dumps(entry) + "\n")
    print(json.dumps(entry), flush=True)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--build", required=True, help="a folder with xbolo-sim and the tuning robot")
    p.add_argument("--out", required=True, help="the folder for the log and the champion")
    p.add_argument("--robot-params", default=os.path.join(HERE, "Pool", "standard.json"),
                   help="the take parameters of the robot to beat (default: its shipped values)")
    p.add_argument("--generations", type=int, default=15)
    p.add_argument("--mutants", type=int, default=6, help="the mutants in each generation")
    p.add_argument("--genes", type=int, default=3, help="the genes that a mutant changes")
    p.add_argument("--seeds", type=int, default=16, help="the seeds of each generation (two games each)")
    p.add_argument("--starters", type=int, default=6, help="the random candidates of the first generation")
    p.add_argument("--parallel", type=int, default=4, help="the candidates that play at the same time")
    p.add_argument("--jobs", type=int, default=5, help="the games of each candidate at the same time")
    p.add_argument("--seed", type=int, default=1, help="the seed of the search")
    args = p.parse_args()
    os.makedirs(args.out, exist_ok=True)
    rng = random.Random(args.seed)
    next_seed = 1001

    # Generation 0: the shipped values in each style, the pool opponents and random candidates.
    starters = [{"style": style, "params": dict(SHIPPED)} for style in STYLES]
    starters.append({"style": "standard", "params": dict(SHIPPED, ratioWithOpponents=1)})
    starters.append({"style": "standard", "params": dict(SHIPPED, holdCore=2, corePills=1)})
    starters += [random_candidate(rng) for _ in range(args.starters)]
    results = []
    for index, (candidate, result) in enumerate(zip(starters, play_all(args, starters, next_seed, args.seeds, "g0"))):
        log(args, {"generation": 0, "index": index, "candidate": candidate, "result": result})
        results.append((result["score"], candidate))
    next_seed += args.seeds
    champion = max(results, key=lambda r: r[0])[1]

    for generation in range(1, args.generations + 1):
        first = next_seed
        next_seed += args.seeds
        mutants = [mutate(champion, rng, args.genes) for _ in range(args.mutants)]
        best, *others = play_all(args, [champion] + mutants, first, args.seeds, f"g{generation}")
        log(args, {"generation": generation, "index": "champion", "candidate": champion, "result": best})
        challengers = []
        for index, (mutant, result) in enumerate(zip(mutants, others)):
            log(args, {"generation": generation, "index": index, "candidate": mutant, "result": result})
            challengers.append((result["score"], mutant))
        score, mutant = max(challengers, key=lambda r: r[0])
        if score > best["score"]:
            check_first = next_seed
            next_seed += args.seeds
            a, b = play_all(args, [champion, mutant], check_first, args.seeds, f"g{generation}-check")
            accepted = score + b["score"] > best["score"] + a["score"]
            log(args, {"generation": generation, "check": True, "accepted": accepted,
                       "championScore": best["score"] + a["score"], "mutantScore": score + b["score"]})
            if accepted:
                champion = mutant
        with open(os.path.join(args.out, "champion.json"), "w") as f:
            json.dump(champion, f, indent=1)


if __name__ == "__main__":
    main()
