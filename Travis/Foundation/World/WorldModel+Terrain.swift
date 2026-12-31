//
//  WorldModel+Terrain.swift
//  Travis
//
//  The speed and the cost of the ground for a tank.
//

import Foundation
import BoloKit

extension WorldModel {

    /// Classify terrain for pathfinding purposes.
    func terrainClass(at pos: TilePos) -> TerrainClass {
        let t = tile(at: pos)
        return Self.classifyTile(t)
    }

    /// Get the movement cost for pathfinding. Returns nil if impassable.
    /// Accounts for boat status: with a boat, water is cheap but stepping
    /// onto land is penalized (loses the boat). Without a boat, water is
    /// expensive/deadly but boat tiles are attractive (pick up a boat).
    /// `inBoat` gives the boat status to plan for; the default is the tank's.
    func movementCost(at pos: TilePos, inBoat: Bool? = nil) -> Float? {
        if blockedTiles[pos] != nil { return nil }
        let t = tile(at: pos)

        if inBoat ?? hasBoat {
            switch t {
            case .riverTile, .seaTile, .minedSeaTile, .boatTile:
                return 1.0  // Boat speed = road speed (3.125 tiles/sec)
            default:
                break  // Land — penalty applied by pathfinder as transition cost
            }
        } else {
            switch t {
            case .seaTile, .minedSeaTile:
                return nil // Deadly without a boat
            case .riverTile:
                // River without a boat: very slow AND drains 1 shell + 1 mine
                // every 15 ticks (0.3s). Treat as near-impassable so the
                // pathfinder strongly avoids it. A builder that lays road on
                // it makes it a road tile, after a wait.
                return canBridgeRivers ? Self.bridgedRiverCost : 20.0
            case .boatTile:
                // Boat pickup! Make this attractive — slightly cheaper than road
                // to encourage picking up boats when the path goes near water.
                return 0.8
            default:
                break
            }
        }

        switch terrainClass(at: pos) {
        case .passable(let cost):
            // A mine that the player sees costs a tank 15 armour. A tank
            // with shells shoots it first, out of the range of pillboxes,
            // and drives over the crater.
            guard TakeParameters.active.avoidMines > 0, BuilderHazards.isMined(t) else { return cost }
            return cost + (canClearMines && pillsThreatening(pos).isEmpty ? Self.clearedMineCost : Self.minedTileCost)
        case .impassable: return nil
        case .unknown: return 3.0  // Moderate cost — encourage exploration
        }
    }

    /// Extra cost for tiles adjacent to slower or impassable terrain.
    /// The tank has TANKRADIUS=0.375, so its body clips into adjacent tiles.
    /// This keeps the pathfinder away from terrain edges.
    func borderCost(at pos: TilePos, inBoat: Bool? = nil) -> Float {
        let boat = inBoat ?? hasBoat
        let myCost = movementCost(at: pos, inBoat: boat) ?? 0
        if myCost == 0 { return 0 } // Impassable tile, no border cost

        var penalty: Float = 0
        for dy in -1...1 {
            for dx in -1...1 {
                if dx == 0 && dy == 0 { continue }
                let neighbor = TilePos(x: pos.x + dx, y: pos.y + dy)
                if let neighborCost = movementCost(at: neighbor, inBoat: boat) {
                    // On a boat, adjacent land is effectively a wall — losing the
                    // boat is catastrophic. Strong penalty to keep paths away from shore.
                    if boat && isWaterTile(at: pos) && !isWaterTile(at: neighbor) {
                        penalty = max(penalty, 3.0)
                    }
                    // Adjacent tile is slower — add a small fraction of the difference
                    else if neighborCost > myCost {
                        penalty = max(penalty, (neighborCost - myCost) * 0.15)
                    }
                } else if !boat && isDeepWater(at: neighbor) {
                    // Without a boat, deep water drowns the tank, and the
                    // steering can cut a corner over it. Keep paths off the
                    // coast.
                    penalty = max(penalty, 3.0)
                } else {
                    // Adjacent tile is impassable (wall) — moderate penalty
                    penalty = max(penalty, myCost * 0.25)
                }
            }
        }
        return penalty
    }

    /// Returns the path cost of a wall on `pos` that a tank on land shoots to
    /// rubble and then drives over, or nil when `pos` is not such a wall. A
    /// wall takes 5 shells, a damaged wall 1 to 4, at 13 ticks for each; a
    /// tile of road takes 16 ticks. The rubble is slow.
    /// A wall in the range of a live hostile pillbox is cover, and the tank
    /// stands still while it shoots, so such a wall gives nil.
    func wallBreakCost(at pos: TilePos) -> Float? {
        guard pillsThreatening(pos).isEmpty else { return nil }
        switch tile(at: pos) {
        case .wallTile:
            return 12.0
        case .damagedWallTile:
            return 9.0
        default:
            return nil
        }
    }

    /// Returns true when `pos` is a wall or a damaged wall.
    func isWall(at pos: TilePos) -> Bool {
        let t = tile(at: pos)
        return t == .wallTile || t == .damagedWallTile
    }

    /// Returns the highest turn rate of the tank on `pos`, in radians per
    /// second. This follows maxturnspeed() in client.c.
    func turnRate(at pos: TilePos) -> Float {
        let t = tile(at: pos)
        if hasBoat && isWaterTile(at: pos) {
            return kRoadTurnRate
        }
        switch t {
        case .riverTile, .swampTile, .minedSwampTile, .craterTile, .minedCraterTile, .rubbleTile, .minedRubbleTile:
            return kRoadTurnRate * kRoughTurnRateFactor
        case .forestTile, .minedForestTile:
            return kRoadTurnRate / 2
        default:
            return kRoadTurnRate
        }
    }

    /// Returns true when `pos` is deep sea, which drowns a tank without a
    /// boat.
    func isDeepWater(at pos: TilePos) -> Bool {
        let t = tile(at: pos)
        return t == .seaTile || t == .minedSeaTile
    }

    /// Returns true when `pos` is water: river, sea or a boat.
    func isWaterTile(at pos: TilePos) -> Bool {
        let t = tile(at: pos)
        return t == .riverTile || t == .seaTile || t == .minedSeaTile || t == .boatTile
    }

    /// Returns the top speed in tiles per second of a tank on foot on `pos`,
    /// as the player knows the tile, or 0 where a tank does not drive: walls,
    /// sea, live pillboxes and hostile bases. A friendly or neutral base and
    /// a boat on a river count as road.
    func tankSpeed(on pos: TilePos) -> Float {
        switch tile(at: pos) {
        case .roadTile, .minedRoadTile, .friendlyBaseTile, .neutralBaseTile, .boatTile:
            return kRoadMaxSpeed
        case .grassTile, .minedGrassTile:
            return kGrassMaxSpeed
        case .forestTile, .minedForestTile:
            return kForestMaxSpeed
        case .swampTile, .minedSwampTile, .craterTile, .minedCraterTile, .rubbleTile, .minedRubbleTile, .riverTile:
            return kRubbleMaxSpeed
        default:
            return 0
        }
    }
}
