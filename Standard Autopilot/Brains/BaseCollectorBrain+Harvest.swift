//
//  BaseCollectorBrain+Harvest.swift
//  Standard Autopilot
//

import Foundation

/// The choice of the forest that the builder harvests while the tank drives
/// or waits on a base.
///
/// Forest grows back on grass next to other forest: the grass tile with the
/// most forest neighbours grows first. So a cut in the middle of a forest
/// grows back soon, and a cut at its edge or of a lone tile grows back late.
/// With `TakeParameters.baseForestTiles`, the builder keeps the forest near
/// friendly bases alive and takes the edges of the forest near enemy bases.
/// With `TakeParameters.aheadTreeReach`, the builder chooses forest that it
/// can harvest while the tank drives on, by the time that each of them needs.
extension BaseCollectorBrain {
    /// The seconds that the builder works on a tile.
    var builderWorkSeconds: Float { 0.4 }
    /// The tiles of the path ahead that the timed harvest compares.
    var aheadTreePathTiles: Int { 12 }
    /// The seconds by which the builder may reach the path after the tank,
    /// before the tank waits. A builder within `builderLeash` tiles keeps the
    /// tank going.
    var aheadTreeSlack: Float { builderLeash / BuilderForecast.walkSpeed }
    /// The forest neighbours that a tile near a friendly base must have
    /// before the builder cuts it.
    var keptForestNeighbours: Int { 5 }

    /// Returns the number of the 8 neighbours of `tile` that are forest.
    func forestNeighbours(of tile: TilePos) -> Int {
        var count = 0
        for dy in -1...1 {
            for dx in -1...1 where dx != 0 || dy != 0 {
                if world.isForestTile(at: TilePos(x: tile.x + dx, y: tile.y + dy)) { count += 1 }
            }
        }
        return count
    }

    /// Returns true when the forest at `tile` lies within
    /// `TakeParameters.baseForestTiles` of a friendly base.
    func isNearFriendlyBase(_ tile: TilePos) -> Bool {
        let tiles = TakeParameters.active.baseForestTiles
        return tiles > 0 && world.friendlyBases.contains { $0.pos.floatDistance(to: tile) <= tiles }
    }

    /// Returns true when the forest at `tile` lies within
    /// `TakeParameters.baseForestTiles` of a hostile base.
    func isNearHostileBase(_ tile: TilePos) -> Bool {
        let tiles = TakeParameters.active.baseForestTiles
        return tiles > 0 && world.bases.contains { $0.ownership == .hostile && $0.pos.floatDistance(to: tile) <= tiles }
    }

    /// Returns true when the builder may cut the forest at `tile`. Near a
    /// friendly base (`TakeParameters.baseForestTiles`), it cuts only a tile
    /// with at least `keptForestNeighbours` forest neighbours, which grows
    /// back soon. Elsewhere it cuts any tile.
    func mayHarvest(_ tile: TilePos) -> Bool {
        !isNearFriendlyBase(tile) || forestNeighbours(of: tile) >= keptForestNeighbours
    }

    /// Returns the rank of the forest at `tile` for a harvest, lower first.
    /// Near a hostile base the builder takes lone tiles and edges first, so
    /// that the forest there grows back late. Elsewhere it takes the tiles
    /// with the most forest neighbours first, so that the forest grows back
    /// soon. Without `TakeParameters.baseForestTiles`, every tile has the
    /// same rank.
    func harvestRank(_ tile: TilePos) -> Int {
        guard TakeParameters.active.baseForestTiles > 0 else { return 0 }
        let neighbours = forestNeighbours(of: tile)
        return isNearHostileBase(tile) ? neighbours - 9 : 8 - neighbours
    }

    /// Returns the forest that the builder harvests while the tank waits on a
    /// friendly base, or nil when there is none: unmined forest within
    /// `builderReach` that the builder may cut (`mayHarvest`), can walk to
    /// and is safe on. The best rank (`harvestRank`) comes first, and then
    /// the nearest.
    func baseHarvestForest(tankTile: TilePos, gameState: GSRobotGameState) -> TilePos? {
        let radius = Int(builderReach)
        var best: (tile: TilePos, rank: Int, distance: Float)?
        for dy in -radius...radius {
            for dx in -radius...radius {
                let spot = TilePos(x: tankTile.x + dx, y: tankTile.y + dy)
                let d = spot.floatDistance(to: tankTile)
                guard d <= builderReach, world.tile(at: spot) == .forestTile, !failedRoads.contains(spot),
                      mayHarvest(spot) else { continue }
                let rank = harvestRank(spot)
                if let current = best, (current.rank, current.distance) <= (rank, d) { continue }
                guard world.builderCanWalk(from: gameState.tankposition, to: spot), builderIsSafe(at: spot) else { continue }
                best = (spot, rank, d)
            }
        }
        return best?.tile
    }

