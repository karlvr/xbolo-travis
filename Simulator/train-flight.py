#!/usr/bin/env python3
"""Measures and models the outcome of the choice between a fight and a retreat.

A robot built with the compilation condition FIGHT_TUNING writes a flight
log when the environment variable XBFLIGHTLOG names a file (see
FlightLog.swift): one line for each tick on which an enemy tank hunts it,
with the advice of the rules and the advice that it follows, and one line for
each death. With XBFLIGHTEXPLORE, a random share of the choices swaps a fight
for a retreat or a retreat for a fight. Each game folder holds the logs of
both players.

A choice is a tick on which the robot drew whether to swap the advice of the
rules (`draw` 1 or 2 in the log). Its outcome is whether the tank dies, and whether the
enemy tank dies, within --horizon seconds. Its value is the second minus the
first.

The swaps are random, so the tool first compares the swapped choices with the
others of the same advice of the rules, as a controlled experiment. Then it
fits two logistic models of the deaths, each with its own weights for a fight
and for a retreat, and prints the choices for which the model expects the
other advice to do better, by armour.

Usage:
  Simulator/train-flight.py DIR [--horizon 10] [--holdout-share 0.25]
"""
import argparse
import collections
import glob
import json
import math
import os
import random

FEATURES = ["one", "armour", "shells", "distance", "approach", "enemyArmour", "chaseRate", "canShoot", "baseTiles",
            "noBase", "weaker"]


def features(line):
    base = line["base"]
    return [1.0, line["arm"] / 40, min(line["sh"], 40) / 40, line["d"] / 10, line["ap"] / 3, line["earm"] / 40,
            line["rate"] / 0.5, float(line["shoot"]), (base if base >= 0 else 0) / 40, 1.0 if base < 0 else 0.0,
            1.0 if line["arm"] < line["earm"] else 0.0]


def load_game(folder, horizon_ticks):
    """Returns the choices of both players of one game: (features, rule
    advice, followed advice, own death, enemy death, armour)."""
    logs = {}
    deaths = collections.defaultdict(list)
    for path in glob.glob(os.path.join(folder, "flight-*.jsonl")):
        lines = []
        with open(path) as f:
            for text in f:
                try:
                    lines.append(json.loads(text))
                except json.JSONDecodeError:
                    pass
        for line in lines:
            if line.get("death"):
                deaths[line["me"]].append(line["t"])
        if lines:
            logs[lines[0]["me"]] = lines
    choices = []
    for me, lines in logs.items():
        for line in lines:
            # A draw (`draw` 1 or 2) is a choice of the rules that the swap
            # kept or swapped at random. Other ticks follow from earlier draws.
            if line.get("death") or not line.get("draw"):
                continue
            t = line["t"]
            own = any(t < d <= t + horizon_ticks for d in deaths[me])
            enemy = any(t < d <= t + horizon_ticks for d in deaths[line["en"]])
            choices.append((features(line), line["rule"], line["adv"], 1 if own else 0, 1 if enemy else 0, line["arm"]))
    return choices


def sigmoid(z):
    if z >= 0:
        return 1 / (1 + math.exp(-z))
    e = math.exp(z)
    return e / (1 + e)


def fit_logistic(rows, epochs=400, rate=0.05, l2=1e-3):
    """Fits a logistic regression on (features, label) rows with Adam."""
    n = len(rows[0][0])
    w, m, v = [0.0] * n, [0.0] * n, [0.0] * n
    for epoch in range(1, epochs + 1):
        grad = [l2 * x for x in w]
        for f, y in rows:
            p = sigmoid(sum(a * b for a, b in zip(w, f)))
            for k in range(n):
                grad[k] += (p - y) * f[k] / len(rows)
        for k in range(n):
            m[k] = 0.9 * m[k] + 0.1 * grad[k]
            v[k] = 0.999 * v[k] + 0.001 * grad[k] ** 2
            w[k] -= rate * (m[k] / (1 - 0.9 ** epoch)) / (math.sqrt(v[k] / (1 - 0.999 ** epoch)) + 1e-8)
    return w


def mean_se(xs):
    if len(xs) < 2:
        return float("nan"), float("nan")
    m = sum(xs) / len(xs)
    return m, math.sqrt(sum((x - m) ** 2 for x in xs) / (len(xs) - 1) / len(xs))


