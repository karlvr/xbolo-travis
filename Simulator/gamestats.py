"""Reads what the players hold and lose over a simulated game.

The events of a game (events.jsonl) give each base and each pillbox from the
side of the first player: "friendly" (the first player's), "hostile" (another
player's) or "neutral". `holdings` reads them into the bases and pillboxes
that the first player holds over the game against the other players, the
bases and pillboxes that it loses and takes from them, and how much of the
time a live pillbox of the same side covers the bases of each side.

With more than one opponent, "hostile" joins all of them: a capture between
two opponents does not change it, and a pillbox of one opponent covers a base
of another.
"""
import json
import math
import os

# The range of a pillbox in tiles (WorldModel.pillRange).
PILL_RANGE = 8.5


def holdings(run_dir, ticks, opponents=1):
    """Returns a dict for the first player of a game against `opponents` other
    players, from the events in `run_dir`:

    - bases, pills: the mean over the game of its bases (pillboxes) minus the
      bases (pillboxes) of the others divided by `opponents`;
    - defended: the same for defended bases, the bases that a live pillbox of
      the same side covers. A base without a pillbox falls to any tank with
      some shells, so the defended bases count most;
    - baseLosses, pillLosses: its bases (pillboxes) that the others took;
    - baseTakes, pillTakes: the bases (pillboxes) of the others that it took;
    - cover, otherCover: the share of the time of its bases (and of the bases
      of the others) in which a live pillbox of the same side stands within
      PILL_RANGE tiles, or None without such bases;
    - reserve, otherReserve: the mean over the game of the shells in its
      defended bases (in the defended bases of the others). The stocks of a
      defended base are a reserve for when the tank needs them, so a player
      that refuels at open bases first keeps more;
    - shellsDrawn, otherShellsDrawn: the shells that its bases (the bases of
      the others) gave while they stayed on the same side. A tank takes
      shells only from a base of its own side, so this is the supply of
      shells of each side from bases.
    """
    bases = {}
    pills = {}
    last_tick = 0
    totals = {"bases": 0.0, "pills": 0.0, "defended": 0.0, "covered": 0.0, "baseTime": 0.0, "otherCovered": 0.0,
              "otherBaseTime": 0.0, "reserve": 0.0, "otherReserve": 0.0}
    counts = {"baseLosses": 0, "pillLosses": 0, "baseTakes": 0, "pillTakes": 0, "shellsDrawn": 0, "otherShellsDrawn": 0}
    base_shells = {}

    def covered(base, side):
        return any(owner == side and armour > 0 and math.hypot(x - base[1], y - base[2]) <= PILL_RANGE
                   for owner, x, y, armour in pills.values())

    def accumulate(dt):
        if dt <= 0:
            return
        friendly = [b for b in bases.values() if b[0] == "friendly"]
        hostile = [b for b in bases.values() if b[0] == "hostile"]
        totals["bases"] += (len(friendly) - len(hostile) / opponents) * dt
        totals["pills"] += (sum(p[0] == "friendly" for p in pills.values())
                            - sum(p[0] == "hostile" for p in pills.values()) / opponents) * dt
        own_covered = sum(covered(b, "friendly") for b in friendly)
        other_covered = sum(covered(b, "hostile") for b in hostile)
        totals["defended"] += (own_covered - other_covered / opponents) * dt
        totals["covered"] += own_covered * dt
        totals["baseTime"] += len(friendly) * dt
        totals["otherCovered"] += other_covered * dt
        totals["otherBaseTime"] += len(hostile) * dt
        totals["reserve"] += sum(base_shells.get(k, 0) for k, b in bases.items()
                                 if b[0] == "friendly" and covered(b, "friendly")) * dt
        totals["otherReserve"] += sum(base_shells.get(k, 0) for k, b in bases.items()
                                      if b[0] == "hostile" and covered(b, "hostile")) * dt

    with open(os.path.join(run_dir, "events.jsonl")) as f:
        for line in f:
            event = json.loads(line)
            kind = event["event"]
            if kind not in ("base", "pill"):
                continue
            accumulate(event["tick"] - last_tick)
            last_tick = max(last_tick, event["tick"])
            table, losses, takes = (bases, "baseLosses", "baseTakes") if kind == "base" else (pills, "pillLosses", "pillTakes")
            key = event[kind]
            before = table.get(key, (None,))[0]
            owner = event["owner"]
            if before == "friendly" and owner == "hostile":
                counts[losses] += 1
            elif before == "hostile" and owner == "friendly":
                counts[takes] += 1
            if kind == "base":
                last = base_shells.get(key)
                if before == owner and before in ("friendly", "hostile") and last is not None and event["shells"] < last:
                    counts["shellsDrawn" if owner == "friendly" else "otherShellsDrawn"] += last - event["shells"]
                base_shells[key] = event["shells"]
                bases[key] = (owner, event["x"] + 0.5, event["y"] + 0.5)
            else:
                pills[key] = (owner, event["x"] + 0.5, event["y"] + 0.5, event["armour"])
    accumulate(ticks - last_tick)
    result = dict(counts)
    result["bases"] = totals["bases"] / ticks if ticks else 0.0
    result["pills"] = totals["pills"] / ticks if ticks else 0.0
    result["defended"] = totals["defended"] / ticks if ticks else 0.0
    result["reserve"] = totals["reserve"] / ticks if ticks else 0.0
    result["otherReserve"] = totals["otherReserve"] / ticks if ticks else 0.0
    result["cover"] = totals["covered"] / totals["baseTime"] if totals["baseTime"] else None
    result["otherCover"] = totals["otherCovered"] / totals["otherBaseTime"] if totals["otherBaseTime"] else None
    return result


def mean_and_error(values):
    """Returns the mean of `values` and the standard error of the mean."""
    n = len(values)
    mean = sum(values) / n
    if n < 2:
        return mean, 0.0
    variance = sum((v - mean) ** 2 for v in values) / (n - 1)
    return mean, math.sqrt(variance / n)


def share(values):
    """Returns the mean of the values that are not None, as a percentage, or
    None when all are None."""
    known = [v for v in values if v is not None]
    return 100 * sum(known) / len(known) if known else None
