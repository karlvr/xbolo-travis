//
//  WorldModel+Forest.swift
//  Travis
//
//  The forest: for trees, and to hide in.
//

import Foundation
import BoloKit

extension WorldModel {

    /// Returns the forest tile nearest to `pos` within `radius` tiles, or nil.
    /// The builder gets trees from forest.
    func nearestForest(to pos: TilePos, within radius: Int) -> TilePos? {
        var best: TilePos?
        var bestDistance = Float.greatestFiniteMagnitude
        for dy in -radius...radius {
            for dx in -radius...radius {
                let spot = TilePos(x: pos.x + dx, y: pos.y + dy)
                guard tile(at: spot) == .forestTile, builderCanWalk(from: pos.vec2f, to: spot) else { continue }
                let d = spot.floatDistance(to: pos)
                if d < bestDistance {
                    best = spot
                    bestDistance = d
                }
            }
        }
        return best
    }

    /// Returns the deep forest tile nearest to `pos` within `radius` tiles that
    /// a tank can drive to, and that is at least `clearance` tiles from every
    /// position in `avoiding`, or nil. A tank in deep forest is hidden from
    /// other players that are more than 3 tiles away.
    func nearestHidingTile(to pos: TilePos, within radius: Int, clearance: Float, avoiding: [Vec2f]) -> TilePos? {
        var best: TilePos?
        var bestDistance = Float.greatestFiniteMagnitude
        for dy in -radius...radius {
            for dx in -radius...radius {
                let spot = TilePos(x: pos.x + dx, y: pos.y + dy)
                let d = spot.floatDistance(to: pos)
                guard d < bestDistance, d <= Float(radius), isDeepForest(at: spot), movementCost(at: spot) != nil,
                      !avoiding.contains(where: { distance($0, spot.vec2f) < clearance }) else { continue }
                best = spot
                bestDistance = d
            }
        }
        return best
    }

    /// Returns the forest tiles within `radius` tiles of `pos`, nearest first.
    /// The builder gets trees from forest.
    func forestTiles(near pos: TilePos, within radius: Int) -> [TilePos] {
        var found: [TilePos] = []
        for dy in -radius...radius {
            for dx in -radius...radius {
                let spot = TilePos(x: pos.x + dx, y: pos.y + dy)
                if tile(at: spot) == .forestTile, spot.floatDistance(to: pos) <= Float(radius) {
                    found.append(spot)
                }
            }
        }
        return found.sorted { $0.floatDistance(to: pos) < $1.floatDistance(to: pos) }
    }

    /// Returns a map of the tiles within `radius` tiles of a forest tile, in
    /// the order of `y * kWorldWidth + x`. A path through such a tile lets
    /// the builder get trees.
    func nearForestMap(radius: Int) -> [Bool] {
        var near = [Bool](repeating: false, count: kWorldWidth * kWorldHeight)
        for y in 0..<kWorldHeight {
            for x in 0..<kWorldWidth where tile(at: TilePos(x: x, y: y)) == .forestTile {
                for ny in max(0, y - radius)...min(kWorldHeight - 1, y + radius) {
                    for nx in max(0, x - radius)...min(kWorldWidth - 1, x + radius) {
                        near[ny * kWorldWidth + nx] = true
                    }
                }
            }
        }
        return near
    }

    /// Returns true when `pos` is forest, with or without a mine.
    func isForestTile(at pos: TilePos) -> Bool {
        let t = tile(at: pos)
        return t == .forestTile || t == .minedForestTile
    }

    /// Returns true when forest hides a tank anywhere on `pos` from
    /// pillboxes: the tile and all 8 neighbours are forest. The engine hides
    /// a tank when every tile within 9/16 of a tile of its centre, on each
    /// axis, is forest. Pillbox and base tiles do not count as forest. This is
    /// the version of that rule that holds for each place on the tile.
    func isDeepForest(at pos: TilePos) -> Bool {
        guard isForestTile(at: pos) else { return false }
        for dy in -1...1 {
            for dx in -1...1 {
                if dx == 0 && dy == 0 { continue }
                if !isForestTile(at: TilePos(x: pos.x + dx, y: pos.y + dy)) {
                    return false
                }
            }
        }
        return true
    }
}
