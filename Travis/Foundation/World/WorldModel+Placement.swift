//
//  WorldModel+Placement.swift
//  Travis
//
//  The places for the pillboxes of the player.
//

import Foundation
import BoloKit

extension WorldModel {

    /// Returns the tile next to `base` where the builder puts a carried
    /// pillbox down, with the work that the tile needs first, or nil when
    /// `base` already has `maxPills` friendly pillboxes within 4 tiles or no
    /// tile fits. The tile is 2 to 3 tiles from the base, or next to it when
    /// no tile 2 to 3 tiles away fits (`pillDistances`). A tile that takes a
    /// pillbox as it is comes first, then a road, then forest, river and
    /// wall, which need work first (`PillSpot.Preparation`). Within one
    /// kind, the tile as far as possible from the other friendly pillboxes
    /// is the best, so that the pillboxes cover the base from different
    /// sides. A tile next to another friendly pillbox comes last of all: an
    /// enemy tank behind one pillbox could shoot the other. A pillbox stops tanks, so a tile does not count when the
    /// pillbox on it would close the way between `base` and the rest of the
    /// map (`pillKeepsWayOpen`). Give the tiles that no pillbox may use in
    /// `excluding`, the kinds of work that are possible now in `allowing`,
    /// and a cost of each tile in `cost`, which counts against its score. A
    /// tile counts only when `isAllowed` returns true for it.
    func pillPlacementSpot(around base: BaseInfo, maxPills: Int, excluding: Set<TilePos> = [],
                           allowing: Set<PillSpot.Preparation> = [.ready, .road],
                           isAllowed: (TilePos) -> Bool = { _ in true },
                           cost: (TilePos) -> Float = { _ in 0 }) -> PillSpot? {
        let friendly = pills.filter { $0.ownership == .friendly && $0.pos.floatDistance(to: base.pos) <= 4 }
        guard friendly.count < maxPills else { return nil }
        for distances in Self.pillDistances {
            var candidates: [(spot: PillSpot, score: Float, touches: Bool)] = []
            for dy in -3...3 {
                for dx in -3...3 {
                    let tile = TilePos(x: base.pos.x + dx, y: base.pos.y + dy)
                    let d = tile.floatDistance(to: base.pos)
                    guard distances.contains(d), let preparation = pillPreparation(at: tile),
                          allowing.contains(preparation), !excluding.contains(tile), isAllowed(tile),
                          builderCanWalk(from: base.pos.vec2f, to: tile),
                          preparation != .shootWall || shellPathIsClear(from: base.pos.vec2f, to: tile) else { continue }
                    let nearest = friendly.map { $0.pos.floatDistance(to: tile) }.min() ?? 10
                    candidates.append((PillSpot(tile: tile, preparation: preparation), nearest - d * 0.1 - cost(tile),
                                       nearest <= 1.5))
                }
            }
            // Equal scores keep the order of the search.
            let ordered = candidates.enumerated().sorted { a, b in
                if a.element.touches != b.element.touches { return !a.element.touches }
                if a.element.spot.preparation != b.element.spot.preparation {
                    return a.element.spot.preparation < b.element.spot.preparation
                }
                if a.element.score != b.element.score { return a.element.score > b.element.score }
                return a.offset < b.offset
            }
            if let best = ordered.first(where: { pillKeepsWayOpen(at: $0.element.spot.tile, around: base.pos) }) {
                return best.element.spot
            }
        }
        return nil
    }

    /// Returns the work that `pos` needs before the builder can put a
    /// pillbox on it, or nil when `pos` cannot take a pillbox at all: sea,
    /// a base, a pillbox or a mined tile. A mine kills the builder.
    func pillPreparation(at pos: TilePos) -> PillSpot.Preparation? {
        guard base(at: pos) == nil else { return nil }
        switch tile(at: pos) {
        case .grassTile, .swampTile, .craterTile, .rubbleTile:
            return PillSpot.Preparation.ready
        case .roadTile:
            return .road
        case .forestTile:
            return .cutForest
        case .riverTile:
            return .buildBridge
        case .wallTile, .damagedWallTile:
            return .shootWall
        default:
            return nil
        }
    }

