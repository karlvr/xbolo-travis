//
//  WorldModel+Shells.swift
//  Travis
//
//  The flight of shells: what stops them, and where to fire from.
//

import Foundation
import BoloKit

extension WorldModel {

    /// Returns true when a shell that a tank on land fires from `from` reaches
    /// the tile `target` before it hits something. Walls, forest, boats, live
    /// pillboxes and hostile bases stop such a shell. This follows
    /// shellcollisiontest() in client.c. With `throughForest`, forest on the
    /// way does not count: use it for shots that cut the forest first.
    func shellPathIsClear(from: Vec2f, to target: TilePos, throughForest: Bool = false) -> Bool {
        let end = target.vec2f
        let length = distance(from, end)
        let steps = Int(length / 0.1)
        var last = TilePos(x: -1, y: -1)
        for i in 0..<max(steps, 1) {
            let t = Float(i) / Float(max(steps, 1))
            let pos = tilePosFromVec2f(Vec2f(x: from.x + (end.x - from.x) * t, y: from.y + (end.y - from.y) * t))
            if pos == target { return true }
            if pos == last { continue }
            last = pos
            let tile = tile(at: pos)
            if throughForest, tile == .forestTile || tile == .minedForestTile { continue }
            if stopsLandShell(tile) { return false }
        }
        return true
    }

    /// Returns true when a shell from a tank on land explodes on `tile`.
    func stopsLandShell(_ tile: GSTileType) -> Bool {
        switch tile {
        case .wallTile, .damagedWallTile, .forestTile, .minedForestTile, .boatTile, .hostileBaseTile:
            return true
        case .friendlyPill00Tile, .hostilePill00Tile:
            return false
        default:
            let raw = tile.rawValue
            return (raw > GSTileType.friendlyPill00Tile.rawValue && raw <= GSTileType.friendlyPill15Tile.rawValue)
                || (raw > GSTileType.hostilePill00Tile.rawValue && raw <= GSTileType.hostilePill15Tile.rawValue)
        }
    }

    /// Returns the land tile from which a tank coming from `near` can shoot
    /// `pill`: between `minDistance` and `maxDistance` tiles from it, with a
    /// clear line of fire, with no other pillbox that fires at the tile, and
    /// with room behind it. Of these, it is the tile nearest to the point at
    /// `maxDistance` on the side of the pillbox that faces `near`, so that the
    /// tank does not drive past the pillbox. Only tiles that `accepts` passes
    /// count. Returns nil when there is none.
    func firingSpot(at pill: PillInfo, near: TilePos, minDistance: Float, maxDistance: Float,
                    accepts: (TilePos) -> Bool = { _ in true }) -> TilePos? {
        let toNear = near.floatDistance(to: pill.pos)
        guard toNear > 0 else { return nil }
        let ideal = Vec2f(x: pill.pos.vec2f.x + Float(near.x - pill.pos.x) / toNear * maxDistance,
                          y: pill.pos.vec2f.y + Float(near.y - pill.pos.y) / toNear * maxDistance)
        var best: TilePos?
        var bestScore = Float.greatestFiniteMagnitude
        let reach = Int(maxDistance.rounded(.up))
        for dy in -reach...reach {
            for dx in -reach...reach {
                let spot = TilePos(x: pill.pos.x + dx, y: pill.pos.y + dy)
                let d = spot.floatDistance(to: pill.pos)
                guard d >= minDistance && d <= maxDistance else { continue }
                // With `forestSpots`, the builder clears a forest spot first,
                // which costs a little time.
                let forest = isForestTile(at: spot)
                let score = distance(spot.vec2f, ideal) + (forest ? 1.5 : 0)
                    + (tile(at: spot) == .riverTile ? 1.5 : 0)
                guard score < bestScore else { continue }
                // With `riverSpots`, the builder lays road on a river spot
                // next to land first.
                let river = tile(at: spot) == .riverTile && TakeParameters.active.riverSpots > 0
                    && [(0, 1), (1, 0), (0, -1), (-1, 0)].contains { !isWaterTile(at: TilePos(x: spot.x + $0.0, y: spot.y + $0.1)) }
                guard tile(at: spot) != .unknownTile, !isWaterTile(at: spot) || river,
                      !forest || TakeParameters.active.forestSpots > 0,
                      movementCost(at: spot) != nil else { continue }
                // With `roadBehind`, the builder lays road on river tiles
                // behind the spot.
                guard TakeParameters.active.roadBehind > 0 && (!isWaterTile(at: spot) || river)
                        ? hasRoomBehindWithRoads(spot, awayFrom: pill.pos) : hasRoomBehind(spot, awayFrom: pill.pos)
                else { continue }
                guard pillsThreatening(spot).allSatisfy({ $0.number == pill.number }) else { continue }
                guard shellPathIsClear(from: spot.vec2f, to: pill.pos), accepts(spot) else { continue }
                best = spot
                bestScore = score
            }
        }
        return best
    }

    /// Returns the walls 1.5 to 3.6 tiles from `pill` that a tank could fire
    /// from behind at the pillbox: the tile on the line from the pillbox
    /// through the wall, at the edge of the pillbox's range, is open ground.
    /// An attacker builds such walls to take the pillbox.
    func coverWalls(near pill: PillInfo) -> [TilePos] {
        var walls: [TilePos] = []
        for dy in -4...4 {
            for dx in -4...4 {
                let tile = TilePos(x: pill.pos.x + dx, y: pill.pos.y + dy)
                let d = tile.floatDistance(to: pill.pos)
                guard d >= 1.5, d <= 3.6, isWall(at: tile) else { continue }
                let scale = (Self.pillRange - 0.5) / d
                let spot = TilePos(x: pill.pos.x + Int((Float(dx) * scale).rounded()),
                                   y: pill.pos.y + Int((Float(dy) * scale).rounded()))
                if canWalkOn(spot), !isWall(at: spot) { walls.append(tile) }
            }
        }
        return walls
    }
}
