#!/usr/bin/env python3
"""Fits the chance that a pillbox shell hits the tank, from danger logs.

A robot built with the compilation condition FIGHT_TUNING writes a danger
log when the environment variable XBDANGERLOG names a file (see
DangerLog.swift). Each line is one tick on which a live hostile pillbox is
near the tank: what the player sees of the tank and of each such pillbox.
The line of a tick on which the tank lost armour has `lost`, and a death has
its own line.

The model gives each pillbox near the tank a rate of hits for each tick:

    rate = sigmoid(w . features) / interval

where `interval` is the estimated fire interval of the pillbox in ticks, so
that a pillbox that fires twice as often lands twice as many hits. The chance
of a hit on a tick is 1 - exp(-sum of the rates). The features of a pillbox
are those that a path planner knows for a tile: the distance, whether the
player sees a clear line from the pillbox, the cost of the terrain, forest and
a boat. With `--live`, the model also reads the speed of the tank and its
direction relative to the pillbox, which a planner does not know.

The tool fits the weights by maximum likelihood with Adam, on all games but
the held-out seeds, and prints the log-likelihood of the held-out games
against the hand-made curve of WorldModel.hitChance, with a table of
predicted and observed hits by distance. It writes the weights as JSON.

Usage:
  Simulator/train-danger.py LOGDIR [LOGDIR ...] [--holdout-from SEED] [--live] [--out FILE]
"""
import argparse
import glob
import json
import math
import os
import random
import re

# The centres of the distance features, in tiles. Each distance gives two
# neighbouring centres a share, so the model learns a curve in straight
# pieces.
DISTANCE_KNOTS = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10]
PILL_RANGE = 8.5


def distance_features(d):
    """Returns the shares of the knots of distance `d`."""
    f = [0.0] * len(DISTANCE_KNOTS)
    d = max(DISTANCE_KNOTS[0], min(DISTANCE_KNOTS[-1], d))
    for k in range(len(DISTANCE_KNOTS) - 1):
        a, b = DISTANCE_KNOTS[k], DISTANCE_KNOTS[k + 1]
        if a <= d <= b:
            t = (d - a) / (b - a)
            f[k] += 1 - t
            f[k + 1] += t
            break
    return f


def feature_names(live):
    names = [f"d{k}" for k in DISTANCE_KNOTS] + ["unseen", "logCost", "forest", "boatOnWater", "attacked"]
    if live:
        names += ["speed", "towards", "across"]
    return names


def pill_features(line, pill, live):
    """Returns the features of `pill` on the tick of `line`."""
    cost = line["cost"] if line["cost"] > 0 else 1.0
    f = distance_features(pill["d"])
    f += [0.0 if pill["see"] else 1.0, math.log(cost), 1.0 if line["forest"] and not line["deep"] else 0.0,
          1.0 if line["boat"] and line["water"] else 0.0, float(pill["att"])]
    if live:
        v = line["v"] / 3.125
        f += [v, v * math.cos(pill["b"]), v * abs(math.sin(pill["b"]))]
    return f


def seed_of(path):
    m = re.search(r"-(\d+)$", os.path.basename(os.path.dirname(path)))
    return int(m.group(1)) if m else 0


def load(paths, live, negative_rate, rng, attacks=True):
    """Returns the samples of the logs: (weight, hit, [(interval, distance,
    seen, features)]). A tick without a hit stays with the chance
    `negative_rate` and then weighs 1 / negative_rate. Only pillboxes
    within the range of a pillbox count. Without `attacks`, the ticks of an
    attack on a pillbox in range do not count: their hits come mostly from
    the attacked pillbox, and a path planner leaves its fire to the attack."""
    samples = []
    for path in paths:
        previous = None
        with open(path) as f:
            for text in f:
                try:
                    line = json.loads(text)
                except json.JSONDecodeError:
                    continue
                if line.get("death"):
                    # The shell that killed the tank landed on this tick, near
                    # the place of the tick before.
                    if previous is not None and line["t"] - previous["t"] <= 2:
                        pills = [p for p in previous["p"] if p["d"] <= PILL_RANGE + 0.5]
                        if pills:
                            samples.append((1.0, 1, [(p["i"], p["d"], p["see"], pill_features(previous, p, live))
                                                     for p in pills]))
                    previous = None
                    continue
                pills = [p for p in line["p"] if p["d"] <= PILL_RANGE + 0.5]
                previous = line
                if not pills or (not attacks and any(p["att"] for p in pills)):
                    previous = None if pills else line
                    continue
                hit = 1 if line["lost"] >= 5 else 0
                if not hit and rng.random() >= negative_rate:
                    continue
                weight = 1.0 if hit else 1.0 / negative_rate
                samples.append((weight, hit, [(p["i"], p["d"], p["see"], pill_features(line, p, live)) for p in pills]))
    return samples


def sigmoid(z):
    if z >= 0:
        return 1 / (1 + math.exp(-z))
    e = math.exp(z)
    return e / (1 + e)


def hand_chance(d):
    """WorldModel.hitChance(atDistance:)."""
    if d <= 2.5:
        return 0.6
    if d >= 5:
        return 0.1
    return 0.6 + (0.1 - 0.6) * (d - 2.5) / 2.5


def log_likelihood(samples, rates_of):
    """Returns the weighted log-likelihood per sample of `samples` for the
    rates that `rates_of(pills)` gives."""
    total, weights = 0.0, 0.0
    for weight, hit, pills in samples:
        lam = max(1e-9, sum(rates_of(pills)))
        p = 1 - math.exp(-lam)
        total += weight * (math.log(max(p, 1e-12)) if hit else -lam)
        weights += weight
    return total / weights


