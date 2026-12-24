//
//  PillHitModel.swift
//  Standard Autopilot
//
//  The chance that a pillbox shell hits a tank, as learned from games.
//

import Foundation

/// Gives the chance that one shell of a pillbox that sees the tank hits it,
/// for what a path planner knows of a tile: the distance to the pillbox, the
/// cost of the terrain, forest, and a boat on water.
///
/// The weights come from `Simulator/train-danger.py`, fitted on the danger
/// logs of 120 games alone on Everard Island (`DangerLog`), without the ticks
/// of attacks on pillboxes. On 24 held-out games the model gave a better
/// log-likelihood of the hits than `WorldModel.hitChance(atDistance:)`
/// (-0.01359 against -0.01458 per tick). The main difference: from 5 to 8
/// tiles about 1 shell in 5 hits, not 1 in 10.
enum PillHitModel {
    /// The distances in tiles at which the curve of the distance has a
    /// weight. Between two of them the weight is in a straight line.
    static let knots: [Float] = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10]
    static let distanceWeights: [Float] = [0.005, 0.151, 0.181, -0.157, -0.612, -1.259, -1.150, -1.251, -1.600,
                                           -1.351, 0]
    /// The weight of the logarithm of the movement cost of the tile.
    static let logCostWeight: Float = 0.202
    /// The weight of a forest tile that does not hide the tank.
    static let forestWeight: Float = -0.857
    /// The weight of a tank in a boat on water.
    static let boatWeight: Float = -0.091

    /// Returns the chance that a shell hits a tank at `distance` tiles from
    /// the pillbox, on a tile of movement cost `cost`. `forest` is true when
    /// the tile is forest that does not hide the tank, and `boatOnWater` when
    /// the tank is in a boat on water.
    static func chance(distance: Float, cost: Float, forest: Bool, boatOnWater: Bool) -> Float {
        let d = max(knots[0], min(knots[knots.count - 1], distance))
        var z: Float = 0
        for k in 0..<(knots.count - 1) where d <= knots[k + 1] {
            let t = (d - knots[k]) / (knots[k + 1] - knots[k])
            z = distanceWeights[k] * (1 - t) + distanceWeights[k + 1] * t
            break
        }
        z += logCostWeight * logf(max(cost, 0.1))
        if forest { z += forestWeight }
        if boatOnWater { z += boatWeight }
        return 1 / (1 + expf(-z))
    }
}
