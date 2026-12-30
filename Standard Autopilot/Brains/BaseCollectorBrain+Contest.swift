//
//  BaseCollectorBrain+Contest.swift
//  Standard Autopilot
//
//  Keeps the tank away from the places where an enemy tank plays, so that it
//  takes bases and pillboxes that nobody contests.
//

import Foundation
import BoloKit

extension BaseCollectorBrain {

    /// Returns true when `base` changed hands
    /// `TakeParameters.contestedChanges` times or more in the last minutes.
    /// The tank leaves such a base alone, unless it holds no base.
    func isContested(_ base: BaseInfo) -> Bool {
        let limit = TakeParameters.active.contestedChanges
        guard limit > 0, base.ownership == .hostile, !world.friendlyBases.isEmpty else { return false }
        return Float(baseContests.recentChanges(of: base.number, at: gameTick)) >= limit
    }

    /// Returns the tiles that an enemy tank adds to the cost of a target at
    /// `tile` (`TakeParameters.enemyClaimTiles`): an enemy tank that the
    /// player sees is near it, and nearer than the tank at `tankTile`.
    func enemyClaimCost(at tile: TilePos, from tankTile: TilePos) -> Float {
        let weight = TakeParameters.active.enemyClaimTiles
        guard weight > 0 else { return 0 }
        let own = tile.floatDistance(to: tankTile)
        return world.enemyTanks.contains {
            let away = distance($0.position, tile.vec2f)
            return away <= enemyClaimReach && away < own
        } ? weight : 0
    }

    /// The distance in tiles from a target within which an enemy tank claims
    /// it.
    var enemyClaimReach: Float { 14 }
}
