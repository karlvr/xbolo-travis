//
//  TravisBrain+Empty.swift
//  Travis
//
//  Keeps a tank without shells alive until it has shells again.
//

import Foundation
import BoloKit

extension TravisBrain {

    /// True when the tank has too few shells to defend itself
    /// (`Parameters.refuel.emptyCare`) and an opponent is in the game. Such a
    /// tank loses each meeting with an enemy tank.
    var isDefenceless: Bool {
        Parameters.refuel.emptyCare > 0 && world.hasOpponents
            && Float(stocks.shells) < Parameters.refuel.emptyCare
    }

    /// Sends a defenceless tank to the base with the lowest refuel cost that
    /// gives it enough shells. Throws when the tank can defend itself,
    /// carries pillboxes, when a neutral base is nearer or the player races
    /// for bases and has a neutral one to go to, or when no base has the
    /// shells.
    /// - Parameter target: The base that the tank would go to otherwise.
    func startEmptyRefuel(before target: BaseInfo?) throws(GoalSkip) {
        guard Parameters.refuel.emptyCare > 0 else { throw .off }
        // A raid needs more shells than a defence does.
        let needed = target?.ownership == .hostile
            ? max(Parameters.refuel.emptyCare, Parameters.bases.raidShells) : Parameters.refuel.emptyCare
        guard world.hasOpponents else { throw GoalSkip("no opponent") }
        guard Float(stocks.shells) < needed else { throw GoalSkip("the tank has enough shells") }
        guard !posture.carriesPills else { throw GoalSkip("the tank carries pillboxes") }
        let raids = !isDefenceless
        guard let base = rankedRefuelBases(near: tankTile).first(where: {
                  $0.base.pos != tankTile
                      && Float(stocks.shells) + stocksOf($0.base, at: gameTick).shells >= 2 * Parameters.refuel.emptyCare
              })?.base ?? baseWorthTheFire(near: tankTile, anyDistance: Parameters.bases.raidShells > 0) else {
            throw GoalSkip("no base gives enough shells")
        }
        // A neutral base is full, so a nearer one serves the tank as well. In
        // the race for bases, each neutral base does.
        if let target, target.ownership == .neutral,
           phasePlan.phase == .settle && playsPhases
            || target.pos.floatDistance(to: tankTile) <= base.pos.floatDistance(to: tankTile) {
            throw GoalSkip("a neutral base serves the tank as well")
        }
        logRefuelChoice(raids ? "Too few shells for a raid — refuelling at" : "Too few shells to defend itself — refuelling at",
                        base: base)
        noteRule("emptyRefuel")
        route.restart()
        state = .retreatingToRefuel(to: base)
    }

    /// Notes that the tank died at `tile`. When a pillbox can fire at a
    /// friendly base near that tile, the tank does not go back to refuel
    /// there for a while (`Parameters.refuel.deadlyBaseMinutes`).
    func noteDeathNearBase(at tile: TilePos) {
        let minutes = Parameters.refuel.deadlyBaseMinutes
        guard minutes > 0 else { return }
        for base in world.friendlyBases where base.pos.floatDistance(to: tile) <= WorldModel.pillRange
            && !world.pillsThreatening(base.pos).isEmpty {
            NSLog("[Brain] The tank died near the covered base at (%d, %d) — not refuelling there for %.0f minutes",
                  base.pos.x, base.pos.y, minutes)
            refuel.deadlyBases.pause(base.number, for: Int(minutes * 60) * kTicksPerSec, at: tickCount)
        }
    }

    /// Returns true when the tank died near `base` lately, under the fire of a
    /// pillbox that covers it.
    func isDeadly(_ base: BaseInfo) -> Bool {
        refuel.deadlyBases.isPaused(base.number, at: tickCount)
    }

    /// The armour that a tank needs to refuel under the fire of a pillbox, and
    /// the armour at or below which it stops.
    var calmRefuelMinArmour: Int32 { 30 }
    var calmRefuelStopArmour: Int32 { 20 }
    /// The shells that a base must have for a refuel under fire, and the
    /// shells with which the tank stops.
    var calmRefuelBaseShells: Float { 20 }
    var calmRefuelStopShells: Int32 { 30 }
    /// The armour that a tank needs for the drive through the fire of a calm
    /// pillbox to a base: it takes two hits or three on the way.
    var calmApproachArmour: Int32 { 15 }
    /// The steps for which a tank that lost its armour at a base under fire
    /// does not refuel there: a minute.
    var calmRefuelPause: Int { 3000 }

