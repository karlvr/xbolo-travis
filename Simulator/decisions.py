#!/usr/bin/env python3
"""Reads the goal choices of the first robot of a set of games.

A robot that runs with the environment variable XBDECISIONS=1 records each
goal that it chooses as a "decision" event in events.jsonl: the goal, the
rule that chose it, the other goals with their costs, and the situation (see
BaseCollectorBrain+Decisions.swift). This tool reads those events from the
run folders of games, such as the output folder of duel.py, and writes:

- with --table FILE, one row per decision as tab-separated values, for other
  tools;
- a short report: how often the robot chooses each kind of goal, by minute
  of the game and by situation, and which rules choose them.

Usage:
  Simulator/decisions.py DIR [DIR ...] [--table FILE] [--from-minute M] [--to-minute M]

Each DIR is a run folder with an events.jsonl, or a folder of run folders.
"""
import argparse
import collections
import csv
import json
import os
import sys

# The kinds of goal that the report shows in their own column, in order.
# The other kinds go into "other".
MAIN_KINDS = ["neutralBase", "enemyBase", "pill", "refuel", "fight", "trees", "explore"]

# The columns of the table.
COLUMNS = ["run", "tick", "minute", "kind", "target", "rule", "from", "state", "shells", "armour", "trees", "mines",
           "carriedPills", "x", "y", "builder", "ownBases", "enemyBases", "neutralBases", "ownPills", "enemyPills",
           "neutralPills", "enemyDistance", "hunted", "readyForPills", "fightAdvice", "openEnemyBases",
           "bestEnemyBaseCost", "livePills", "bestPillCost", "bestRefuelCost", "chosenCost"]


def run_folders(paths):
    """Yields each run folder with an events.jsonl under `paths`."""
    for path in paths:
        if os.path.exists(os.path.join(path, "events.jsonl")):
            yield path
            continue
        for name in sorted(os.listdir(path)):
            sub = os.path.join(path, name)
            if os.path.exists(os.path.join(sub, "events.jsonl")):
                yield sub


def read_decisions(run_dir):
    """Returns the decision events of the run in `run_dir`, in order."""
    out = []
    with open(os.path.join(run_dir, "events.jsonl")) as f:
        for line in f:
            if '"event":"decision"' not in line:
                continue
            out.append(json.loads(line))
    return out


def best(entries, where=lambda e: True):
    """Returns the lowest cost of `entries` that pass `where`, or None."""
    costs = [e["cost"] for e in entries if where(e) and "cost" in e]
    return min(costs) if costs else None


def row(run, record):
    """Returns the table row of one decision record."""
    s = record["situation"]
    o = record["options"]
    goal = record["goal"]
    open_enemy = [b for b in o.get("enemyBases", []) if not b.get("covered") and not b.get("blocked")]
    live_pills = [p for p in o.get("pills", []) if p.get("armour", 0) > 0 and not p.get("blocked")]
    chosen = None
    group = {"enemyBase": "enemyBases", "neutralBase": "neutralBases", "pill": "pills", "refuel": "refuel"}.get(goal["kind"])
    if group:
        chosen = next((e.get("cost") for e in o.get(group, []) if e.get("id") == goal.get("target")), None)
    return {
        "run": run, "tick": record["tick"], "minute": s["minute"], "kind": goal["kind"], "target": goal.get("target", ""),
        "rule": record.get("rule", ""), "from": record["from"], "state": record["state"],
        "shells": s["shells"], "armour": s["armour"], "trees": s["trees"], "mines": s["mines"],
        "carriedPills": s["carriedPills"], "x": s["tile"][0], "y": s["tile"][1], "builder": s["builder"],
        "ownBases": s["ownBases"], "enemyBases": s["enemyBases"], "neutralBases": s["neutralBases"],
        "ownPills": s["ownPills"], "enemyPills": s["enemyPills"], "neutralPills": s["neutralPills"],
        "enemyDistance": s.get("enemyDistance", ""), "hunted": int(s["hunted"]), "readyForPills": int(s["readyForPills"]),
        "fightAdvice": o.get("fightAdvice", ""), "openEnemyBases": len(open_enemy),
        "bestEnemyBaseCost": best(open_enemy), "livePills": len(live_pills), "bestPillCost": best(live_pills),
        "bestRefuelCost": best(o.get("refuel", [])), "chosenCost": chosen,
    }


def kind_column(kind):
    return kind if kind in MAIN_KINDS else "other"


