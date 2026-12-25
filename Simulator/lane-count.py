#!/usr/bin/env python3
"""Counts the attack lanes of each pillbox of a .bmap map.

An attack lane is the ground that a tank uses for one pass at a pillbox: a
straight strip 3 tiles wide on one bearing from the pillbox, from a waiting
point 9.5 tiles out to 5 tiles out, and a disc beside the inner end of the
strip where the tank turns away at full speed. A lane is open when every
tile under it is grass, road or a base, so that the tank drives at full
speed and does not stop.

For each pillbox the tool tries bearings in steps of 5 degrees and both
sides for the turn. It reports the number of open bearings, and for the
cheapest bearing the work that opens it:

  road    road on swamp, crater or rubble, or a bridge on river
  trees   forest to cut
  walls   walls to shoot down and then cover with road
  mined   mined tiles in the lane (the map shows them; a game does not)
  sea     sea tiles in the lane (no build opens these)

It also reports the other pillboxes that are within 8.5 tiles of the
waiting point of the cheapest lane, because they fire at a tank there.

Usage:
  Simulator/lane-count.py [--map FILE] [--show N]

With --show N, the tool prints the map around pillbox N with its cheapest
lane marked.
"""
import argparse
import math
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
EVERARD = os.path.join(ROOT, "Shared", "Resources", "Everard Island.bmap")

# Tile codes of the .bmap file.
WALL, RIVER, SWAMP, CRATER, ROAD, FOREST, RUBBLE, GRASS, DAMAGED, BOAT = range(10)
MINED = {10: SWAMP, 11: CRATER, 12: ROAD, 13: FOREST, 14: RUBBLE, 15: GRASS}
SEA = -1
BASE = -2
CHARS = {WALL: "#", RIVER: "~", SWAMP: "%", CRATER: "o", ROAD: "=", FOREST: "T", RUBBLE: ":",
         GRASS: ".", DAMAGED: "#", BOAT: "b", SEA: " ", BASE: "B"}

OUTER = 9.5       # the waiting point, in tiles from the pillbox centre
INNER = 5.0       # the inner end of the strip
HALF_WIDTH = 1.5  # half the width of the strip
TURN_RADIUS = 1.25  # a full-speed turn on road: 3.125 tiles/s at 2.5 rad/s
TANK_RADIUS = 0.375
PILL_RANGE = 8.5


def read_map(path):
    """Returns the terrain as a 256 x 256 grid of tile codes, and the pillboxes and bases."""
    data = open(path, "rb").read()
    assert data[:8] == b"BMAPBOLO", "not a Bolo map"
    npills, nbases, nstarts = data[9], data[10], data[11]
    offset = 12
    pills = [tuple(data[offset + 5 * i: offset + 5 * i + 5]) for i in range(npills)]
    offset += 5 * npills
    bases = [tuple(data[offset + 6 * i: offset + 6 * i + 6]) for i in range(nbases)]
    offset += 6 * nbases + 3 * nstarts
    grid = [[SEA] * 256 for _ in range(256)]
    mined = set()
    while offset + 4 <= len(data):
        datalen, y, startx, endx = data[offset: offset + 4]
        if datalen == 4 and y == 0xFF:
            break
        body = data[offset + 4: offset + datalen]
        nibbles = [n for b in body for n in (b >> 4, b & 0x0F)]
        i, x = 0, startx
        while x < endx:
            n = nibbles[i]
            i += 1
            if n <= 7:
                for _ in range(n + 1):
                    x = put(grid, mined, x, y, nibbles[i])
                    i += 1
            else:
                for _ in range(n - 6):
                    x = put(grid, mined, x, y, nibbles[i])
                i += 1
        offset += datalen
    for b in bases:
        grid[b[1]][b[0]] = BASE
    return grid, mined, pills, bases


def put(grid, mined, x, y, code):
    if code in MINED:
        mined.add((x, y))
        code = MINED[code]
    grid[y][x] = code
    return x + 1


def lane_tiles(px, py, bearing, side):
    """Returns the tiles under the lane of the pillbox at tile (px, py) on
    `bearing` (radians) with the turn on `side` (+1 or -1)."""
    cx, cy = px + 0.5, py + 0.5
    ux, uy = math.cos(bearing), math.sin(bearing)
    vx, vy = -uy * side, ux * side
    tiles = set()
    step = 0.1
    # The strip, widened by nothing: the half width already holds the tank.
    r = INNER
    while r <= OUTER:
        w = -HALF_WIDTH
        while w <= HALF_WIDTH:
            tiles.add((math.floor(cx + ux * r + vx * w), math.floor(cy + uy * r + vy * w)))
            w += step
        r += step
    # The turn: the tank starts it at INNER + TURN_RADIUS and comes about on a
    # circle of TURN_RADIUS beside the strip. The swept disc holds the tank.
    tx = cx + ux * (INNER + TURN_RADIUS) + vx * TURN_RADIUS
    ty = cy + uy * (INNER + TURN_RADIUS) + vy * TURN_RADIUS
    reach = TURN_RADIUS + TANK_RADIUS
    a = -reach
    while a <= reach:
        b = -reach
        while b <= reach:
            if a * a + b * b <= reach * reach:
                tiles.add((math.floor(tx + a), math.floor(ty + b)))
            b += step
        a += step
    tiles.discard((px, py))
    return tiles


