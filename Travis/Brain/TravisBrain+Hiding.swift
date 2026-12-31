//
//  TravisBrain+Hiding.swift
//  Travis
//
//  Hides in forest from an enemy tank during a retreat to a far base.
//

import Foundation
import BoloKit

/// The deep forest tile where a retreating tank hides from an enemy tank, and
/// the times of the hiding.
struct HidingSpot {
    let tile: TilePos
    /// The step count at which the brain chose the tile.
    let startTick: Int
    /// The step count at which the tank arrived on the tile, or nil.
    var arrivedTick: Int?
    /// The last step count at which an enemy tank was within
    /// `hidingEnemyDistance`.
    var lastEnemyTick: Int
}

/// The hiding of the tank in forest during a retreat.
struct Hiding {
    /// The forest tile where the tank hides during a retreat, or nil.
    var spot: HidingSpot?
    /// The step count before which the tank does not hide.
    var blockedUntil = 0
}

extension TravisBrain {

    /// The distance in tiles to the base from which the tank hides: nearer
    /// bases are quicker to reach than the wait.
    var hidingBaseDistance: Float { 12 }
    /// The distance in tiles within which the tank looks for a hiding tile.
    var hidingSearchRadius: Int { Int(TakeParameters.active.hidingReach) }
    /// The distance in tiles from an enemy tank that a hiding tile needs.
    /// Within 3 tiles of a tank, forest does not hide the other tank.
    var hidingClearance: Float { 5 }
    /// The distance from the tank within which an enemy tank keeps it in its
    /// hiding place.
    var hidingEnemyDistance: Float { 14 }
    /// The steps without an enemy tank near after which the tank leaves its
    /// hiding place: 3 seconds.
    var hidingQuietSteps: Int { 150 }
    /// The steps after which the tank leaves its hiding place whatever the
    /// enemy does: 10 seconds. A tank that hides does not refuel.
    var hidingLimitSteps: Int { Int(TakeParameters.active.hidingLimit) }
    /// The steps after the end of a hiding in which the tank does not hide
    /// again: 12 seconds.
    var hidingPauseSteps: Int { 600 }

    /// Hides the tank in deep forest while an enemy tank hunts it, and returns
    /// true while the tank hides or drives to its
    /// hiding place. A retreating tank hides when its base is far. A tank with
    /// at most `TakeParameters.hideArmour` armour hides also on its way to a
    /// base that is not its own yet, because the enemy tank kills it on the
    /// base. The tank leaves the place when no enemy tank has been
    /// near for `hidingQuietSteps` steps, after `hidingLimitSteps` steps, or
    /// when an enemy tank comes within the range at which the forest does not
    /// hide it.
    func handleHiding(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) -> Bool {
        let enemyNear = world.enemyTanks.contains { distance($0.position, gameState.tankposition) <= hidingEnemyDistance }
        if var spot = hiding.spot {
            if enemyNear { spot.lastEnemyTick = tickCount }
            let closeEnemy = world.enemyTanks.contains { distance($0.position, gameState.tankposition) < 3.5 }
            let quiet = tickCount - spot.lastEnemyTick >= hidingQuietSteps
            if closeEnemy || quiet || tickCount - spot.startTick >= hidingLimitSteps {
                NSLog("[Brain] Leaving the hiding place at (%d, %d): %@", spot.tile.x, spot.tile.y,
                      closeEnemy ? "an enemy tank is near" : (quiet ? "no enemy tank near" : "the time is over"))
                hiding.spot = nil
                hiding.blockedUntil = tickCount + hidingPauseSteps
                route.path = nil
                route.replanCounter = replanInterval
                return false
            }
            if tankTile == spot.tile && gameState.tankspeed < 0.3 {
                spot.arrivedTick = spot.arrivedTick ?? tickCount
                hiding.spot = spot
                cmd.decelerate = true
                return true
            }
            hiding.spot = spot
            if route.replanCounter >= replanInterval || route.path == nil {
                if !planPathToTarget(from: tankTile, to: spot.tile, avoidingTanks: true) {
                    hiding.spot = nil
                    hiding.blockedUntil = tickCount + hidingPauseSteps
                    return false
                }
            }
            if let path = route.path, !path.isEmpty {
                applySteeringToCmd(steering.followPath(path, gameState: gameState, tolerance: SteeringController.travelTolerance), cmd: cmd)
            } else {
                cmd.decelerate = true
            }
            return true
        }
        guard tickCount >= hiding.blockedUntil, fightOrFlight.isHunted, fightOrFlight.advice != .fight,
              (fightOrFlight.baseTiles ?? 0) > hidingBaseDistance || Float(gameState.tankarmor) <= TakeParameters.active.hideArmour,
              gameState.tankhasboat == 0, !world.isDeepForest(at: tankTile) else { return false }
        let enemies = world.enemyTanks.map(\.position)
        guard let tile = world.nearestHidingTile(to: tankTile, within: hidingSearchRadius, clearance: hidingClearance,
                                                 avoiding: enemies) else { return false }
        NSLog("[Brain] Hiding in the forest at (%d, %d) from the enemy tank with %d armour, the base is %.0f tiles away",
              tile.x, tile.y, gameState.tankarmor, fightOrFlight.baseTiles ?? -1)
        hiding.spot = HidingSpot(tile: tile, startTick: tickCount, arrivedTick: nil, lastEnemyTick: tickCount)
        route.path = nil
        route.replanCounter = replanInterval
        return true
    }
}
