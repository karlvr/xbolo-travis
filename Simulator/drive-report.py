#!/usr/bin/env python3
"""Reports how well a robot drives, from the traces and events of simulator runs.

For each run, and over all runs, the tool prints:

- tiles: the distance that the tank drove;
- speed: on straight runs (no turn key, turn rate below 0.1 radians a
  second, more than 4 tiles from the goal tile), the mean speed of the tank
  as a share of its top speed on the terrain under it (the trace field `tc`);
- brake: the share of the straight-run ticks with the brake key;
- headings: the changes of the heading (one of 16) per 10 tiles driven on
  land. A tank moves only along its heading, so each change is a kink in its
  track;
- turn: the share of the moving ticks with a turn key;
- wobble: the changes from a left turn to a right turn, or back, within half
  a second, per 10 tiles driven;
- line: the mean distance in tiles between the tank and the path that it
  planned last (the `path` events), while it drives in a state that follows a
  path;
- ticks/tile: the ticks that the tank needs for each tile.

The runs need a trace with the field `tc`, which simulators from 2026-12-19
write.

Usage:
  Simulator/drive-report.py RUN_DIR...
"""
import json
import math
import os
import sys

# The top speed in tiles per second on each class of terrain: fast, grass,
# forest, slow (SimSpeedClass in main.m).
TOP_SPEED = [3.125, 2.34375, 1.171875, 0.5859375]
# The states in which the tank follows a planned path.
PATH_STATES = {"navigatingToBase", "exploring", "retreatingToRefuel", "escaping", "fetchingBuilder",
               "gettingTrees", "defending"}
# A turn the other way within this many ticks counts as a wobble.
WOBBLE_TICKS = 25
# The least speed in tiles per second at which a tick counts as moving.
MOVING_SPEED = 0.3
# Within this distance in tiles of the goal tile, braking is part of the arrival.
ARRIVAL_DISTANCE = 4.0


def segment_distance(p, a, b):
    """Returns the distance from point p to the segment from a to b."""
    ax, ay = a
    bx, by = b
    dx, dy = bx - ax, by - ay
    length = dx * dx + dy * dy
    t = 0.0 if length == 0 else max(0.0, min(1.0, ((p[0] - ax) * dx + (p[1] - ay) * dy) / length))
    return math.hypot(p[0] - ax - t * dx, p[1] - ay - t * dy)


def report(run):
    """Returns the sums of one run."""
    paths = []
    with open(os.path.join(run, "events.jsonl")) as f:
        for line in f:
            event = json.loads(line)
            if event.get("event") == "path" and event.get("path"):
                paths.append((event["tick"], [(x + 0.5, y + 0.5) for x, y in event["path"]]))
    sums = dict(tiles=0.0, ticks=0, straight=0, speedShare=0.0, braking=0, moving=0, turning=0, wobbles=0,
                lineTicks=0, lineError=0.0, headingChanges=0, landTiles=0.0)
    path_index = -1
    segment = 0
    last = None
    last_turn = None
    with open(os.path.join(run, "trace.jsonl")) as f:
        for line in f:
            row = json.loads(line)
            if "tc" not in row:
                raise SystemExit(f"{run}: the trace has no field tc; run it with a newer simulator")
            t = row["t"]
            alive = row["alive"]
            if last is not None and alive and last["alive"]:
                step = math.hypot(row["x"] - last["x"], row["y"] - last["y"])
                if step < 1:
                    sums["tiles"] += step
                    sums["ticks"] += 1
                    if not row["boat"]:
                        sums["landTiles"] += step
                        if row["h"] != last["h"] and row["v"] >= MOVING_SPEED:
                            sums["headingChanges"] += 1
            last = row
            if not alive:
                continue
            keys = row["keys"]
            turn = "L" if "L" in keys else ("R" if "R" in keys else None)
            if turn:
                if last_turn and last_turn[0] != turn and t - last_turn[1] <= WOBBLE_TICKS:
                    sums["wobbles"] += 1
                last_turn = (turn, t)
            speed = row["v"]
            if speed < MOVING_SPEED or row["boat"]:
                continue
            sums["moving"] += 1
            if turn:
                sums["turning"] += 1
            elif abs(row["w"]) < 0.1 and math.hypot(row["x"] - row["tx"] - 0.5, row["y"] - row["ty"] - 0.5) > ARRIVAL_DISTANCE:
                sums["straight"] += 1
                sums["speedShare"] += min(1.0, speed / TOP_SPEED[row["tc"]])
                if "B" in keys:
                    sums["braking"] += 1
            # The path that the tank follows on this tick.
            while path_index + 1 < len(paths) and paths[path_index + 1][0] <= t:
                path_index += 1
                segment = 0
            if row["s"] in PATH_STATES and path_index >= 0:
                points = paths[path_index][1]
                if len(points) >= 2:
                    p = (row["x"], row["y"])
                    window = range(max(0, segment - 2), min(len(points) - 1, segment + 8))
                    best = min(window, key=lambda i: segment_distance(p, points[i], points[i + 1]))
                    segment = best
                    sums["lineError"] += segment_distance(p, points[best], points[best + 1])
                    sums["lineTicks"] += 1
    return sums


def row_text(name, s):
    def ratio(a, b, scale=1.0, digits=2):
        return f"{scale * a / b:.{digits}f}" if b else "-"
    return (f"{name[:28]:28s} {s['tiles']:7.0f} {ratio(s['speedShare'], s['straight'], 100, 0):>6s}% "
            f"{ratio(s['braking'], s['straight'], 100, 0):>5s}% {ratio(s['turning'], s['moving'], 100, 0):>5s}% "
            f"{ratio(s['wobbles'], s['tiles'], 10):>6s} {ratio(s['headingChanges'], s['landTiles'], 10):>8s} "
            f"{ratio(s['lineError'], s['lineTicks']):>5s} {ratio(s['ticks'], s['tiles'], 1, 1):>10s}")


def main():
    runs = [r for r in sys.argv[1:] if os.path.exists(os.path.join(r, "trace.jsonl"))]
    if not runs:
        raise SystemExit(__doc__)
    print(f"{'run':28s} {'tiles':>7s} {'speed':>7s} {'brake':>6s} {'turn':>6s} {'wobble':>6s} {'headings':>8s} "
          f"{'line':>5s} {'ticks/tile':>10s}")
    total = None
    for run in runs:
        s = report(run)
        print(row_text(os.path.basename(os.path.normpath(run)), s))
        total = s if total is None else {k: total[k] + s[k] for k in total}
    print(row_text("all", total))


if __name__ == "__main__":
    main()
