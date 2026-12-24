#!/usr/bin/env python3
"""Fits a model of where an enemy tank goes, from motion logs.

A robot built with the compilation condition FIGHT_TUNING writes a motion
log when the environment variable XBMOTIONLOG names a file (see
MotionLog.swift): on each tick, the position, the measured velocity and turn
rate of each enemy tank in sight, the speed of the terrain under it and ahead
of it, and the own tank.

The aim of the robot leads a tank on an arc: the tank keeps its speed and
its turn rate. The model learns the error of that arc. For each horizon of
HORIZONS ticks, it gives the offset of the true position from the arc, along
the heading of the tank and to its left. Each offset is a linear function of
the features of the tank (FEATURES), fitted by ridge regression on all games
but the held-out ones.

The tool prints, for each horizon, the root-mean-square error of the
position on held-out games for a tank that stands still, for a straight line,
for the arc and for the arc with the learned offsets, and the share of the
predictions within 0.375 tiles (the radius of a tank) of the true position.
With --out it writes the weights as JSON.

Usage:
  Simulator/train-motion.py LOGFILE_OR_DIR [...] [--holdout-share 0.2] [--history] [--out FILE]
"""
import argparse
import glob
import json
import math
import os
import random

HORIZONS = [10, 20, 30, 40, 50, 60]
TICKS_PER_SECOND = 50.0
ROAD_SPEED = 3.125
HIT_RADIUS = 0.375


BASE = "arc"


def arc_offset(vx, vy, w, seconds):
    """Returns the motion (dx, dy) in `seconds` of a tank with the velocity
    (vx, vy) in tiles per second that turns at `w` radians per second, as
    Aiming.lead(from:target:velocity:turnRate:) predicts it. The y axis points
    down, so the heading angle is atan2(-vy, vx)."""
    speed = math.hypot(vx, vy)
    if BASE == "line" or abs(w) <= 0.05 or speed <= 0.05:
        return vx * seconds, vy * seconds
    heading = math.atan2(-vy, vx)
    radius = speed / w
    return (radius * (math.sin(heading + w * seconds) - math.sin(heading)),
            radius * (math.cos(heading + w * seconds) - math.cos(heading)))


def arc_true(vx, vy, w, seconds):
    """Returns the arc of the aim, whatever the base of the model."""
    global BASE
    base, BASE = BASE, "arc"
    try:
        return arc_offset(vx, vy, w, seconds)
    finally:
        BASE = base


def frame(vx, vy, ax, ay):
    """Returns the unit vectors forward and left of a tank that moves with
    the velocity (vx, vy), or of the direction (ax, ay) when it stands."""
    speed = math.hypot(vx, vy)
    if speed > 0.05:
        fx, fy = vx / speed, vy / speed
    else:
        n = math.hypot(ax, ay) or 1.0
        fx, fy = ax / n, ay / n
    # Left of a heading in a frame whose y axis points down.
    return (fx, fy), (fy, -fx)


def feature_names(history):
    names = ["one", "speed", "turn", "turnSpeed", "s0", "s1", "s2", "slowAhead", "towardsMe", "acrossMe",
             "nearMe", "fight", "stop1", "stop2", "speedStop1", "speedStop2", "turnSpeed2"]
    if history:
        names += ["accel", "turnChange", "speedTurn2"]
    return names


def features(e, me, previous, history):
    """Returns the features of the enemy entry `e`, with `me` the line of the
    tick and `previous` the entry of the same tank 8 ticks earlier or None."""
    speed = math.hypot(e["vx"], e["vy"]) / ROAD_SPEED
    (fx, fy), (lx, ly) = frame(e["vx"], e["vy"], me["x"] - e["x"], me["y"] - e["y"])
    dx, dy = me["x"] - e["x"], me["y"] - e["y"]
    dist = math.hypot(dx, dy) or 1.0
    towards = (dx * fx + dy * fy) / dist
    across = (dx * lx + dy * ly) / dist
    s0, s1, s2 = (e["s0"] / ROAD_SPEED, e["s1"] / ROAD_SPEED, e["s2"] / ROAD_SPEED)
    w = e["w"] / 4.0
    stop1, stop2 = (1.0 if s1 <= 0 else 0.0), (1.0 if s2 <= 0 else 0.0)
    f = [1.0, speed, w, w * speed, s0, s1, s2, max(0.0, s0 - min(s1, s2)), towards, across,
         max(0.0, 1 - dist / 10), float(e["f"]), stop1, stop2, speed * stop1, speed * stop2, w * speed * speed]
    if history:
        if previous is None:
            f += [0.0, 0.0, 0.0]
        else:
            pspeed = math.hypot(previous["vx"], previous["vy"]) / ROAD_SPEED
            f += [speed - pspeed, (e["w"] - previous["w"]) / 4.0, speed * speed * w]
    return f


def load_file(path, history):
    """Returns the samples of one log: (features, the arc offsets, the true
    offsets, the forward and left vectors) for each enemy entry with a true
    position at every horizon."""
    lines = []
    with open(path) as f:
        for text in f:
            try:
                lines.append(json.loads(text))
            except json.JSONDecodeError:
                pass
    by_tick = {line["t"]: line for line in lines}
    samples = []
    for line in lines:
        for e in line["e"]:
            futures = []
            for h in HORIZONS:
                later = by_tick.get(line["t"] + h)
                entry = next((x for x in later["e"] if x["n"] == e["n"]), None) if later else None
                if entry is None:
                    break
                futures.append((entry["x"] - e["x"], entry["y"] - e["y"]))
            if len(futures) < len(HORIZONS):
                continue
            # A jump of more than 4 tiles a second is a death and a respawn.
            if any(math.hypot(*fut) > 4.0 * h / TICKS_PER_SECOND + 0.5 for fut, h in zip(futures, HORIZONS)):
                continue
            earlier = by_tick.get(line["t"] - 8)
            previous = next((x for x in earlier["e"] if x["n"] == e["n"]), None) if earlier else None
            axes = frame(e["vx"], e["vy"], line["x"] - e["x"], line["y"] - e["y"])
            arcs = [arc_offset(e["vx"], e["vy"], e["w"], h / TICKS_PER_SECOND) for h in HORIZONS]
            samples.append((features(e, line, previous, history), arcs, futures, axes,
                            (e["vx"], e["vy"]), e["w"]))
    return samples


