import Foundation

/// A stock of trees that the tank keeps before it knows what the trees are
/// for. With trees in stock, a new plan does not wait for a trip to forest.
/// The stock is on when `Parameters.trees.treeStock` is above 0.
extension TravisBrain {
    /// The trees that the tank keeps in stock: `Parameters.trees.treeStock`,
    /// at least the tree budget and at most a full stock of 40.
    var treeStockTarget: Int32 {
        max(treeBudget, min(Int32(kMaxTrees), Int32(Parameters.trees.treeStock)))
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
    func isReadyForTreeStockTrip() -> Bool {
        gameState.builder == .inTank && gameState.tankhasboat == 0
            && stocks.shells > Int32(kLowShellsThreshold) && stocks.armour >= treeStockMinArmour
            && isClearOfPills(around: tankTile)
            && !world.enemyTanks.contains(where: { distance($0.position, gameState.tankposition) < treeStockEnemyDistance })
    }

    /// The safe forest tiles within `maxTiles` tiles of `tankTile` for a
    /// short trip for trees, nearest first. The builder is safe at each one,
    /// and no hostile pillbox covers it.
    func treeStockForests(near tankTile: TilePos, within maxTiles: Float) -> [TilePos] {
        Array(world.forestTiles(near: tankTile, within: Int(maxTiles))
            .filter { !treesFail(at: $0) && builderIsSafe(at: $0, from: $0.vec2f) && isClearOfPills(around: $0) }
            .prefix(treeTripCandidates))
    }

    /// Plans a path to the first of `forests` that costs at most `maxCost`
    /// and passes no hostile pillbox, and starts a trip there for
    /// `wantedTrees` trees. Returns true when the trip started. When it
    /// returns false, the brain has no current path.
    func startTreeStockTrip(to forests: [TilePos], maxCost: Float, wantedTrees: Int32) -> Bool {
        for forest in forests {
            guard planPathToTarget(from: tankTile, to: forest), let path = route.path, path.totalCost <= maxCost,
                  path.waypoints.allSatisfy({ world.pillsThreatening($0).isEmpty })
            else { continue }
            NSLog("[Brain] Stocking trees at (%d, %d): has %d, keeps %d", forest.x, forest.y,
                  stocks.trees, wantedTrees)
            state = .gettingTrees(TreeTrip(forest: forest, wantedTrees: wantedTrees, neededTrees: 0, startTick: tickCount))
            return true
        }
        route.path = nil
        return false
    }

    /// The trees below which the tank goes farther for more.
    private var scarceTrees: Int32 { Int32(Parameters.trees.scarceTrees) }

    /// The distance in tiles within which a stock trip looks for forest:
    /// `Parameters.trees.treeStockTiles`, or `Parameters.trees.scarceTreeTiles` for a
    /// tank with fewer than `Parameters.trees.scarceTrees`.
    var treeStockReach: Float {
        stocks.trees < scarceTrees ? max(Parameters.trees.treeStockTiles, Parameters.trees.scarceTreeTiles) : Parameters.trees.treeStockTiles
    }

    /// Starts a short trip for trees when the stock is on and the tank has
    /// fewer than `treeStockTarget`. The trip goes only to safe forest within
    /// `treeStockReach` tiles, and only while
    /// `isReadyForTreeStockTrip` is true. Throws when no trip starts.
    func startTreeStockTrip() throws(GoalSkip) {
        guard Parameters.trees.treeStock > 0, Parameters.trees.treeStockTiles > 0 else { throw .off }
        guard stocks.trees < treeStockTarget else { throw GoalSkip("the tank has enough trees") }
        guard tickCount >= treeSupply.stockBlockedUntil, !treeSupply.tripPause.isActive(at: tankTile, now: tickCount) else {
            throw GoalSkip("a trip for trees failed a short time ago")
        }
        guard isReadyForTreeStockTrip() else {
            throw GoalSkip("the tank cannot leave its way for trees now")
        }
        let forests = treeStockForests(near: tankTile, within: treeStockReach)
        // Forest tiles are slow, so a path into forest costs more than its
        // tiles of grass.
        guard startTreeStockTrip(to: forests, maxCost: treeStockReach * 2,
                                 wantedTrees: treeStockTarget)
        else {
            treeSupply.stockBlockedUntil = tickCount + treeStockRetrySteps
            throw GoalSkip("no safe forest near")
        }
    }

    /// Returns the cost of the cheapest path to one of `forests` that costs
    /// at most `maxCost` and passes no hostile pillbox, and that forest, or
    /// nil. It does not change the path of the brain.
    func cheapestTreeStockPath(to forests: [TilePos], maxCost: Float) -> (forest: TilePos, cost: Float)? {
        forests.compactMap { forest -> (forest: TilePos, cost: Float)? in
            guard let path = pathfinder.findPath(from: tankTile, to: forest), path.totalCost <= maxCost,
                  path.waypoints.allSatisfy({ world.pillsThreatening($0).isEmpty }) else { return nil }
            return (forest, path.totalCost)
        }.min { $0.cost < $1.cost }
    }
}