    /// The trees that the builder gets while the tank waits on a friendly
    /// base: all that the tank can carry with `TakeParameters.baseTreeFill`,
    /// else the target of the harvest on the way.
    var baseTreeTarget: Int32 {
        TakeParameters.active.baseTreeFill > 0 ? Int32(kMaxTrees) - 1 : passingTreeTarget
    }

    /// Returns the seconds that the builder needs to walk in a straight line
    /// from `from` to `to`, by the terrain on the way.
    func builderWalkSeconds(from: Vec2f, to: Vec2f) -> Float {
        let length = distance(from, to)
        let steps = max(Int(length / 0.25), 1)
        let step = length / Float(steps)
        var seconds: Float = 0
        for i in 0..<steps {
            let t = (Float(i) + 0.5) / Float(steps)
            let pos = Vec2f(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t)
            seconds += step / world.builderSpeed(on: tilePosFromVec2f(pos))
        }
        return seconds
    }

    /// Returns the forest that the builder harvests while the tank drives,
    /// with `TakeParameters.aheadTreeReach`, or nil when there is none. The
    /// forest lies within that many tiles of the tank, and the builder may
    /// cut it (`mayHarvest`), can walk to it and is safe on it. For each
    /// forest the brain compares two times for each of the next
    /// `aheadTreePathTiles` tiles of the path: the walk of the builder to the
    /// forest, its work and its walk on to the tile, against the drive of the
    /// tank to the tile at top speed. A forest qualifies when the builder
    /// reaches some tile at most `aheadTreeSlack` seconds after the tank.
    /// The builder walks as fast on grass as on road, so it gains on a tank
    /// off road, and it does not gain on a tank on road. The best rank
    /// (`harvestRank`) comes first, and then the least delay.
    func aheadHarvestForest(gameState: GSRobotGameState, tankTile: TilePos) -> (tile: TilePos, spare: Float)? {
        let reach = TakeParameters.active.aheadTreeReach
        guard reach > 0, let waypoints = currentPath?.waypoints, !waypoints.isEmpty else { return nil }
        let here = waypoints.firstIndex(of: tankTile)
            ?? waypoints.indices.min { waypoints[$0].distance(to: tankTile) < waypoints[$1].distance(to: tankTile) }!
        var ahead: [(tile: TilePos, seconds: Float)] = []
        var seconds: Float = 0
        var previous = gameState.tankposition
        for tile in waypoints[min(here + 1, waypoints.count)..<min(here + 1 + aheadTreePathTiles, waypoints.count)] {
            let speed = world.tankSpeed(on: tile)
            guard speed > 0 else { break }
            seconds += distance(previous, tile.vec2f) / speed
            previous = tile.vec2f
            ahead.append((tile, seconds))
        }
        guard !ahead.isEmpty else { return nil }
        let radius = Int(reach.rounded(.up))
        var best: (tile: TilePos, rank: Int, spare: Float)?
        for dy in -radius...radius {
            for dx in -radius...radius {
                let spot = TilePos(x: tankTile.x + dx, y: tankTile.y + dy)
                guard distance(spot.vec2f, gameState.tankposition) <= reach, world.tile(at: spot) == .forestTile,
                      !failedRoads.contains(spot), mayHarvest(spot) else { continue }
                let out = builderWalkSeconds(from: gameState.tankposition, to: spot.vec2f) + builderWorkSeconds
                let spare = ahead.map { $0.seconds + aheadTreeSlack - out - builderWalkSeconds(from: spot.vec2f, to: $0.tile.vec2f) }.max()!
                guard spare >= 0 else { continue }
                let rank = harvestRank(spot)
                if let current = best, (current.rank, -current.spare) <= (rank, -spare) { continue }
                guard world.builderCanWalk(from: gameState.tankposition, to: spot), builderIsSafe(at: spot) else { continue }
                best = (spot, rank, spare)
            }
        }
        return best.map { ($0.tile, $0.spare) }
    }
}
