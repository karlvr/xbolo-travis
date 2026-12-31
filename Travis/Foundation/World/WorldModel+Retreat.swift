//
//  WorldModel+Retreat.swift
//  Travis
//
//  The ground behind a firing spot, for the way out.
//

import Foundation
import BoloKit

extension WorldModel {

    /// Returns true when the 2 tiles behind `spot`, on the side away from
    /// `source`, are passable land. A hit from `source` pushes a tank back
    /// that way, and water there drowns a tank without a boat.
    func hasRoomBehind(_ spot: TilePos, awayFrom source: TilePos) -> Bool {
        let behind = tilesBehindSpot(spot, awayFrom: source)
        return !behind.isEmpty && behind.allSatisfy { isRoomBehind($0) }
    }

    /// Returns true when the 2 tiles behind `spot`, on the side away from
    /// `source`, are passable land or river. The builder can lay road on
    /// the river tiles, which `riverTilesBehind(_:awayFrom:)` gives.
    func hasRoomBehindWithRoads(_ spot: TilePos, awayFrom source: TilePos) -> Bool {
        let behind = tilesBehindSpot(spot, awayFrom: source)
        return !behind.isEmpty && behind.allSatisfy { isRoomBehind($0) || tile(at: $0) == .riverTile }
    }

    /// Returns the river tiles of the 2 tiles behind `spot`, on the side
    /// away from `source`.
    func riverTilesBehind(_ spot: TilePos, awayFrom source: TilePos) -> [TilePos] {
        tilesBehindSpot(spot, awayFrom: source).filter { tile(at: $0) == .riverTile }
    }

    /// Returns the slow and river tiles of the way out from `spot`, away from
    /// `source`, up to `retreatRoads` tiles behind it, nearest first: on the
    /// line from `source` through `spot`, where the shells of a pillbox at
    /// `source` push the tank, and on the dodge headings `dodgeAngle` to each
    /// side of it. A road on them lets the tank leave fast.
    func retreatTiles(from spot: TilePos, awayFrom source: TilePos) -> [TilePos] {
        let reach = TakeParameters.active.retreatRoads
        let length = spot.floatDistance(to: source)
        guard reach > 0, length > 0 else { return [] }
        let away = atan2f(Float(spot.y - source.y), Float(spot.x - source.x))
        let side = TakeParameters.active.dodgeAngle * Float.pi / 180
        var tiles: [TilePos] = []
        for step in stride(from: Float(1), through: reach, by: 1) {
            for angle in [away, away + side, away - side] {
                let pos = tilePosFromVec2f(Vec2f(x: spot.vec2f.x + cosf(angle) * step, y: spot.vec2f.y + sinf(angle) * step))
                guard pos != spot, !tiles.contains(pos),
                      isSlowRoadSite(pos) || tile(at: pos) == .riverTile else { continue }
                tiles.append(pos)
            }
        }
        return tiles
    }

    /// Returns the tiles 1 and 2 tiles behind `spot`, on the line away from
    /// `source`, or none when `spot` is `source`.
    func tilesBehindSpot(_ spot: TilePos, awayFrom source: TilePos) -> [TilePos] {
        let length = spot.floatDistance(to: source)
        guard length > 0 else { return [] }
        let ux = Float(spot.x - source.x) / length
        let uy = Float(spot.y - source.y) / length
        return [Float(1), 2].map { tilePosFromVec2f(Vec2f(x: spot.vec2f.x + ux * $0, y: spot.vec2f.y + uy * $0)) }
    }

    /// Returns true when the tank can back onto `pos` without a road first.
    private func isRoomBehind(_ pos: TilePos) -> Bool {
        tile(at: pos) != .unknownTile && !isWaterTile(at: pos) && movementCost(at: pos) != nil
    }
}