def solve(a, b):
    """Solves a x = b for a small square matrix by Gaussian elimination."""
    n = len(a)
    m = [row[:] + [b[i]] for i, row in enumerate(a)]
    for c in range(n):
        p = max(range(c, n), key=lambda r: abs(m[r][c]))
        m[c], m[p] = m[p], m[c]
        if abs(m[c][c]) < 1e-12:
            continue
        for r in range(n):
            if r != c:
                k = m[r][c] / m[c][c]
                for j in range(c, n + 1):
                    m[r][j] -= k * m[c][j]
    return [m[i][n] / m[i][i] if abs(m[i][i]) > 1e-12 else 0.0 for i in range(n)]


def residuals(sample, k):
    """Returns the error of the arc at horizon `k` along the heading and to
    the left."""
    _, arcs, futures, ((fx, fy), (lx, ly)), _, _ = sample
    ex, ey = futures[k][0] - arcs[k][0], futures[k][1] - arcs[k][1]
    return ex * fx + ey * fy, ex * lx + ey * ly


def fit(samples, n, ridge):
    """Returns the weights [horizon][axis][feature]."""
    weights = []
    for k in range(len(HORIZONS)):
        xtx = [[0.0] * n for _ in range(n)]
        xty = [[0.0] * n, [0.0] * n]
        for s in samples:
            f = s[0]
            r = residuals(s, k)
            for i in range(n):
                fi = f[i]
                if fi == 0.0:
                    continue
                row = xtx[i]
                for j in range(n):
                    row[j] += fi * f[j]
                xty[0][i] += fi * r[0]
                xty[1][i] += fi * r[1]
        for i in range(n):
            xtx[i][i] += ridge * len(samples)
        weights.append([solve(xtx, xty[0]), solve(xtx, xty[1])])
    return weights


def evaluate(samples, weights):
    print(f"horizon  still        line         arc          learned on {BASE}      (rms tiles, share within 0.375)")
    for k, h in enumerate(HORIZONS):
        errors = {"still": [], "line": [], "arc": [], "learned": []}
        for s in samples:
            f, arcs, futures, ((fx, fy), (lx, ly)), (vx, vy), _ = s
            tx, ty = futures[k]
            t = h / TICKS_PER_SECOND
            along = sum(w * x for w, x in zip(weights[k][0], f))
            left = sum(w * x for w, x in zip(weights[k][1], f))
            px = arcs[k][0] + along * fx + left * lx
            py = arcs[k][1] + along * fy + left * ly
            arc = arc_true(vx, vy, s[5], t)
            for name, (x, y) in (("still", (0.0, 0.0)), ("line", (vx * t, vy * t)), ("arc", arc),
                                 ("learned", (px, py))):
                errors[name].append(math.hypot(tx - x, ty - y))
        cells = []
        for name in ("still", "line", "arc", "learned"):
            e = errors[name]
            rms = math.sqrt(sum(x * x for x in e) / len(e))
            share = sum(1 for x in e if x <= HIT_RADIUS) / len(e)
            cells.append(f"{rms:5.3f} {share:5.1%}")
        print(f"{h:4d} t   " + "  ".join(cells))


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("paths", nargs="+")
    parser.add_argument("--holdout-share", type=float, default=0.2)
    parser.add_argument("--history", action="store_true", help="add the change of speed and turn over 8 ticks")
    parser.add_argument("--ridge", type=float, default=1e-3)
    parser.add_argument("--fight-only", action="store_true", help="only the tanks that the robot fights")
    parser.add_argument("--max-files", type=int, default=0)
    parser.add_argument("--base", choices=["arc", "line"], default="arc", help="the prediction that the model corrects")
    parser.add_argument("--out")
    args = parser.parse_args()
    global BASE
    BASE = args.base
    files = []
    for p in args.paths:
        files += sorted(glob.glob(os.path.join(p, "**", "motion*.jsonl"), recursive=True)) if os.path.isdir(p) else [p]
    random.Random(1).shuffle(files)
    if args.max_files:
        files = files[:args.max_files]
    cut = max(1, int(len(files) * args.holdout_share))
    test_files, train_files = files[:cut], files[cut:]
    names = feature_names(args.history)
    fight = names.index("fight")
    def keep(samples):
        return [s for s in samples if s[0][fight] > 0] if args.fight_only else samples
    train = keep([s for p in train_files for s in load_file(p, args.history)])
    test = keep([s for p in test_files for s in load_file(p, args.history)])
    print(f"{len(train_files)} training logs, {len(train)} samples; {len(test_files)} held-out logs, {len(test)} samples")
    weights = fit(train, len(names), args.ridge)
    evaluate(test, weights)
    if args.out:
        with open(args.out, "w") as f:
            json.dump({"horizons": HORIZONS, "features": names, "weights": weights}, f, indent=1)


if __name__ == "__main__":
    main()
