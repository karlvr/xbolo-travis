//
//  AttackWatch.swift
//  Standard Autopilot
//
//  Notes the walls and roads that other players build near friendly pillboxes.
//

import Foundation

/// Notes signs that an enemy prepares an attack on a friendly pillbox: new
/// walls and roads near the pillbox that the player's own builder did not
/// build. An attacker builds walls to stop the shells of a pillbox, and
/// roads to drive in and out of its range fast.
///
/// Call `update` once for each game state, and `noteOwnWork` for each tile
/// that the player's own builder is sent to. `pressure(on:)` gives the
/// weight of the recent signs near a pillbox.
struct AttackWatch {
    /// A wall or road that appeared near a friendly pillbox.
    struct Sign {
        let pill: Int
        let tile: TilePos
        let isWall: Bool
        let tick: Int
    }

    /// The distance in tiles from a pillbox within which a new wall or road
    /// counts as a sign: a tank fires at a pillbox from up to 7 tiles.
    static let reach: Float = 8.5
    /// The steps for which a sign counts: 2 minutes.
    static let memory = 6000
    /// The steps for which a tile that the own builder was sent to does not
    /// count: 30 seconds.
    static let ownWorkMemory = 1500
    /// The weight of a wall and of a road in `pressure(on:)`.
    static let wallWeight: Float = 2
    static let roadWeight: Float = 1

    /// The recent signs, oldest first.
    private(set) var signs: [Sign] = []
    /// The tiles near friendly pillboxes at the last update, and whether each
    /// was a wall or a road.
    private var known: [TilePos: GSTileType] = [:]
    /// The tiles that the own builder was sent to, with the step.
    private var ownWork: [TilePos: Int] = [:]

    /// Records that the own builder was sent to `tile` at `tick`.
    mutating func noteOwnWork(at tile: TilePos, tick: Int) {
        ownWork[tile] = tick
    }

    /// Compares the tiles near the live friendly pillboxes with the last
    /// update and records each new wall or road that the own builder did not
    /// build. A tile seen for the first time does not count.
    mutating func update(world: WorldModel, tick: Int) {
        signs.removeAll { tick - $0.tick > Self.memory }
        ownWork = ownWork.filter { tick - $0.value <= Self.ownWorkMemory }
        var seen: [TilePos: GSTileType] = [:]
        let r = Int(Self.reach.rounded(.up))
        for pill in world.pills where pill.ownership == .friendly && pill.armorLevel > 0 {
            for dy in -r...r {
                for dx in -r...r {
                    let tile = TilePos(x: pill.pos.x + dx, y: pill.pos.y + dy)
                    guard tile.floatDistance(to: pill.pos) <= Self.reach, seen[tile] == nil else { continue }
                    let now = world.tile(at: tile)
                    seen[tile] = now
                    guard let before = known[tile], before != now else { continue }
                    let isWall = now == .wallTile && before != .damagedWallTile
                    let isRoad = now == .roadTile
                    guard isWall || isRoad, !isOwnWork(near: tile) else { continue }
                    signs.append(Sign(pill: pill.number, tile: tile, isWall: isWall, tick: tick))
                }
            }
        }
        known = seen
    }

    /// Returns the weight of the recent signs near the pillbox `pill`.
    func pressure(on pill: Int) -> Float {
        signs.filter { $0.pill == pill }.reduce(0) { $0 + ($1.isWall ? Self.wallWeight : Self.roadWeight) }
    }

    /// Returns the step of the latest sign near the pillbox `pill`, or nil.
    func lastSign(on pill: Int) -> Int? {
        signs.last { $0.pill == pill }?.tick
    }

    /// Returns true when the own builder was sent to `tile` or a tile next
    /// to it lately.
    private func isOwnWork(near tile: TilePos) -> Bool {
        ownWork.keys.contains { abs($0.x - tile.x) <= 1 && abs($0.y - tile.y) <= 1 }
    }
}
