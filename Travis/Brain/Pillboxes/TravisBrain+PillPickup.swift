//
//  TravisBrain+PillPickup.swift
//  Travis
//
//  The pickup of dead pillboxes.
//

import Foundation
import BoloKit

/// The drive to a dead pillbox: its length in ticks, and the expected hits of
/// live pillboxes on the way in and on the way out of their range.
struct PickupTrip {
    var ticks: Float = 0
    var hitsIn: Float = 0
    var hitsOut: Float = 0
}

extension TravisBrain {

    /// Drives the tank onto the dead pillbox `dead` from behind a wall that
    /// stops the shells of the one calm live pillbox that covers it, while
    /// no enemy tank is near. A wall costs a trip of the builder, and it
    /// keeps the live pillbox calm for its own take. Returns false when the
    /// brain does not use a wall: then the tank drives in at once.
    func shieldedPickup(_ attack: inout PillAttack, dead: PillInfo, cmd: GSRobotCommandState) -> Bool {
        let covers = world.pillsThreatening(dead.pos)
        guard Parameters.pickup.shieldPickup, covers.count == 1, let cover = covers.first,
              !world.enemyTanks.contains(where: { distance($0.position, dead.pos.vec2f) < pickupUrgencyDistance })
        else { return false }
        if !attack.shieldPlanned {
            attack.shieldPlanned = true
            guard pillHeat.fireInterval(of: cover.number) >= hotPillInterval,
                  gameState.builder == .inTank, let plan = world.shieldedPickup(of: dead.pos, from: cover),
                  hasTrees(2, for: .shieldWall) else { return false }
            NSLog("[Brain] Wall at (%d, %d) against pillbox %d for the pickup of pillbox %d",
                  plan.walls[0].x, plan.walls[0].y, cover.number, dead.number)
            attack.take = plan
            attack.wallsPlanTick = tickCount
            attack.phase = .buildingWalls(startTick: tickCount)
            route.restart()
        }
        guard let take = attack.take, take.spot == dead.pos else { return false }
        if case .buildingWalls(let startTick) = attack.phase {
            buildWalls(&attack, pill: cover, startTick: startTick, cmd: cmd)
            return true
        }
        // The wall stands, or the builder could not build it.
        guard take.walls.allSatisfy({ world.isShellBlock(at: $0) }) else { return false }
        applySteeringToCmd(steering.steerToward(target: dead.pos.vec2f, gameState: gameState), cmd: cmd)
        return true
    }

    /// Returns the nearest dead pillbox within `deadPillReach` of the tank
    /// that the tank can go for (`canPickUp`), or nil when there is none. A
    /// tank that dies drops its pillboxes with 0 armour, and any tank can pick
    /// up a dead pillbox, the friendly ones too. Pillboxes are hard to
    /// capture, so a dead one near the tank comes first.
    func nearDeadPill() -> PillInfo? {
        let candidates = world.pills.filter { pill in
            // A pillbox that the tank dropped when it died stays the
            // player's until another tank takes it: the tank goes back for it
            // from anywhere.
            pill.armorLevel == 0 && (pill.pos.floatDistance(to: tankTile) <= deadPillReach || pill.ownership == .friendly)
                && !isUnreachable(pill.pos) && !world.liesInDeepWater(pill.pos)
                && !(pill.ownership == .friendly && pillMemory.paused.isPaused(pill.pos, at: tickCount))
        }
        return candidates.sorted { $0.pos.floatDistance(to: tankTile) < $1.pos.floatDistance(to: tankTile) }
            .first { canPickUp($0, from: tankTile) }
    }

    /// Returns the dead pillbox that a tank with low armour picks up before it
    /// refuels, or nil when it refuels first. A dead pillbox does not fire,
    /// and the next tank that comes by can take it. A pickup starts when the
    /// pillbox lies within `Parameters.pickup.pickupReach` tiles and the tank can
    /// go for it (`canPickUp`). A pickup
    /// that has started goes on until the tank has the pillbox. In both cases
    /// the pillbox must be nearer to the tank than to each enemy tank in
    /// sight, and a fight that the tank must take comes first.
    func pickupBeforeRefuel() -> PillInfo? {
        let reach = Parameters.pickup.pickupReach
        guard reach > 0, state.kind == .retreatingToRefuel || shouldRetreat(),
              !state.isUnderPillFire,
              fightOrFlight.advice != .fight else { return nil }
        func isNearest(_ pill: PillInfo) -> Bool {
            let dist = pill.pos.floatDistance(to: tankTile)
            return !world.enemyTanks.contains { distance($0.position, pill.pos.vec2f) < dist }
        }
        if let started = state.pillAttack.flatMap({ world.pill(number: $0.pill) }), started.armorLevel == 0 {
            return isNearest(started) ? started : nil
        }
        guard gameState.tankhasboat == 0, let pill = nearDeadPill(), isNearest(pill),
              pill.pos.floatDistance(to: tankTile) <= reach else { return nil }
        return pill
    }