def fit(samples, n, epochs, rate, l2):
    w = [0.0] * n
    w[0:len(DISTANCE_KNOTS)] = [-1.0] * len(DISTANCE_KNOTS)
    m, v = [0.0] * n, [0.0] * n
    total_weight = sum(s[0] for s in samples)
    for epoch in range(1, epochs + 1):
        grad = [l2 * wi for wi in w]
        for weight, hit, pills in samples:
            zs = [sum(wi * fi for wi, fi in zip(w, p[3])) for p in pills]
            sig = [sigmoid(z) for z in zs]
            lam = max(1e-9, sum(s / p[0] for s, p in zip(sig, pills)))
            # The derivative of the log-likelihood by the total rate.
            if hit:
                e = math.exp(-lam)
                dl = e / max(1 - e, 1e-12)
            else:
                dl = -1.0
            scale = weight * dl / total_weight
            for s, p in zip(sig, pills):
                g = scale * s * (1 - s) / p[0]
                if g:
                    for k, fk in enumerate(p[3]):
                        if fk:
                            grad[k] -= g * fk
        for k in range(n):
            m[k] = 0.9 * m[k] + 0.1 * grad[k]
            v[k] = 0.999 * v[k] + 0.001 * grad[k] * grad[k]
            mh = m[k] / (1 - 0.9 ** epoch)
            vh = v[k] / (1 - 0.999 ** epoch)
            w[k] -= rate * mh / (math.sqrt(vh) + 1e-8)
    return w


def model_rates(w):
    def rates(pills):
        return [sigmoid(sum(wi * fi for wi, fi in zip(w, p[3]))) / p[0] for p in pills]
    return rates


def hand_rates(scale):
    def rates(pills):
        return [scale * hand_chance(p[1]) / p[0] if p[2] else 0.0 for p in pills]
    return rates


def calibration(samples, rates_of, label):
    """Prints the predicted and the observed hits by the distance of the
    nearest pillbox."""
    rows = {}
    for weight, hit, pills in samples:
        lam = sum(rates_of(pills))
        nearest = min(p[1] for p in pills)
        key = min(8, int(nearest))
        r = rows.setdefault(key, [0.0, 0.0, 0.0])
        r[0] += weight * (1 - math.exp(-lam))
        r[1] += weight * hit
        r[2] += weight
    print(f"{label}: hits by the distance of the nearest pillbox (predicted, observed, ticks)")
    for key in sorted(rows):
        p, o, t = rows[key]
        print(f"  {key}-{key + 1} tiles: {p:8.1f} {o:6.0f} {t:9.0f}")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("dirs", nargs="+")
    parser.add_argument("--holdout-from", type=int, default=61, help="the first seed of the held-out games")
    parser.add_argument("--live", action="store_true", help="add the speed and the direction of the tank")
    parser.add_argument("--negative-rate", type=float, default=0.1)
    parser.add_argument("--epochs", type=int, default=300)
    parser.add_argument("--rate", type=float, default=0.05)
    parser.add_argument("--l2", type=float, default=1e-4)
    parser.add_argument("--no-attacks", action="store_true", help="leave out the ticks of attacks on pillboxes")
    parser.add_argument("--out")
    args = parser.parse_args()
    rng = random.Random(1)
    paths = sorted(p for d in args.dirs for p in glob.glob(os.path.join(d, "*", "danger.jsonl")))
    train_paths = [p for p in paths if seed_of(p) < args.holdout_from]
    test_paths = [p for p in paths if seed_of(p) >= args.holdout_from]
    train = load(train_paths, args.live, args.negative_rate, rng, not args.no_attacks)
    test = load(test_paths, args.live, args.negative_rate, rng, not args.no_attacks)
    names = feature_names(args.live)
    print(f"{len(train_paths)} training games, {len(train)} samples, {sum(s[1] for s in train)} hits; "
          f"{len(test_paths)} held-out games, {len(test)} samples, {sum(s[1] for s in test)} hits")
    w = fit(train, len(names), args.epochs, args.rate, args.l2)
    # The hand-made curve with the best scale, so that it is not wrong only
    # in its level.
    best = max((log_likelihood(train, hand_rates(s)), s) for s in [0.25 * k for k in range(1, 13)])
    for label, rates in (("model", model_rates(w)), ("hand curve", hand_rates(1.0)),
                         (f"hand curve x{best[1]:.2f}", hand_rates(best[1]))):
        print(f"{label}: held-out log-likelihood per tick {log_likelihood(test, rates):.5f}")
    calibration(test, model_rates(w), "model")
    calibration(test, hand_rates(1.0), "hand curve")
    print("weights:")
    for name, value in zip(names, w):
        print(f"  {name:12s} {value:7.3f}")
    print("chance of a hit for each shot of a pillbox that sees the tank, on grass:")
    for d in [0.5, 1, 2, 3, 4, 5, 6, 7, 8]:
        f = distance_features(d) + [0.0, 0.0, 0.0, 0.0, 0.0] + ([1.0, 0.0, 1.0] if args.live else [])
        print(f"  {d:4.1f} tiles: model {sigmoid(sum(a * b for a, b in zip(w, f))):.3f}, hand {hand_chance(d):.3f}")
    if args.out:
        with open(args.out, "w") as f:
            json.dump({"features": names, "knots": DISTANCE_KNOTS, "weights": w}, f, indent=1)


if __name__ == "__main__":
    main()