    /// Returns the nearest friendly base with shells that one calm pillbox
    /// covers (`Parameters.refuel.calmRefuelTiles`), or nil when the tank has
    /// shells, has too little armour for the fire, or is hunted. A base gives
    /// armour faster than a calm pillbox takes it.
    /// - Parameter anyDistance: True when a base farther away than
    ///   `calmRefuelTiles` counts too.
    func baseWorthTheFire(near tankTile: TilePos, anyDistance: Bool = false) -> BaseInfo? {
        let reach = anyDistance ? Float.infinity : Parameters.refuel.calmRefuelTiles
        guard Parameters.refuel.calmRefuelTiles > 0,
              Float(stocks.shells) < (anyDistance ? max(Parameters.bases.raidShells, RefuelPlanner.goOnShells) : RefuelPlanner.goOnShells),
              stocks.armour >= (Parameters.refuel.staysWhileGaining ? calmApproachArmour : calmRefuelMinArmour),
              fightOrFlight.threat == nil, !posture.carriesPills else { return nil }
        return world.friendlyBases.filter { base in
            let threats = world.pillsThreatening(base.pos)
            return threats.count == 1 && pillHeat.fireInterval(of: threats[0].number) >= PillHeatTracker.calmInterval
                && base.pos != tankTile && base.pos.floatDistance(to: tankTile) <= reach && !isDeadly(base)
                && !isUnreachable(base.pos) && stocksOf(base, at: gameTick).shells >= calmRefuelBaseShells
        }.min { $0.pos.floatDistance(to: tankTile) < $1.pos.floatDistance(to: tankTile) }
    }

    /// Returns true when `base` gives the tank armour faster than the
    /// pillboxes take it (`Parameters.refuel.staysWhileGaining`): only one
    /// pillbox fires at it, that pillbox is calm, and the base has armour and
    /// shells. The armour of a tank that stands still there rises, whatever
    /// it is now, and then the shells do.
    func gainsUnderFire(at base: BaseInfo) -> Bool {
        guard Parameters.refuel.staysWhileGaining, fightOrFlight.threat == nil else { return false }
        let threats = world.pillsThreatening(base.pos)
        let stock = stocksOf(base, at: gameTick)
        return threats.count == 1 && pillHeat.fireInterval(of: threats[0].number) >= PillHeatTracker.calmInterval
            && stock.armour >= calmBaseArmour && stock.shells >= 1
    }

    /// The armour that a base must have to make up for the hits of a calm
    /// pillbox.
    var calmBaseArmour: Float { 15 }

    /// Returns the point of `base` where the tank stops to refuel: its centre,
    /// or a point nearer the one pillbox that fires at it. Each hit pushes the
    /// tank away from the pillbox, and it must stay on the tile.
    func parkingPoint(on base: BaseInfo) -> Vec2f {
        let centre = base.pos.vec2f
        let threats = world.pillsThreatening(base.pos)
        guard Parameters.refuel.holdsBaseUnderFire, threats.count == 1 else { return centre }
        let to = threats[0].pos.vec2f
        let length = max(distance(centre, to), 0.01)
        return Vec2f(x: centre.x + (to.x - centre.x) / length * parkingOffset,
                     y: centre.y + (to.y - centre.y) / length * parkingOffset)
    }

    /// Keeps the tank at the parking point of `base` between the hits of a
    /// pillbox: it drives back as soon as a hit moves it, and faces the
    /// pillbox, so that the next way back is straight ahead.
    func holdParking(on base: BaseInfo, cmd: GSRobotCommandState) {
        guard let pill = world.pillsThreatening(base.pos).first else { return }
        let point = parkingPoint(on: base)
        let heading = headingToRadians(Int(gameState.tankheading))
        let bearing = angleTo(from: gameState.tankposition, to: pill.pos.vec2f)
        let turn = normalizeAngle(bearing - heading)
        if abs(turn) > .pi / 14 {
            cmd.left = turn > 0
            cmd.right = turn < 0
        }
        // The part of the way back that lies straight ahead.
        let behind = distance(gameState.tankposition, point)
            * cosf(normalizeAngle(angleTo(from: gameState.tankposition, to: point) - heading))
        if abs(turn) < .pi / 4, behind > parkingSlack + stoppingDistance(speed: gameState.tankspeed) {
            cmd.accelerate = true
            cmd.decelerate = false
        }
    }

    /// The distance in tiles behind the parking point at which the tank drives
    /// back to it.
    var parkingSlack: Float { 0.12 }

    /// The distance in tiles of that point from the centre of the base.
    var parkingOffset: Float { 0.4 }

    /// True when the tank refuels under the fire of a pillbox and must stand
    /// still for it (`Parameters.refuel.holdsBaseUnderFire`): a base refuels only
    /// a tank that does not move, and a dodge takes the tank off the base.
    var standsForRefuel: Bool {
        guard Parameters.refuel.holdsBaseUnderFire, fightOrFlight.threat == nil,
              case .refueling(let base) = state else { return false }
        return !world.pillsThreatening(base.pos).isEmpty
    }

    /// Returns true when the tank must leave `base`, where a pillbox fires at
    /// it: it has enough shells, or its armour is low. A base that cost the
    /// armour does not count for a refuel under fire for a while.
    func leavesFire(at base: BaseInfo) -> Bool {
        guard Parameters.refuel.calmRefuelTiles > 0, !world.pillsThreatening(base.pos).isEmpty else { return false }
        if Parameters.refuel.shelteredBaseTiles >= 0, world.isSheltered(base.pos) { return false }
        if stocks.shells < calmRefuelStopShells, gainsUnderFire(at: base) { return false }
        if stocks.armour <= calmRefuelStopArmour {
            refuel.deadlyBases.extend(base.number, for: calmRefuelPause, at: tickCount)
        } else if stocks.shells < calmRefuelStopShells {
            return false
        }
        NSLog("[Brain] Leaving the base at (%d, %d) under fire: %d armour and %d shells", base.pos.x, base.pos.y,
              stocks.armour, stocks.shells)
        return true
    }
}
