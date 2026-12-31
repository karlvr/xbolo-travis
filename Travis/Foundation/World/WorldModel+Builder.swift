//
//  WorldModel+Builder.swift
//  Travis
//
//  The walks and the work of builders, and the places for boats.
//

import Foundation
import BoloKit

extension WorldModel {

    /// Returns true when the builder can walk in a straight line from `from`
    /// to `target`. Walls, river, sea, live pillboxes and hostile bases stop
    /// the builder on the way. This follows buildercollision() in client.c.
    func builderCanWalk(from: Vec2f, to target: TilePos) -> Bool {
        let end = target.vec2f
        let steps = max(Int(distance(from, end) / 0.1), 1)
        for i in 0...steps {
            let t = Float(i) / Float(steps)
            let pos = tilePosFromVec2f(Vec2f(x: from.x + (end.x - from.x) * t, y: from.y + (end.y - from.y) * t))
            if pos == target { return true }
            switch tile(at: pos) {
            case .wallTile, .damagedWallTile, .riverTile, .seaTile, .minedSeaTile, .hostileBaseTile:
                return false
            case .friendlyPill00Tile, .hostilePill00Tile:
                continue
            default:
                if stopsLandShell(tile(at: pos)) && tile(at: pos) != .forestTile && tile(at: pos) != .minedForestTile
                    && tile(at: pos) != .boatTile {
                    return false
                }
            }
        }
        return true
    }

    /// Returns the speed in tiles per second at which a builder walks on
    /// `pos`. Unlike a tank, a builder walks as fast on grass as on road. It
    /// walks at 0.46 of that speed in forest and at a quarter of it on swamp,
    /// craters and rubble.
    func builderSpeed(on pos: TilePos) -> Float {
        switch tile(at: pos) {
        case .forestTile, .minedForestTile:
            return BuilderForecast.walkSpeed * 0.46
        case .swampTile, .minedSwampTile, .craterTile, .minedCraterTile, .rubbleTile, .minedRubbleTile:
            return BuilderForecast.walkSpeed * 0.25
        default:
            return BuilderForecast.walkSpeed
        }
    }

    /// Returns the seconds that the tank saves each time it crosses `pos` on
    /// foot after the builder works on the tile with `BUILDERROAD`, or nil
    /// when the builder cannot build a road there. On forest the builder gets
    /// trees, and the tile becomes grass. A river also takes shells and mines
    /// from a tank that crosses it on foot, so a bridge counts double.
    func roadSaving(at pos: TilePos) -> Float? {
        let roadTime = 1 / kRoadMaxSpeed
        switch tile(at: pos) {
        case .riverTile:
            return 2 * (1 / kRubbleMaxSpeed - roadTime)
        case .swampTile, .craterTile, .rubbleTile:
            return 1 / kRubbleMaxSpeed - roadTime
        case .forestTile:
            return 1 / kForestMaxSpeed - 1 / kGrassMaxSpeed
        case .grassTile:
            return 1 / kGrassMaxSpeed - roadTime
        default:
            return nil
        }
    }

    /// Returns the river tile nearest to `near` on which the builder can
    /// build a boat that reaches the sea, and the land tile next to it where
    /// the tank waits, or nil when there is none. The river must connect to
    /// the sea by water, and the builder must reach it from the land tile.
    /// River tiles in `excluding` do not count.
    func boatBuildSite(near: TilePos, excluding: Set<TilePos> = []) -> (river: TilePos, stand: TilePos)? {
        guard let tiles = tiles else { return nil }
        var best: (river: TilePos, stand: TilePos)?
        var bestDistance = Float.greatestFiniteMagnitude
        var reachesSea: [TilePos: Bool] = [:]
        for y in 0..<height {
            for x in 0..<width where tiles[y * width + x] == .riverTile {
                let river = TilePos(x: x, y: y)
                let d = river.floatDistance(to: near)
                guard d < bestDistance, !excluding.contains(river) else { continue }
                let land = [TilePos(x: x - 1, y: y), TilePos(x: x + 1, y: y), TilePos(x: x, y: y - 1), TilePos(x: x, y: y + 1)]
                    .first { !isWaterTile(at: $0) && movementCost(at: $0, inBoat: false) != nil }
                guard let stand = land, waterReachesSea(from: river, memo: &reachesSea) else { continue }
                best = (river, stand)
                bestDistance = d
            }
        }
        return best
    }

    /// Returns true when water connects `start` to deep sea, within 4000
    /// tiles of search. `memo` keeps the answers of earlier searches.
    private func waterReachesSea(from start: TilePos, memo: inout [TilePos: Bool]) -> Bool {
        if let known = memo[start] { return known }
        var queue = [start]
        var seen: Set<TilePos> = [start]
        var head = 0
        var found = false
        while head < queue.count && head < 4000 {
            let current = queue[head]
            head += 1
            if isDeepWater(at: current) { found = true; break }
            for next in [TilePos(x: current.x - 1, y: current.y), TilePos(x: current.x + 1, y: current.y),
                         TilePos(x: current.x, y: current.y - 1), TilePos(x: current.x, y: current.y + 1)]
                where !seen.contains(next) && isWaterTile(at: next) {
                seen.insert(next)
                queue.append(next)
            }
        }
        for tile in seen where tile == start || !isDeepWater(at: tile) {
            memo[tile] = found
        }
        return found
    }

    /// Returns the boat tiles that the player knows.
    func boatTiles() -> [TilePos] {
        guard let tiles = tiles else { return [] }
        var boats: [TilePos] = []
        for y in 0..<height {
            for x in 0..<width where tiles[y * width + x] == .boatTile {
                boats.append(TilePos(x: x, y: y))
            }
        }
        return boats
    }
}
