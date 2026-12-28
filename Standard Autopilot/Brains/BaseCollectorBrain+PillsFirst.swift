//
//  BaseCollectorBrain+PillsFirst.swift
//  Standard Autopilot
//
//  Pillboxes before enemy bases: the rules that take pillboxes first, keep
//  trees for their takes, and mine the enemy bases that the tank passes
//  instead of shooting them.
//

import Foundation
import BoloKit

extension BaseCollectorBrain {

    /// True when a live pillbox comes before an enemy base
    /// (`TakeParameters.pillsFirst`).
    var pillsFirst: Bool { TakeParameters.active.pillsFirst > 0 }

    /// Starts the attack on the live pillbox `pill`, or first a trip for
    /// trees when the tank has fewer than `TakeParameters.pillTreeStock`
    /// trees. Walls and roads for the take use trees, and the forest near a
    /// pillbox is often in its range. After the trip, the brain chooses its
    /// goal again.
    func startLivePillAttack(_ pill: PillInfo, gameState: GSRobotGameState, tankTile: TilePos) {
        let stock = Int32(TakeParameters.active.pillTreeStock)
        if stock > 0, pill.armorLevel > 0, gameState.tanktrees < stock,
           startTreeTrip(needed: stock, resumesPillAttack: false, toward: pill.pos, gameState: gameState,
                         tankTile: tankTile) {
            NSLog("[Brain] Trees for pillbox %d first: %d trees", pill.number, gameState.tanktrees)
            noteRule("treesForPill")
            return
        }
        startPillAttack(pill)
    }

    /// The trees up to which the builder gets trees next to the tank on the
    /// way: a full stock with `TakeParameters.greedyTrees`, else the tree
    /// budget.
    var passingTreeTarget: Int32 {
        TakeParameters.active.greedyTrees > 0 ? Int32(kMaxTrees) - 1 : treeBudget
    }

    /// Returns a tile next to an enemy base for a mine of the builder, or nil
    /// when there is none. The base lies within `builderReach` of the tank,
    /// no hostile pillbox covers it, and the builder has laid fewer than
    /// `TakeParameters.mineEnemyBases` mines at it. The tile is grass, road,
    /// swamp, rubble or forest that the builder can walk to safely, the one
    /// nearest to the tank. The tank does not mine a base that it raids now,
    /// and needs a mine to lay.
    func enemyBaseMineSpot(gameState: GSRobotGameState) -> TilePos? {
        let limit = Int(TakeParameters.active.mineEnemyBases)
        guard limit > 0, world.hasOpponents, gameState.tankmines > 0 else { return nil }
        let position = gameState.tankposition
        let minable: [GSTileType] = [.grassTile, .roadTile, .swampTile, .rubbleTile, .forestTile]
        // The base of a raid in progress becomes the player's own.
        let raided = state == .navigatingToBase || state == .attackingBase ? targetBase?.pos : nil
        var best: (tile: TilePos, distance: Float)?
        for base in world.hostileBases where base.pos != raided
            && distance(position, base.pos.vec2f) <= builderReach
            && (enemyBaseMines[base.number]?.count ?? 0) < limit
            && world.pillsThreatening(base.pos).isEmpty {
            for dy in -1...1 {
                for dx in -1...1 where dx != 0 || dy != 0 {
                    let tile = TilePos(x: base.pos.x + dx, y: base.pos.y + dy)
                    let d = distance(position, tile.vec2f)
                    guard d <= builderReach, d < best?.distance ?? .infinity,
                          minable.contains(world.tile(at: tile)),
                          builderIsSafe(at: tile), world.builderCanWalk(from: position, to: tile) else { continue }
                    best = (tile, d)
                }
            }
        }
        return best?.tile
    }

    /// Notes a mine of the builder at `tile` next to an enemy base.
    func noteEnemyBaseMine(at tile: TilePos) {
        guard let base = world.hostileBases.first(where: {
            abs($0.pos.x - tile.x) <= 1 && abs($0.pos.y - tile.y) <= 1
        }) else { return }
        enemyBaseMines[base.number, default: []].insert(tile)
    }
}
