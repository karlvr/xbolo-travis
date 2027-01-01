//
//  WorldModel+Danger.swift
//  Travis
//
//  The range and the danger of the pillboxes.
//

import Foundation
import BoloKit

extension WorldModel {

    /// Returns the tiles between `pill` and `target` that the line-of-fire
    /// check of `pillsThreatening` tests, in order. A wall on one of them
    /// stops the pillbox from firing at `target`.
    func pillLineTiles(from pill: TilePos, to target: TilePos) -> [TilePos] {
        var tiles: [TilePos] = []
        var x = pill.x, y = pill.y
        let dx = abs(target.x - pill.x), dy = abs(target.y - pill.y)
        let sx = pill.x < target.x ? 1 : -1, sy = pill.y < target.y ? 1 : -1
        var err = dx - dy
        while x != target.x || y != target.y {
            let e2 = err * 2
            if e2 > -dy { err -= dy; x += sx }
            if e2 < dx { err += dx; y += sy }
            if x == target.x && y == target.y { break }
            tiles.append(TilePos(x: x, y: y))
        }
        return tiles
    }

    /// Returns true when no wall stands between `pill` and `target`. Uses
    /// Bresenham-style stepping to avoid missing diagonal tiles.
    private func pillboxCanSee(pill: PillInfo, target: TilePos) -> Bool {
        var x = pill.pos.x
        var y = pill.pos.y
        let dx = abs(target.x - pill.pos.x)
        let dy = abs(target.y - pill.pos.y)
        let sx = pill.pos.x < target.x ? 1 : -1
        let sy = pill.pos.y < target.y ? 1 : -1
        var err = dx - dy

        while x != target.x || y != target.y {
            let e2 = err * 2
            if e2 > -dy {
                err -= dy
                x += sx
            }
            if e2 < dx {
                err += dx
                y += sy
            }
            // Don't check the target tile itself
            if x == target.x && y == target.y { break }
            let t = tile(at: TilePos(x: x, y: y))
            if t == .wallTile || t == .damagedWallTile {
                return false
            }
        }
        return true
    }

    /// Returns the live hostile pillboxes within `pillRange` of `pos`, with
    /// or without walls in between.
    func pillsInRange(_ pos: TilePos) -> [PillInfo] {
        return pills.filter { pill in
            pill.ownership == .hostile && pill.armorLevel > 0 && pill.pos.floatDistance(to: pos) <= Self.pillRange
        }
    }

    /// Returns the other live hostile pillboxes with `pill` in their range, with
    /// or without walls in between.
    func pillsCovering(_ pill: PillInfo) -> [PillInfo] {
        return pillsInRange(pill.pos).filter { $0.number != pill.number }
    }

    /// Returns the live hostile pillboxes that can fire at a tank on `pos`:
    /// within `pillRange`, with no wall in between (walls stop shells), and
    /// with the tank not hidden in deep forest. A hidden tank is never a
    /// target, at any distance. This follows pilllogic() in client.c.
    func pillsThreatening(_ pos: TilePos) -> [PillInfo] {
        guard !isDeepForest(at: pos) else { return [] }
        return pills.filter { pill in
            guard pill.ownership == .hostile, pill.armorLevel > 0 else { return false }
            let dist = pill.pos.floatDistance(to: pos)
            guard dist <= Self.pillRange else { return false }
            return pillboxCanSee(pill: pill, target: pos)
        }
    }

    /// Returns the live hostile pillboxes that can fire at a tank that fires
    /// from `spot`: those of `pillsThreatening`, and with
    /// `Parameters.walls.coversForestSpots` also for a spot in deep forest.
    func pillsFiring(onSpot spot: TilePos) -> [PillInfo] {
        guard Parameters.walls.coversForestSpots else { return pillsThreatening(spot) }
        return pillsInRange(spot).filter { pillboxCanSee(pill: $0, target: spot) }
    }

    /// Returns the live hostile pillboxes whose shells reach a tank on `pos`:
    /// those of `pillsThreatening` without forest on the way of their shells.
    /// A shell clears one forest tile, so forest protects a tank that stops
    /// for a short time only.
    func pillsExposing(_ pos: TilePos) -> [PillInfo] {
        let threats = pillsThreatening(pos)
        guard Parameters.bases.forestCoversBases else { return threats }
        return threats.filter { pill in
            !pillShotTiles(from: pill.pos, to: pos.vec2f, maxDistance: distance(pill.pos.vec2f, pos.vec2f))
                .contains { $0 != pos && isForestTile(at: $0) }
        }
    }

