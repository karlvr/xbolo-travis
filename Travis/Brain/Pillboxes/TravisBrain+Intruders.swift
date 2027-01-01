//
//  TravisBrain+Intruders.swift
//  Travis
//
//  Removes the pillboxes that enemies put next to the bases of the player.
//

import Foundation

/// An intruder is a live pillbox of another player that covers a friendly base
/// and stands nearer to it than to any base of an enemy. It fires at the tank in
/// its own home, and it covers an enemy that takes the friendly pillboxes there.
/// So it goes before other work, and a defence does not stand in its fire.
extension TravisBrain {
    /// The distance in tiles from the tank within which it goes back for an
    /// intruder.
    var intruderReach: Float { 60 }

    /// Returns true when `pill` is an intruder.
    func isIntruder(_ pill: PillInfo) -> Bool {
        guard pill.ownership == .hostile, pill.owner >= 0, pill.armorLevel > 0,
              let home = world.friendlyBases.map({ $0.pos.floatDistance(to: pill.pos) }).min(),
              home <= WorldModel.pillRange else { return false }
        return !world.hostileBases.contains { $0.pos.floatDistance(to: pill.pos) < home }
    }

    /// Returns the intruder that the tank goes for, or nil when there is none
    /// that it can attack or refuel for. One next to a friendly pillbox comes
    /// first, then the nearest.
    func intruder() -> PillInfo? {
        guard Parameters.forts.clearsIntruders, world.hasOpponents else { return nil }
        func guards(_ pill: PillInfo) -> Bool {
            world.pills.contains {
                $0.ownership == .friendly && $0.pos.floatDistance(to: pill.pos) <= WorldModel.pillRange
            }
        }
        func rank(_ pill: PillInfo) -> Float { pill.pos.floatDistance(to: tankTile) + (guards(pill) ? 0 : 30) }
        return world.pills
            .filter { isIntruder($0) && $0.pos.floatDistance(to: tankTile) <= intruderReach
                && !isUnreachable($0.pos) && !pillMemory.paused.isPaused($0.pos, at: tickCount) }
            .min { rank($0) < rank($1) }
    }

    /// True when the tank attacks an intruder.
    var isAttackingIntruder: Bool {
        guard Parameters.forts.clearsIntruders, let number = state.pillAttack?.pill,
              let pill = world.pill(number: number) else { return false }
        return isIntruder(pill)
    }

    /// Returns true when an intruder fires at a tank on `tile`.
    func intruderCovers(_ tile: TilePos) -> Bool {
        Parameters.forts.clearsIntruders && world.pillsThreatening(tile).contains { isIntruder($0) }
    }

    /// Attacks an intruder, or refuels for the attack.
    func startIntruderGoal(_ scan: GoalScan) throws(GoalSkip) {
        guard Parameters.forts.clearsIntruders else { throw .off }
        guard let pill = intruder() else { throw GoalSkip("no enemy pillbox in the home") }
        if readyToAttackPills {
            NSLog("[Brain] Pillbox %d of player %d stands in the home at (%d, %d) — clearing it", pill.number, pill.owner,
                  pill.pos.x, pill.pos.y)
            noteRule("intruder")
            startPillAttack(pill)
            return
        }
        guard let base = usefulRefuelBase(near: tankTile) else { throw GoalSkip("no base to refuel on for the pillbox in the home") }
        NSLog("[Brain] Refuelling to clear pillbox %d from the home: %d armour and %d shells", pill.number,
              stocks.armour, stocks.shells)
        noteRule("intruderRefuel")
        startRefuel(at: base)
    }
}
