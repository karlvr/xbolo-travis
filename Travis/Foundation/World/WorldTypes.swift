//
//  WorldTypes.swift
//  Travis
//
//  The things on the map: tiles, bases, pillboxes, tanks and builders.
//

import Foundation
import BoloKit

// MARK: - Tile Position

struct TilePos: Equatable, Hashable {
    let x: Int
    let y: Int

    var vec2f: Vec2f {
        return Vec2f(x: Float(x) + 0.5, y: Float(y) + 0.5)
    }

    func distance(to other: TilePos) -> Int {
        return abs(x - other.x) + abs(y - other.y)
    }

    func floatDistance(to other: TilePos) -> Float {
        let dx = Float(x - other.x)
        let dy = Float(y - other.y)
        return sqrtf(dx * dx + dy * dy)
    }
}

func tilePosFromVec2f(_ v: Vec2f) -> TilePos {
    return TilePos(x: Int(v.x), y: Int(v.y))
}

// MARK: - Base Info

struct BaseInfo {
    enum Ownership {
        case friendly
        case hostile
        case neutral
    }

    /// The number of the base in the game.
    let number: Int
    let pos: TilePos
    let ownership: Ownership
}

// MARK: - Pill Info

struct PillInfo {
    /// A neutral pillbox fires at every tank, so it is hostile.
    enum Ownership {
        case friendly
        case hostile
    }

    /// The number of the pillbox in the game.
    let number: Int
    let pos: TilePos
    let ownership: Ownership
    /// The armour as the player last saw it, 0 (dead) to 15.
    let armorLevel: Int
    /// The number of the player who owns the pillbox, or -1 when it is
    /// neutral.
    let owner: Int
}

// MARK: - Pill Spot

/// A tile where the builder can put a carried pillbox, and the work that
/// the tile needs first. The game takes a pillbox on every tile but sea, a
/// base or a mine, after at most one step.
struct PillSpot: Equatable {
    /// The work that must come before the pillbox, in the order of the
    /// effort that it takes.
    enum Preparation: Int, Comparable {
        /// A tile of swamp, crater, rubble or grass takes a pillbox as it is.
        case ready
        /// A road takes a pillbox as it is, but the pillbox then stops the
        /// tanks that drive on the road.
        case road
        /// The builder cuts forest to grass, and gets trees.
        case cutForest
        /// The builder builds a road on river, a bridge.
        case buildBridge
        /// The tank shoots a wall to rubble. The game does not let the
        /// builder put a pillbox on a damaged wall, so the wall must fall.
        case shootWall

        static func < (lhs: Preparation, rhs: Preparation) -> Bool {
            return lhs.rawValue < rhs.rawValue
        }
    }

    let tile: TilePos
    let preparation: Preparation
    /// The walls next to `tile` that the tank shoots first, so that the
    /// pillbox does not cut a passage.
    var openings: [TilePos] = []
}

// MARK: - Enemy Tank

/// A tank of a player who is not an ally, as the player sees it now.
struct EnemyTank {
    /// The number of the player.
    let player: Int
    let position: Vec2f
    /// The velocity in tiles per second, from the motion of the tank over the
    /// last ticks, or from its heading and speed while the tank is new in
    /// sight.
    let velocity: Vec2f
    /// The turn rate in radians per second, positive when the heading angle
    /// grows, or 0 while the tank is new in sight.
    let turnRate: Float
    /// True when forest hides the tank, and its builder showed the place.
    var isHidden = false
}

// MARK: - Enemy Builder

/// A builder of a player who is not an ally, out of its tank, as the player
/// sees it now.
struct EnemyBuilder {
    /// The number of the player.
    let player: Int
    let position: Vec2f
    /// The velocity in tiles per second, from the motion of the builder over
    /// the last ticks. It is zero while the builder stands still or is new in
    /// sight.
    let velocity: Vec2f
    /// The ticks for which the builder has stood still, or nil while it
    /// walks. A builder works on a tile while it stands still.
    let stillTicks: Int?
    /// True when the builder comes down by parachute. A shell does not kill a
    /// builder in the air.
    let isParachute: Bool
}

// MARK: - Unknown Tile Counter

/// Counts the tiles that the player has not seen, and the land tiles that the
/// player knows, in square boxes, in constant time for each box. Make one
/// from the world model when the map may have changed.
struct UnknownTileCounter {
    private let unknownSums: [Int32]
    private let landSums: [Int32]
    private let size: Int

    init(tiles: UnsafeMutablePointer<GSTileType>?, size: Int) {
        self.size = size
        var unknown = [Int32](repeating: 0, count: (size + 1) * (size + 1))
        var land = [Int32](repeating: 0, count: (size + 1) * (size + 1))
        if let tiles = tiles {
            for y in 0..<size {
                var unknownRow: Int32 = 0
                var landRow: Int32 = 0
                for x in 0..<size {
                    let t = tiles[y * size + x]
                    if t == .unknownTile {
                        unknownRow += 1
                    } else if t != .seaTile && t != .minedSeaTile && t != .riverTile && t != .boatTile {
                        landRow += 1
                    }
                    unknown[(y + 1) * (size + 1) + x + 1] = unknown[y * (size + 1) + x + 1] + unknownRow
                    land[(y + 1) * (size + 1) + x + 1] = land[y * (size + 1) + x + 1] + landRow
                }
            }
        }
        unknownSums = unknown
        landSums = land
    }

    /// Returns the number of unknown tiles within `radius` tiles of `pos`, in
    /// a square.
    func unknown(around pos: TilePos, radius: Int) -> Int {
        return sum(unknownSums, around: pos, radius: radius)
    }

    /// Returns the number of known land tiles within `radius` tiles of `pos`,
    /// in a square.
    func knownLand(around pos: TilePos, radius: Int) -> Int {
        return sum(landSums, around: pos, radius: radius)
    }

    private func sum(_ sums: [Int32], around pos: TilePos, radius: Int) -> Int {
        let x0 = max(0, pos.x - radius), y0 = max(0, pos.y - radius)
        let x1 = min(size, pos.x + radius + 1), y1 = min(size, pos.y + radius + 1)
        guard x0 < x1, y0 < y1 else { return 0 }
        let w = size + 1
        return Int(sums[y1 * w + x1] - sums[y0 * w + x1] - sums[y1 * w + x0] + sums[y0 * w + x0])
    }
}

// MARK: - Terrain Classification

enum TerrainClass {
    case passable(cost: Float)   // Can drive through, with movement cost
    case impassable              // Walls, deep water
    case unknown                 // Fog of war
}