    /// Returns true when the tank on `tankTile` does well to go for the dead
    /// pillbox `pill` now. The drive must be at most
    /// `Parameters.pickup.pickupDrive` tiles of grass. The armour of the tank
    /// must cover the hits of the live pillboxes on the way in and out. With
    /// `Parameters.pickup.riskyPickup`, it is enough that the tank gets there and
    /// can put the pillbox down (`isWorthDeath`). The brain keeps the answer
    /// for `attackWayCacheSteps` steps, while the armour stays the same.
    func canPickUp(_ pill: PillInfo, from tankTile: TilePos) -> Bool {
        if let cached = pillMemory.pickupChecks[pill.number], cached.armour == stocks.armour,
           tickCount - cached.tick < attackWayCacheSteps {
            return cached.canPickUp
        }
        var result = false
        if let trip = pickupTrip(to: pill, from: tankTile),
           trip.ticks <= (pill.ownership == .friendly ? droppedPillDrive : Parameters.pickup.pickupDrive) * RefuelPlanner.ticksPerTile {
            let left = Float(stocks.armour) - hitArmour * trip.hitsIn.rounded(.up)
            result = left > hitArmour * trip.hitsOut.rounded(.up) || (left > 0 && isWorthDeath(at: pill.pos))
        }
        pillMemory.pickupChecks[pill.number] = (tickCount, stocks.armour, result)
        return result
    }

    /// Returns the length of the drive from `tankTile` onto `pill` and the
    /// expected hits on it, or nil when no path leads there. Each live
    /// pillbox that covers a tile of the path fires at its interval.
    private func pickupTrip(to pill: PillInfo, from tankTile: TilePos) -> PickupTrip? {
        guard let path = pathfinder.findPath(from: tankTile, to: pill.pos, breakWalls: stocks.shells >= wallBreakMinShells)
        else { return nil }
        var trip = PickupTrip()
        for tile in path.waypoints {
            let speed = world.tankSpeed(on: tile)
            let ticks = speed > 0 ? Float(kTicksPerSec) / speed : wallOnWayTicks
            let hits = world.pillsThreatening(tile).reduce(Float(0)) { $0 + ticks / pillHeat.fireInterval(of: $1.number) }
            trip.ticks += ticks
            trip.hitsIn += hits
            // The way out is as long as the last part of the way in that a
            // pillbox covers.
            trip.hitsOut = hits > 0 ? trip.hitsOut + hits : 0
        }
        return trip
    }

    /// Returns true when the tank may die to put a dead pillbox at `tile` down
    /// as its own. It has the trees and the builder for it and carries no
    /// other pillbox, which it would lose. A new tank is back before an enemy
    /// tank can shoot the pillbox down and take it, so the answer depends on
    /// the starts of the map (`deathCost`).
    private func isWorthDeath(at tile: TilePos) -> Bool {
        guard Parameters.pickup.riskyPickup, world.hasOpponents, stocks.pills == 0, stocks.trees >= pillTrees,
              builderJob == nil, builderWatch.outSince == nil else { return false }
        let enemyTiles = world.enemyTanks.map { distance($0.position, tile.vec2f) }.min() ?? unseenEnemyTiles
        return deathCost(at: tile) < enemyTakeTicks + enemyTiles * RefuelPlanner.ticksPerTile
    }

    /// Drives over a dead pillbox to pick it up. The tank first keeps out of the
    /// way of the shells that the pillbox fired before it died.
    func pickUpDeadPill(_ pill: PillInfo, attack: inout PillAttack, cmd: GSRobotCommandState) {
        // The shells that the pillbox fired before it died still fly.
        // The tank keeps out of their way until they land.
        if Parameters.sorties.dodgeExit,
           distance(gameState.tankposition, pill.pos.vec2f) <= pillShellReach + 0.5,
           pillShellsInFlight(from: pill) {
            var cease: PillAttack.Cease
            if case .ceasing(let current) = attack.phase {
                cease = current
            } else {
                cease = PillAttack.Cease(tick: gameState.tick, distance: distance(gameState.tankposition, pill.pos.vec2f),
                                         armour: stocks.armour)
            }
            if cease.side == 0 {
                cease.side = dodgeSide(from: pill)
            }
            attack.phase = .ceasing(cease)
            dodgeOut(from: pill, cease: &cease, cmd: cmd)
            attack.phase = .ceasing(cease)
            return
        }
        if shieldedPickup(&attack, dead: pill, cmd: cmd) {
            return
        }
        // A dead pillbox: drive over it to pick it up.
        attack.phase = .approaching
        if tankTile.distance(to: pill.pos) <= 1 {
            // Next to slow ground or water, the tank stops on the tile
            // instead of driving on past it.
            let slowAround = (-1...1).contains { dy in (-1...1).contains { dx in
                let tile = TilePos(x: pill.pos.x + dx, y: pill.pos.y + dy)
                return world.isWaterTile(at: tile) || world.tankSpeed(on: tile) < kGrassMaxSpeed
            } }
            applySteeringToCmd(steering.steerToward(target: pill.pos.vec2f, gameState: gameState,
                                                    stopAtTarget: slowAround), cmd: cmd)
            return
        }
        if route.needsPlan {
            if !planPathToTarget(from: tankTile, to: pill.pos, breakWalls: true) {
                abandonPillAttack(pill, reason: "no path to the dead pillbox")
                return
            }
        }
        if let path = route.path, !path.isEmpty {
            followPathBreakingWalls(path, cmd: cmd, tolerance: SteeringController.exactPath)
        }
        return
    }

    /// The distance within which the brain picks up a dead pillbox before
    /// anything else.
    var deadPillReach: Float { 15 }

    /// The longest drive, in tiles of grass, for which the tank goes back for
    /// a pillbox that it dropped.
    var droppedPillDrive: Float { 1000 }

    /// The distance in tiles of an enemy tank within which the tank picks up
    /// a dead pillbox at once, without a wall against the pillbox that
    /// covers it.
    var pickupUrgencyDistance: Float { 20 }
}