    /// Returns true when a tank on foot can walk from `anchor` to a tile at
    /// least `wayOutDistance` tiles away although a pillbox stands on
    /// `spot`, or when it could not walk there before either. Live pillboxes
    /// stop the tank as well. The tank does not walk on river, sea or walls.
    func pillKeepsWayOpen(at spot: TilePos, around anchor: TilePos) -> Bool {
        let blocked = Set(pills.filter { $0.armorLevel > 0 }.map { $0.pos }).subtracting([anchor])
        return canWalkOut(from: anchor, blocked: blocked.union([spot])) || !canWalkOut(from: anchor, blocked: blocked)
    }

    /// Returns true when a pillbox on `spot` would cut a passage: two of the
    /// open tiles next to it no longer connect within `passageRadius` tiles
    /// of it. A pillbox in a corridor of a maze shuts the corridor for the
    /// tank too.
    func pillBlocksPassage(at spot: TilePos, opened: Set<TilePos> = []) -> Bool {
        let blocked = Set(pills.filter { $0.armorLevel > 0 }.map { $0.pos }).union([spot])
        func canWalkOn(_ pos: TilePos) -> Bool { opened.contains(pos) || self.canWalkOn(pos) }
        let open = [(1, 0), (-1, 0), (0, 1), (0, -1)].map { TilePos(x: spot.x + $0.0, y: spot.y + $0.1) }
            .filter { !blocked.contains($0) && canWalkOn($0) }
        guard let first = open.first, open.count > 1 else { return false }
        var seen: Set<TilePos> = [first]
        var queue = [first]
        var next = 0
        while next < queue.count {
            let pos = queue[next]
            next += 1
            for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let neighbour = TilePos(x: pos.x + dx, y: pos.y + dy)
                guard !seen.contains(neighbour), !blocked.contains(neighbour), canWalkOn(neighbour),
                      neighbour.floatDistance(to: spot) <= Self.passageRadius else { continue }
                seen.insert(neighbour)
                queue.append(neighbour)
            }
        }
        return open.contains { !seen.contains($0) }
    }

    /// Returns the fewest walls next to `spot`, at most `most`, that the tank
    /// must shoot to rubble so that a pillbox on `spot` does not cut a
    /// passage. Returns an empty list when the pillbox does not cut one, and
    /// nil when shooting `most` walls is not enough.
    func passageOpenings(at spot: TilePos, most: Int) -> [TilePos]? {
        guard pillBlocksPassage(at: spot) else { return [] }
        let walls = [(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)]
            .map { TilePos(x: spot.x + $0.0, y: spot.y + $0.1) }
            .filter { isWall(at: $0) }
        if most >= 1, let wall = walls.first(where: { !pillBlocksPassage(at: spot, opened: [$0]) }) { return [wall] }
        if most >= 2 {
            for (i, a) in walls.enumerated() {
                for b in walls[(i + 1)...] where !pillBlocksPassage(at: spot, opened: [a, b]) { return [a, b] }
            }
        }
        return nil
    }

    /// Returns true when a tank on foot can walk from `anchor` to a tile at
    /// least `wayOutDistance` tiles away, without it crossing the tiles in
    /// `blocked`.
    private func canWalkOut(from anchor: TilePos, blocked: Set<TilePos>) -> Bool {
        var seen: Set<TilePos> = [anchor]
        var queue = [anchor]
        var next = 0
        while next < queue.count {
            let pos = queue[next]
            next += 1
            if pos.floatDistance(to: anchor) >= Self.wayOutDistance { return true }
            for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let neighbour = TilePos(x: pos.x + dx, y: pos.y + dy)
                guard !seen.contains(neighbour), !blocked.contains(neighbour), canWalkOn(neighbour) else { continue }
                seen.insert(neighbour)
                queue.append(neighbour)
            }
        }
        return false
    }

    /// Returns true when a tank on foot can drive onto `pos`: any land that
    /// is not a wall, and not river.
    func canWalkOn(_ pos: TilePos) -> Bool {
        if tile(at: pos) == .riverTile || tile(at: pos) == .boatTile { return false }
        if case .impassable = terrainClass(at: pos) { return false }
        return true
    }
}