def with_action(f, action):
    """The features of a choice with separate weights for a fight and for a retreat."""
    fight = 1.0 if action == "fight" else 0.0
    return [x * fight for x in f] + [x * (1 - fight) for x in f]


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("dirs", nargs="+")
    parser.add_argument("--horizon", type=float, default=10)
    parser.add_argument("--holdout-share", type=float, default=0.25)
    parser.add_argument("--swap-share", type=float, default=0.3, help="the XBFLIGHTEXPLORE of the logs")
    args = parser.parse_args()
    folders = sorted(f for d in args.dirs for f in glob.glob(os.path.join(d, "seed-*")))
    random.Random(1).shuffle(folders)
    cut = int(len(folders) * args.holdout_share)
    games = [load_game(f, int(args.horizon * 50)) for f in folders]
    test = [c for g in games[:cut] for c in g]
    train = [c for g in games[cut:] for c in g]
    everything = test + train
    print(f"{len(folders)} games, {len(everything)} choices; deaths within {args.horizon:.0f} s")

    print("\nThe experiment: the swapped choices against the others with the same advice of the rules")
    for rule in ("retreat", "fight"):
        groups = {}
        for c in everything:
            if c[1] == rule:
                groups.setdefault(c[2], []).append(c)
        for followed, cs in sorted(groups.items()):
            own = mean_se([c[3] for c in cs])
            enemy = mean_se([c[4] for c in cs])
            value = mean_se([c[4] - c[3] for c in cs])
            print(f"  rules {rule:7s}, followed {followed:7s}: {len(cs):5d} choices, own death {own[0]:.3f} ± {own[1]:.3f}, "
                  f"enemy death {enemy[0]:.3f} ± {enemy[1]:.3f}, value {value[0]:+.3f} ± {value[1]:.3f}")
        print(f"  by armour, value of following the other advice minus following the rules ({rule}):")
        for low, high in ((0, 10), (10, 20), (20, 30), (30, 41)):
            kept = [c[4] - c[3] for c in everything if c[1] == rule and c[2] == rule and low <= c[5] < high]
            swapped = [c[4] - c[3] for c in everything if c[1] == rule and c[2] != rule and low <= c[5] < high]
            if len(kept) > 5 and len(swapped) > 5:
                a, sa = mean_se(kept)
                b, sb = mean_se(swapped)
                print(f"    armour {low:2d}-{high - 1:2d}: {b - a:+.3f} ± {math.sqrt(sa * sa + sb * sb):.3f} "
                      f"({len(kept)} kept, {len(swapped)} swapped)")

    # The models: own death and enemy death, by the features and the followed advice.
    own_model = fit_logistic([(with_action(c[0], c[2]), c[3]) for c in train])
    enemy_model = fit_logistic([(with_action(c[0], c[2]), c[4]) for c in train])

    def value(f, action):
        x = with_action(f, action)
        return sigmoid(sum(a * b for a, b in zip(enemy_model, x))) - sigmoid(sum(a * b for a, b in zip(own_model, x)))

    def log_loss(model, index):
        total = 0.0
        for c in test:
            p = sigmoid(sum(a * b for a, b in zip(model, with_action(c[0], c[2]))))
            total += -math.log(max(1e-9, p if c[index] else 1 - p))
        return total / len(test)

    base_own = sum(c[3] for c in train) / len(train)
    base_enemy = sum(c[4] for c in train) / len(train)
    flat = lambda rate, index: sum(-math.log(rate if c[index] else 1 - rate) for c in test) / len(test)
    print(f"\nHeld-out log loss: own death {log_loss(own_model, 3):.4f} (flat {flat(base_own, 3):.4f}), "
          f"enemy death {log_loss(enemy_model, 4):.4f} (flat {flat(base_enemy, 4):.4f})")

    # On the held-out swapped choices, an unbiased check of the policy of
    # the model: where it prefers the followed advice, compare with the
    # others.
    print("\nHeld-out check of the model: the value of the choices where the followed advice is the one the model prefers")
    agree, disagree = [], []
    for c in test:
        other = "retreat" if c[2] == "fight" else "fight"
        (agree if value(c[0], c[2]) >= value(c[0], other) else disagree).append(c[4] - c[3])
    a, sa = mean_se(agree)
    d, sd = mean_se(disagree)
    print(f"  model agrees with the followed advice: {len(agree)} choices, value {a:+.3f} ± {sa:.3f}")
    print(f"  model prefers the other advice:        {len(disagree)} choices, value {d:+.3f} ± {sd:.3f}")

    # The value of a policy from the random swaps (inverse propensity): a
    # choice counts when the policy picks the advice that the tank followed,
    # divided by the chance of that advice. The same held-out choices give
    # the value of the rules, so the difference has less noise.
    print("\nHeld-out value of a policy, from the random swaps (inverse propensity, swap share %.2f):" % args.swap_share)
    def propensity(c):
        return args.swap_share if c[2] != c[1] else 1 - args.swap_share
    policies = {
        "rules": lambda c: c[1],
        "always fight": lambda c: "fight",
        "always retreat": lambda c: "retreat",
        "model": lambda c: "fight" if value(c[0], "fight") >= value(c[0], "retreat") else "retreat",
    }
    scores = {}
    for name, policy in policies.items():
        scores[name] = [(c[4] - c[3]) * (1 if policy(c) == c[2] else 0) / propensity(c) for c in test]
    for name in policies:
        diff = [a - b for a, b in zip(scores[name], scores["rules"])]
        m, se = mean_se(diff)
        print(f"  {name:15s} value {sum(scores[name]) / len(test):+.3f}, minus the rules {m:+.3f} ± {se:.3f}")

    print("\nShare of the choices of the rules that the model would swap, by advice of the rules and armour:")
    for rule in ("retreat", "fight"):
        for low, high in ((0, 10), (10, 20), (20, 30), (30, 41)):
            cs = [c for c in everything if c[1] == rule and low <= c[5] < high]
            if cs:
                other = "fight" if rule == "retreat" else "retreat"
                swaps = sum(1 for c in cs if value(c[0], other) > value(c[0], rule))
                print(f"  {rule:7s} armour {low:2d}-{high - 1:2d}: {swaps}/{len(cs)}")
    print("\nweights (fight, then retreat):")
    for name, model in (("own death", own_model), ("enemy death", enemy_model)):
        n = len(FEATURES)
        print(f"  {name}:")
        for k, feature in enumerate(FEATURES):
            print(f"    {feature:12s} {model[k]:7.3f} {model[n + k]:7.3f}")


if __name__ == "__main__":
    main()
