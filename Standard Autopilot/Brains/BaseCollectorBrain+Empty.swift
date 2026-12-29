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
    /// for bases and has a neutral one to go to, or when no base has the
    /// shells.
    /// - Parameter target: The base that the tank would go to otherwise.
    func startEmptyRefuel(before target: BaseInfo?, tankTile: TilePos) -> Bool {
        guard isDefenceless, !posture.carriesPills,
              let base = rankedRefuelBases(near: tankTile).first(where: {
                  $0.base.pos != tankTile
                      && Float(stocks.shells) + stocksOf($0.base, at: gameTick).shells >= 2 * TakeParameters.active.emptyCare
              })?.base ?? baseWorthTheFire(near: tankTile) else { return false }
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

    /// The armour that a tank needs to refuel under the fire of a pillbox, and
    /// the armour at or below which it stops.
    var calmRefuelMinArmour: Int32 { 30 }
    var calmRefuelStopArmour: Int32 { 20 }
    /// The shells that a base must have for a refuel under fire, and the
    /// shells with which the tank stops.
    var calmRefuelBaseShells: Float { 20 }
    var calmRefuelStopShells: Int32 { 30 }
    /// The steps for which a tank that lost its armour at a base under fire
    /// does not refuel there: a minute.
    var calmRefuelPause: Int { 3000 }

    /// Returns the nearest friendly base with shells that one calm pillbox
    /// covers (`TakeParameters.calmRefuelTiles`), or nil when the tank has
    /// shells, has too little armour for the fire, or is hunted. A base gives
    /// armour faster than a calm pillbox takes it.
    func baseWorthTheFire(near tankTile: TilePos) -> BaseInfo? {
        let reach = TakeParameters.active.calmRefuelTiles
        guard reach > 0, Float(stocks.shells) < RefuelPlanner.goOnShells, stocks.armour >= calmRefuelMinArmour,
              fightOrFlight.threat == nil, !posture.carriesPills else { return nil }
        return world.friendlyBases.filter { base in
            let threats = world.pillsThreatening(base.pos)
            return threats.count == 1 && pillHeat.fireInterval(of: threats[0].number) >= PillHeatTracker.calmInterval
                && base.pos != tankTile && base.pos.floatDistance(to: tankTile) <= reach && !isDeadly(base)
                && unreachableTargets[base.pos] == nil && stocksOf(base, at: gameTick).shells >= calmRefuelBaseShells
        }.min { $0.pos.floatDistance(to: tankTile) < $1.pos.floatDistance(to: tankTile) }
    }

    /// Returns true when the tank must leave `base`, where a pillbox fires at
    /// it: it has enough shells, or its armour is low. A base that cost the
    /// armour does not count for a refuel under fire for a while.
    func leavesFire(at base: BaseInfo) -> Bool {
        guard TakeParameters.active.calmRefuelTiles > 0, !world.pillsThreatening(base.pos).isEmpty else { return false }
        if stocks.armour <= calmRefuelStopArmour {
            deadlyBases[base.number] = max(deadlyBases[base.number] ?? 0, tickCount + calmRefuelPause)
        } else if stocks.shells < calmRefuelStopShells {
            return false
        }
        NSLog("[Brain] Leaving the base at (%d, %d) under fire: %d armour and %d shells", base.pos.x, base.pos.y,
              stocks.armour, stocks.shells)
        return true
    }
}