    /// Returns the nearest tile to `pos` that is not water, that a tank can
    /// drive on and that no more hostile pillboxes threaten than `pos`, within
    /// `dryTileReach` tiles, or nil when there is none.
    func nearestDryTile(to pos: TilePos) -> TilePos? {
        let threats = pillsThreatening(pos).count
        var best: (tile: TilePos, distance: Float)?
        for dy in -Self.dryTileReach...Self.dryTileReach {
            for dx in -Self.dryTileReach...Self.dryTileReach {
                let tile = TilePos(x: pos.x + dx, y: pos.y + dy)
                let away = tile.floatDistance(to: pos)
                guard away < best?.distance ?? .infinity, !isWaterTile(at: tile), movementCost(at: tile) != nil,
                      pillsThreatening(tile).count <= threats else { continue }
                best = (tile, away)
            }
        }
        return best?.tile
    }

    /// The distance in tiles within which a tank in water looks for dry
    /// ground.
    static let dryTileReach = 4

    /// Returns the nearest passable tile that no hostile pillbox threatens
    /// and that is clear of the fire lines of friendly pillboxes, within
    /// `maxTiles` tiles of a search from `pos`, or nil when there is none.
    func nearestSafeTile(from pos: TilePos, maxTiles: Int = 600) -> TilePos? {
        var queue = [pos]
        var seen: Set<TilePos> = [pos]
        var head = 0
        while head < queue.count && head < maxTiles {
            let current = queue[head]
            head += 1
            if movementCost(at: current) != nil && pillsThreatening(current).isEmpty
                && !isOnFireLine(current.vec2f, margin: Self.fireLineClearance) {
                return current
            }
            for dy in -1...1 {
                for dx in -1...1 where dx != 0 || dy != 0 {
                    let next = TilePos(x: current.x + dx, y: current.y + dy)
                    if !seen.contains(next) && movementCost(at: next) != nil {
                        seen.insert(next)
                        queue.append(next)
                    }
                }
            }
        }
        return nil
    }

    /// Returns the nearest friendly base that no hostile pillbox fires at.
    /// A pillbox fires at a tank in its range even through walls: the walls
    /// stop its shells, but the shells wear the walls down. So a base in the
    /// range of a live hostile pillbox counts as safe only when there is no
    /// other base, and then only when walls stand in between. A base on the
    /// fire line of a friendly pillbox counts only when there is no other base
    /// within `fireLineBaseDetour` tiles more.
    /// Bases whose numbers are in `excluding` do not count.
    func nearestSafeFriendlyBase(to pos: TilePos, excluding: Set<Int> = []) -> BaseInfo? {
        let candidates = friendlyBases.filter { !excluding.contains($0.number) }
        let nearest = { (bases: [BaseInfo]) in
            bases.min(by: { $0.pos.floatDistance(to: pos) < $1.pos.floatDistance(to: pos) })
        }
        let clear = candidates.filter { pillsInRange($0.pos).isEmpty }
        if let base = nearest(clear) {
            // A base on a fire line is the second choice, unless the other
            // base is far.
            if isOnFireLine(base.pos.vec2f), let other = nearest(clear.filter { !isOnFireLine($0.pos.vec2f) }),
               other.pos.floatDistance(to: pos) <= base.pos.floatDistance(to: pos) + Self.fireLineBaseDetour {
                return other
            }
            return base
        }
        return nearest(candidates.filter {
            pillsThreatening($0.pos).isEmpty || (Parameters.refuel.shelteredBaseTiles >= 0 && isSheltered($0.pos))
        })
    }

    /// Returns the bases on which a tank can refuel. With
    /// `Parameters.refuel.refuelsAtNeutralBases`, they include the neutral bases
    /// that no pillbox can fire at. The friendly ones are the bases
    /// that no live hostile pillbox covers and the bases that `isSheltered`, or,
    /// when there are none, the bases that only pillboxes behind walls cover. The
    /// rules are close to those of `nearestSafeFriendlyBase`, but the result keeps all the bases so that
    /// a caller can rank them by other measures too. Bases whose numbers are
    /// in `excluding` do not count.
    func refuelCandidates(excluding: Set<Int> = []) -> [RefuelCandidate] {
        let candidates = friendlyBases.filter { !excluding.contains($0.number) }
        let clear = candidates.filter { pillsInRange($0.pos).isEmpty }
        let sheltered = Parameters.refuel.shelteredBaseTiles < 0 ? []
            : candidates.filter { !pillsInRange($0.pos).isEmpty && isSheltered($0.pos) }
        let safe = clear.isEmpty && sheltered.isEmpty ? candidates.filter { pillsThreatening($0.pos).isEmpty } : clear
        let neutral = Parameters.refuel.refuelsAtNeutralBases
            ? neutralBases.filter { !excluding.contains($0.number) && pillsThreatening($0.pos).isEmpty } : []
        return (safe + neutral).map { RefuelCandidate(base: $0, onFireLine: isOnFireLine($0.pos.vec2f), isSheltered: false) }
            + sheltered.map { RefuelCandidate(base: $0, onFireLine: isOnFireLine($0.pos.vec2f), isSheltered: true) }
    }

