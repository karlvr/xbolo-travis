//
//  BaseCollectorBrain+Empty.swift
//  Standard Autopilot
//
//  Keeps a tank without shells alive until it has shells again.
//

import Foundation
import BoloKit

extension BaseCollectorBrain {

    /// True when the tank has too few shells to defend itself
    /// (`TakeParameters.emptyCare`) and an opponent is in the game. Such a
    /// tank loses each meeting with an enemy tank.
    var isDefenceless: Bool {
        TakeParameters.active.emptyCare > 0 && world.hasOpponents
            && Float(stocks.shells) < TakeParameters.active.emptyCare
    }

    /// Sends a defenceless tank to the base with the lowest refuel cost that
    /// gives it enough shells. Returns false when the tank can defend itself,
    /// carries pillboxes, when a neutral base is nearer or the player races
    /// for bases and has a neutral one to go to, or when no safe base has the
    /// shells.
    /// - Parameter target: The base that the tank would go to otherwise.
    func startEmptyRefuel(before target: BaseInfo?, tankTile: TilePos) -> Bool {
        guard isDefenceless, !posture.carriesPills,
              let base = rankedRefuelBases(near: tankTile).first(where: {
                  $0.base.pos != tankTile
                      && Float(stocks.shells) + stocksOf($0.base, at: gameTick).shells >= 2 * TakeParameters.active.emptyCare
              })?.base else { return false }
        // A neutral base is full, so a nearer one serves the tank as well. In
        // the race for bases, each neutral base does.
        if let target, target.ownership == .neutral,
           phasePlan.phase == .settle && playsPhases
            || target.pos.floatDistance(to: tankTile) <= base.pos.floatDistance(to: tankTile) { return false }
        logRefuelChoice("Too few shells to defend itself — refuelling at", base: base)
        noteRule("emptyRefuel")
        refuelBase = base
        currentPath = nil
        replanCounter = replanInterval
        state = .retreatingToRefuel
        return true
    }

    /// Notes that the tank died at `tile`. When a pillbox can fire at a
    /// friendly base near that tile, the tank does not go back to refuel
    /// there for a while (`TakeParameters.deadlyBaseMinutes`).
    func noteDeathNearBase(at tile: TilePos) {
        let minutes = TakeParameters.active.deadlyBaseMinutes
        guard minutes > 0 else { return }
        for base in world.friendlyBases where base.pos.floatDistance(to: tile) <= WorldModel.pillRange
            && !world.pillsThreatening(base.pos).isEmpty {
            NSLog("[Brain] The tank died near the covered base at (%d, %d) — not refuelling there for %.0f minutes",
                  base.pos.x, base.pos.y, minutes)
            deadlyBases[base.number] = tickCount + Int(minutes * 60) * kTicksPerSec
        }
    }

    /// Returns true when the tank died near `base` lately, under the fire of a
    /// pillbox that covers it.
    func isDeadly(_ base: BaseInfo) -> Bool {
        (deadlyBases[base.number] ?? 0) > tickCount
    }
}
