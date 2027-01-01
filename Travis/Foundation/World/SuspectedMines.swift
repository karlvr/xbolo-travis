//
//  SuspectedMines.swift
//  Travis
//
//  Works out where enemy builders lay mines that the game hides.
//

import Foundation
import BoloKit

/// The tiles where an enemy builder probably laid a mine. The game hides the
/// mines of other players, but the player sees the builder: it stands on a tile
/// for the time of a job, and the tile looks the same afterwards.
struct SuspectedMines {
    /// The ticks for which a builder stands still on the tile of a finished job.
    private static let jobTicks = BuilderForecast.workTicks - 4
    /// The greatest distance in tiles from the middle of a tile at which a builder
    /// does a job there.
    private static let centreDistance: Float = 0.1
    /// The ticks after a shot at a tile after which a mine there has gone off.
    private static let shotTicks = 60

    /// The suspected mines, with the kind of ground that each tile had.
    private(set) var tiles: [TilePos: GSTileType] = [:]
    /// The ground near each walking builder before it does a job, by player.
    private var before: [Int: [TilePos: GSTileType]] = [:]
    /// The tick of the last shot at a suspected mine, by tile.
    private var shots: [TilePos: Int] = [:]

    /// Returns what `tile` probably is: the mined kind of `kind` when a mine is
    /// suspected there, or else `kind`.
    func kind(of tile: TilePos, seenAs kind: GSTileType) -> GSTileType {
        guard !tiles.isEmpty, tiles[tile] != nil else { return kind }
        return Self.mined(kind) ?? kind
    }

    /// Updates the suspected mines. Returns the new ones.
    /// - Parameter seen: Returns the kind of a tile as the map shows it.
    /// - Parameter driven: The tile that the tank drives on, or nil in a boat.
    mutating func update(builders: [EnemyBuilder], seen: (TilePos) -> GSTileType, driven: TilePos?, at tick: Int) -> [TilePos] {
        // A tile that changed shows that the mine went off, or that there is other
        // work on it. A tile that the tank drives on has no mine any more.
        tiles = tiles.filter { tile, kind in
            tile != driven && seen(tile) == kind && !(shots[tile].map { tick - $0 > Self.shotTicks } ?? false)
        }
        shots = shots.filter { tiles[$0.key] != nil }
        var found: [TilePos] = []
        for builder in builders where !builder.isParachute {
            let tile = tilePosFromVec2f(builder.position)
            let isAtWork = distance(builder.position, tile.vec2f) < Self.centreDistance
            if !isAtWork {
                // Keep the ground as it was before the job.
                for dy in -1...1 {
                    for dx in -1...1 {
                        let near = TilePos(x: tile.x + dx, y: tile.y + dy)
                        before[builder.player, default: [:]][near] = seen(near)
                    }
                }
            } else if let still = builder.stillTicks, still >= Self.jobTicks, tiles[tile] == nil, tile != driven,
                      let kind = before[builder.player]?[tile], kind == seen(tile), Self.mined(kind) != nil {
                tiles[tile] = kind
                found.append(tile)
            }
        }
        let out = Set(builders.map(\.player))
        before = before.filter { out.contains($0.key) }
        return found
    }

    /// Notes a shot of the tank at `tile`. When the tile looks the same after it,
    /// there is no mine.
    mutating func noteShot(at tile: TilePos, tick: Int) {
        if tiles[tile] != nil, shots[tile] == nil { shots[tile] = tick }
    }

    /// Returns the kind of a tile of `kind` with a mine on it, or nil when a
    /// builder cannot lay a mine there.
    private static func mined(_ kind: GSTileType) -> GSTileType? {
        switch kind {
        case .swampTile: return .minedSwampTile
        case .craterTile: return .minedCraterTile
        case .roadTile: return .minedRoadTile
        case .forestTile: return .minedForestTile
        case .rubbleTile: return .minedRubbleTile
        case .grassTile: return .minedGrassTile
        default: return nil
        }
    }
}
