import Foundation

/// A stock of trees that the tank keeps before it knows what the trees are
/// for. With trees in stock, a new plan does not wait for a trip to forest.
/// The stock is on when `TakeParameters.treeStock` is above 0.
extension TravisBrain {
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

    /// Returns true when the tank can leave its way for a short trip for
    /// trees: the builder is in the tank, the tank has no boat, it has shells
    /// and half its armour or more, and no enemy tank or hostile pillbox is
    /// near it.
    func isReadyForTreeStockTrip(gameState: GSRobotGameState, tankTile: TilePos) -> Bool {
        gameState.builderstate == 1 && gameState.tankhasboat == 0
            && gameState.tankshells > Int32(kLowShellsThreshold) && gameState.tankarmor >= treeStockMinArmour
            && isClearOfPills(around: tankTile)
            && !world.enemyTanks.contains(where: { distance($0.position, gameState.tankposition) < treeStockEnemyDistance })
    }

    /// The safe forest tiles within `maxTiles` tiles of `tankTile` for a
    /// short trip for trees, nearest first. The builder is safe at each one,
    /// and no hostile pillbox covers it.
    func treeStockForests(near tankTile: TilePos, within maxTiles: Float) -> [TilePos] {
        Array(world.forestTiles(near: tankTile, within: Int(maxTiles))
            .filter { !groundWork.failedRoads.contains($0) && builderIsSafe(at: $0, from: $0.vec2f) && isClearOfPills(around: $0) }
            .prefix(treeTripCandidates))
    }

    /// Plans a path to the first of `forests` that costs at most `maxCost`
    /// and passes no hostile pillbox, and starts a trip there for
    /// `wantedTrees` trees. Returns true when the trip started. When it
    /// returns false, the brain has no current path.
    func startTreeStockTrip(to forests: [TilePos], tankTile: TilePos, maxCost: Float, wantedTrees: Int32,
                            gameState: GSRobotGameState) -> Bool {
        for forest in forests {
            guard planPathToTarget(from: tankTile, to: forest), let path = route.path, path.totalCost <= maxCost,
                  path.waypoints.allSatisfy({ world.pillsThreatening($0).isEmpty })
            else { continue }
            NSLog("[Brain] Stocking trees at (%d, %d): has %d, keeps %d", forest.x, forest.y,
                  gameState.tanktrees, wantedTrees)
            treeSupply.trip = TreeTrip(forest: forest, wantedTrees: wantedTrees, neededTrees: 0,
                                startTick: tickCount, resumesPillAttack: false)
            state = .gettingTrees
            return true
        }
        route.path = nil
        return false
    }

    /// Starts a short trip for trees when the stock is on and the tank has
    /// fewer than `treeStockTarget`. The trip goes only to safe forest within
    /// `TakeParameters.treeStockTiles` tiles, and only while
    /// `isReadyForTreeStockTrip` is true. Returns true when the trip started.
    func startTreeStockTrip(gameState: GSRobotGameState, tankTile: TilePos) -> Bool {
        let params = TakeParameters.active
        guard params.treeStock > 0, params.treeStockTiles > 0, stocks.trees < treeStockTarget,
              tickCount >= treeSupply.stockBlockedUntil, tickCount >= treeSupply.tripBlockedUntil,
              isReadyForTreeStockTrip(gameState: gameState, tankTile: tankTile)
        else { return false }
        let forests = treeStockForests(near: tankTile, within: params.treeStockTiles)
        // Forest tiles are slow, so a path into forest costs more than its
        // tiles of grass.
        guard startTreeStockTrip(to: forests, tankTile: tankTile, maxCost: params.treeStockTiles * 2,
                                 wantedTrees: treeStockTarget, gameState: gameState)
        else {
            treeSupply.stockBlockedUntil = tickCount + treeStockRetrySteps
            return false
        }
        return true
    }

    /// Returns the cost of the cheapest path to one of `forests` that costs
    /// at most `maxCost` and passes no hostile pillbox, and that forest, or
    /// nil. It does not change the path of the brain.
    func cheapestTreeStockPath(to forests: [TilePos], tankTile: TilePos, maxCost: Float) -> (forest: TilePos, cost: Float)? {
        forests.compactMap { forest -> (forest: TilePos, cost: Float)? in
            guard let path = pathfinder.findPath(from: tankTile, to: forest), path.totalCost <= maxCost,
                  path.waypoints.allSatisfy({ world.pillsThreatening($0).isEmpty }) else { return nil }
            return (forest, path.totalCost)
        }.min { $0.cost < $1.cost }
    }
}