    /// Returns true when walls and forest stop the shells of each live hostile
    /// pillbox with `pos` in its range, for as many shells as one wall stops. A
    /// hot pillbox fires too fast for that cover.
    func isSheltered(_ pos: TilePos) -> Bool {
        return pillsInRange(pos).allSatisfy { pill in
            guard !hotPills.contains(pill.number) else { return false }
            let cover = pillShotTiles(from: pill.pos, to: pos.vec2f, maxDistance: distance(pill.pos.vec2f, pos.vec2f))
                .filter { $0 != pos }
                .reduce(0) { shells, tile in
                    switch self.tile(at: tile) {
                    case .forestTile, .minedForestTile: return shells + Self.forestCoverShells
                    case .wallTile: return shells + Self.wallCoverShells
                    case .damagedWallTile: return shells + Self.damagedWallCoverShells
                    default: return shells
                    }
                }
            return cover >= Self.wallCoverShells
        }
    }

    /// Danger multiplier for tiles near hostile pillboxes. Returns 0 for safe
    /// tiles. Used as a multiplier on movement cost: slow terrain near pillboxes
    /// costs proportionally more (you're exposed longer on slow terrain).
    /// `inBoat` gives the boat status to plan for; the default is the tank's.
    func dangerCost(at pos: TilePos, inBoat: Bool? = nil) -> Float {
        let boatOnWater = (inBoat ?? hasBoat) && isWaterTile(at: pos)
        if let cached = boatOnWater ? boatDangerCache[pos] : dangerCache[pos] {
            return cached
        }
        // On a boat, one hit sinks the boat, and the tank drowns in deep water:
        // the first hit is death. On land, a damaged tank fears each hit much
        // more: it has fewer hits left, and a hit costs it more of them.
        // A tank that one more hit kills avoids the fire almost at any cost
        // (`lastHitDanger`).
        let lastHit = Parameters.paths.lastHitDanger
        let weight: Float = boatOnWater ? 40.0
            : (lastHit > 0 && tankArmour < 5 ? lastHit
               : Parameters.paths.fireDanger * (inHurry ? 1 : armourFactor * armourFactor))
        var total: Float = 0
        for spot in deathSpots where spot.floatDistance(to: pos) <= Self.deathSpotRadius {
            total += Self.deathSpotDanger
        }
        if Parameters.paths.hitCostPaths && !boatOnWater {
            total += expectedHitCost(at: pos)
        } else {
            // Walls are no cover for a tank that one more hit kills.
            let lastHitOnly = lastHit > 0 && tankArmour < 5
            // With `learnedHits` 2, the danger falls with the distance as the
            // chance of a hit of `PillHitModel` falls, as a part of its chance
            // next to the pillbox.
            let learned = Parameters.paths.learnedHits == 2
            for pill in (lastHitOnly ? pillsInRange(pos) : pillsThreatening(pos)) {
                let dist = pill.pos.floatDistance(to: pos)
                let heat = hotPills.contains(pill.number) ? Self.hotPillDangerFactor : 1.0
                let falloff = learned ? learnedHitChance(at: pos, distance: dist) / Self.learnedNearChance
                    : 1.0 - dist / (Self.pillRange + 1.0)
                total += weight * heat * falloff
            }
        }
        if boatOnWater {
            boatDangerCache[pos] = total
        } else {
            dangerCache[pos] = total
        }
        return total
    }

    /// Returns the expected cost of pillbox fire for each time unit that the
    /// tank spends on `pos`, in the time units of a road tile. It is the
    /// sum, over the pillboxes that can fire at `pos`, of the shots in a time
    /// unit, the chance that a shot hits, and the cost of a hit. A hit costs
    /// the repair of its armour, and the cost of a death shared over the
    /// hits that the tank has left.
    func expectedHitCost(at pos: TilePos) -> Float {
        let hitsLeft = max(1, (Float(tankArmour) / Self.armourPerHit).rounded(.up))
        let hitCost = Self.repairCost + Parameters.paths.deathCost / hitsLeft
        var total: Float = 0
        for pill in pillsThreatening(pos) where pill.number != attackedPill {
            let interval = pillIntervals[pill.number] ?? PillHeatTracker.calmInterval
            let shots = Self.costUnitSeconds * Float(kTicksPerSec) / interval
            let dist = pill.pos.floatDistance(to: pos)
            let chance = Parameters.paths.learnedHits == 1 ? learnedHitChance(at: pos, distance: dist)
                : Self.hitChance(atDistance: dist)
            total += shots * chance * hitCost
        }
        return total
    }

    /// Returns the chance of `PillHitModel` that a shell from a pillbox at
    /// `distance` tiles hits a tank on `pos`.
    func learnedHitChance(at pos: TilePos, distance: Float) -> Float {
        let boatOnWater = hasBoat && isWaterTile(at: pos)
        return PillHitModel.chance(distance: distance, cost: movementCost(at: pos) ?? 1,
                                   forest: isForestTile(at: pos) && !isDeepForest(at: pos), boatOnWater: boatOnWater)
    }

}
