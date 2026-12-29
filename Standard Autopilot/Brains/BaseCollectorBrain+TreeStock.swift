import Foundation

/// A stock of trees that the tank keeps before it knows what the trees are
/// for. With trees in stock, a new plan does not wait for a trip to forest.
/// The stock is on when `TakeParameters.treeStock` is above 0.
extension BaseCollectorBrain {
    /// The trees that the tank keeps in stock: `TakeParameters.treeStock`,
    /// at least the tree budget and at most a full stock of 40.
    var treeStockTarget: Int32 {
        max(treeBudget, min(Int32(kMaxTrees), Int32(TakeParameters.active.treeStock)))
    }

    /// The least armour with which the tank leaves its way for a stock trip.
    var treeStockMinArmour: Int32 { Int32(kMaxArmor / 2) }

    /// The distance of an enemy tank within which no stock trip starts.
    var treeStockEnemyDistance: Float { 15 }

    /// The steps after a stock trip that found no forest before the next
    /// search.
    var treeStockRetrySteps: Int { 500 }

    /// Returns true when no hostile pillbox threatens `tile` or a tile within
    /// 2 tiles of it. A tank that stops near the tile may roll on that far.
    func isClearOfPills(around tile: TilePos) -> Bool {
        (-2...2).allSatisfy { dy in
            (-2...2).allSatisfy { dx in world.pillsThreatening(TilePos(x: tile.x + dx, y: tile.y + dy)).isEmpty }
        }
    }

    /// Starts a short trip for trees when the stock is on and the tank has
    /// fewer than `treeStockTarget`. The trip goes only to safe forest within
    /// `TakeParameters.treeStockTiles` tiles, and only while the tank has
    /// shells, half its armour or more, and no enemy tank or hostile
    /// pillbox near the tank, the forest or the path. Returns true when the trip started.
    func startTreeStockTrip(gameState: GSRobotGameState, tankTile: TilePos) -> Bool {
        let params = TakeParameters.active
        guard params.treeStock > 0, params.treeStockTiles > 0, stocks.trees < treeStockTarget,
              tickCount >= treeStockBlockedUntil, tickCount >= treeTripBlockedUntil,
              gameState.builderstate == 1, gameState.tankhasboat == 0,
              gameState.tankshells > Int32(kLowShellsThreshold), gameState.tankarmor >= treeStockMinArmour,
              isClearOfPills(around: tankTile),
              !world.enemyTanks.contains(where: { distance($0.position, gameState.tankposition) < treeStockEnemyDistance })
        else { return false }
        // Forest tiles are slow, so a path into forest costs more than its
        // tiles of grass.
        let maxCost = params.treeStockTiles * 2
        let candidates = world.forestTiles(near: tankTile, within: Int(params.treeStockTiles))
            .filter { !failedRoads.contains($0) && builderIsSafe(at: $0, from: $0.vec2f) && isClearOfPills(around: $0) }
            .prefix(treeTripCandidates)
        for forest in candidates {
            guard planPathToTarget(from: tankTile, to: forest), let path = currentPath, path.totalCost <= maxCost,
                  path.waypoints.allSatisfy({ world.pillsThreatening($0).isEmpty })
            else { continue }
            NSLog("[Brain] Stocking trees at (%d, %d): has %d, keeps %d", forest.x, forest.y,
                  gameState.tanktrees, treeStockTarget)
            treeTrip = TreeTrip(forest: forest, wantedTrees: treeStockTarget, neededTrees: 0,
                                startTick: tickCount, resumesPillAttack: false)
            state = .gettingTrees
            return true
        }
        currentPath = nil
        treeStockBlockedUntil = tickCount + treeStockRetrySteps
        return false
    }
}