def print_shares(title, groups):
    """Prints a table of the share of each kind of goal in each group.
    `groups` maps a group label to a Counter of kinds."""
    kinds = MAIN_KINDS + ["other"]
    print(f"\n{title}")
    print(f"{'':>22} {'n':>5} " + " ".join(f"{k[:11]:>11}" for k in kinds))
    for label, counts in groups.items():
        total = sum(counts.values())
        if not total:
            continue
        cells = " ".join(f"{100 * counts[k] / total:10.0f}%" for k in kinds)
        print(f"{label:>22} {total:5d} {cells}")


def report(rows):
    """Prints how often the robot chooses each kind of goal."""
    kinds = collections.Counter(r["kind"] for r in rows)
    runs = len({r["run"] for r in rows})
    print(f"{len(rows)} decisions in {runs} games, {len(rows) / max(1, runs):.0f} per game")
    print("Goals: " + ", ".join(f"{k} {n} ({100 * n / len(rows):.0f}%)" for k, n in kinds.most_common()))

    by_minute = collections.OrderedDict()
    for low, high in [(0, 3), (3, 6), (6, 10), (10, 15), (15, 20), (20, 30)]:
        by_minute[f"minute {low}-{high}"] = collections.Counter(
            kind_column(r["kind"]) for r in rows if low <= r["minute"] < high)
    print_shares("By minute of the game (share of the decisions):", by_minute)

    def split(label, test):
        yes = collections.Counter(kind_column(r["kind"]) for r in rows if test(r))
        no = collections.Counter(kind_column(r["kind"]) for r in rows if not test(r))
        return [(f"{label}", yes), (f"not {label}", no)]

    situations = collections.OrderedDict()
    for label, test in [
        ("ready for pills", lambda r: r["readyForPills"]),
        ("hunted", lambda r: r["hunted"]),
        ("enemy within 15", lambda r: r["enemyDistance"] != "" and r["enemyDistance"] <= 15),
        ("armour >= 30", lambda r: r["armour"] >= 30),
        ("shells >= 20", lambda r: r["shells"] >= 20),
        ("carries pills", lambda r: r["carriedPills"] > 0),
        ("leads in bases", lambda r: r["ownBases"] > r["enemyBases"]),
        ("leads in pills", lambda r: r["ownPills"] + r["carriedPills"] > r["enemyPills"]),
    ]:
        for name, counts in split(label, test):
            situations[name] = counts
    print_shares("By situation (share of the decisions):", situations)

    both = [r for r in rows if r["readyForPills"] and r["openEnemyBases"] > 0 and r["livePills"] > 0]
    if both:
        chosen = collections.Counter(kind_column(r["kind"]) for r in both)
        print(f"\nReady for pills, with an open enemy base and a live pillbox to choose from: {len(both)} decisions")
        print("  " + ", ".join(f"{k} {n} ({100 * n / len(both):.0f}%)" for k, n in chosen.most_common()))
        cheaper = [r for r in both if r["bestPillCost"] is not None and r["bestEnemyBaseCost"] is not None
                   and r["bestPillCost"] < r["bestEnemyBaseCost"]]
        print(f"  In {len(cheaper)} of them the best pillbox costs less than the best enemy base; the robot chose "
              + ", ".join(f"{k} {n}" for k, n in collections.Counter(kind_column(r['kind']) for r in cheaper).most_common()))

    rules = collections.Counter((r["kind"], r["rule"] or "-") for r in rows)
    print("\nRules that choose each kind of goal (- is a choice outside the scan, by state):")
    by_kind = collections.defaultdict(list)
    for (kind, rule), n in rules.most_common():
        by_kind[kind].append(f"{rule} {n}")
    for kind, _ in kinds.most_common():
        print(f"  {kind}: " + ", ".join(by_kind[kind]))


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("dirs", nargs="+", help="run folders, or folders of run folders")
    p.add_argument("--table", help="write one row per decision to FILE as tab-separated values")
    p.add_argument("--from-minute", type=float, default=0, help="only decisions from this minute of the game")
    p.add_argument("--to-minute", type=float, default=1e9, help="only decisions before this minute of the game")
    args = p.parse_args()

    rows = []
    for run_dir in run_folders(args.dirs):
        name = os.path.basename(os.path.normpath(run_dir))
        for record in read_decisions(run_dir):
            r = row(name, record)
            if args.from_minute <= r["minute"] < args.to_minute:
                rows.append(r)
    if not rows:
        raise SystemExit("No decision events. Run the games with XBDECISIONS=1.")
    if args.table:
        with open(args.table, "w", newline="") as f:
            writer = csv.DictWriter(f, fieldnames=COLUMNS, delimiter="\t")
            writer.writeheader()
            writer.writerows(rows)
    report(rows)


if __name__ == "__main__":
    sys.exit(main())