def cost(grid, mined, tiles):
    """Returns the work that opens the lane over `tiles`."""
    c = {"road": 0, "trees": 0, "walls": 0, "mined": 0, "sea": 0}
    for x, y in tiles:
        if not (0 <= x < 256 and 0 <= y < 256):
            c["sea"] += 1
            continue
        t = grid[y][x]
        if (x, y) in mined:
            c["mined"] += 1
        if t in (SWAMP, CRATER, RUBBLE, RIVER, BOAT):
            c["road"] += 1
        elif t == FOREST:
            c["trees"] += 1
        elif t in (WALL, DAMAGED):
            c["walls"] += 1
        elif t == SEA:
            c["sea"] += 1
    return c


def weight(c):
    """Returns a sort key for a cost: sea first, then walls, then all builds."""
    return (c["sea"], c["walls"], c["road"] + c["trees"] + c["walls"], c["mined"])


def survey(grid, mined, pills, index):
    px, py = pills[index][:2]
    options = []
    for degrees in range(0, 360, 5):
        bearing = math.radians(degrees)
        for side in (1, -1):
            tiles = lane_tiles(px, py, bearing, side)
            options.append((weight(cost(grid, mined, tiles)), degrees, side, tiles))
    open_bearings = sorted({d for w, d, s, t in options if w == (0, 0, 0, 0)})
    open_unmined = sorted({d for w, d, s, t in options if w[:3] == (0, 0, 0)})
    best = min(options, key=lambda o: o[0])
    _, degrees, side, tiles = best
    c = cost(grid, mined, tiles)
    wx = px + 0.5 + math.cos(math.radians(degrees)) * OUTER
    wy = py + 0.5 + math.sin(math.radians(degrees)) * OUTER
    covers = [j for j, q in enumerate(pills) if j != index and math.dist((q[0] + 0.5, q[1] + 0.5), (wx, wy)) <= PILL_RANGE]
    return {"open": open_bearings, "openIgnoringMines": open_unmined, "best": degrees, "side": side,
            "cost": c, "tiles": tiles, "covers": covers}


def show(grid, mined, pills, index, tiles):
    px, py = pills[index][:2]
    for y in range(py - 13, py + 14):
        row = ""
        for x in range(px - 13, px + 14):
            if (x, y) == (px, py):
                row += "P"
            elif any((q[0], q[1]) == (x, y) for q in pills):
                row += "p"
            else:
                ch = CHARS.get(grid[y][x], "?") if 0 <= x < 256 and 0 <= y < 256 else " "
                if (x, y) in tiles:
                    ch = ch.upper() if ch.isalpha() else {".": ",", "=": "+", " ": "!"}.get(ch, ch)
                    if grid[y][x] in (GRASS, ROAD, BASE):
                        ch = "*"
                row += ch
        print(row)


def spans(degrees):
    """Returns the open bearings as compact ranges of degrees."""
    if not degrees:
        return "-"
    groups, start, last = [], degrees[0], degrees[0]
    for d in degrees[1:]:
        if d != last + 5:
            groups.append((start, last))
            start = d
        last = d
    groups.append((start, last))
    if len(groups) > 1 and groups[0][0] == 0 and groups[-1][1] == 355:
        groups = [(groups[-1][0], groups[0][1] + 360)] + groups[1:-1]
    return ",".join(f"{a}" if a == b else f"{a}-{b}" for a, b in groups)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--map", default=EVERARD)
    p.add_argument("--show", type=int)
    args = p.parse_args()
    grid, mined, pills, _ = read_map(args.map)
    if args.show is not None:
        s = survey(grid, mined, pills, args.show)
        show(grid, mined, pills, args.show, s["tiles"])
        print(s["best"], s["side"], s["cost"])
        return
    print(f"{'pill':>4s} {'at':>10s} {'open bearings (deg)':>22s} {'best':>4s} {'road':>4s} {'trees':>5s} "
          f"{'walls':>5s} {'mined':>5s} {'sea':>3s}  covered by")
    for i in range(len(pills)):
        s = survey(grid, mined, pills, i)
        c = s["cost"]
        at = f"({pills[i][0]}, {pills[i][1]})"
        print(f"{i:4d} {at:>10s} {spans(s['open']):>22s} {s['best']:4d} {c['road']:4d} {c['trees']:5d} "
              f"{c['walls']:5d} {c['mined']:5d} {c['sea']:3d}  {','.join(map(str, s['covers'])) or '-'}")


if __name__ == "__main__":
    main()
