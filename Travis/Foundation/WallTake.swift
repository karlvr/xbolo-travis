//
//  WallTake.swift
//  Travis
//
//  Plans the walls that stop a pillbox's shells while the tank shoots it.
//

import Foundation

/// A plan to shoot a pillbox from behind walls: the tile where the tank
/// stands, and the walls that stop the pillbox's shells. A friendly pillbox
/// can take the place of a wall: it stops 15 shells before it is dead, a wall
/// only 5.
///
/// A pillbox aims at the centre of a tank, and its shell starts 0.5 tiles
/// from the centre of the pillbox. A wall on that line stops the shell, five
/// times before the wall is rubble. The tank does not aim at the centre of the
/// pillbox, but at a point of the pillbox tile where its own shells pass the
/// walls. Use `WorldModel.wallTake(at:near:minDistance:maxDistance:wallCount:)`
/// to make a plan, and `WorldModel.aimWindow(at:from:)` and
/// `WorldModel.wallsProtect(from:pill:)` while the tank fires.
struct WallTake {
    /// The tile where the tank stands to fire.
    let spot: TilePos
    /// The tiles of the walls that stop other pillboxes from firing at
    /// `spot`. The builder builds these first. Some can be walls already.
    let coverWalls: [TilePos]
    /// The tiles of the walls that stop the target's shells, nearest to the
    /// pillbox first. Some can be walls already.
    let walls: [TilePos]

    /// All the walls of the plan, the cover walls first.
    var allWalls: [TilePos] { coverWalls + walls }
    /// The tile out of the pillbox's range where the tank waits while the
    /// builder builds the walls. The builder can walk from it to each wall.
    var staging: TilePos
    /// The slow tiles of the lane from `spot` to `staging` on which the
    /// builder lays road before it builds the walls, nearest to `staging`
    /// first. The tank drives in and out of the pillbox's range along the
    /// lane.
    var roads: [TilePos] = []
    /// The river tiles on which the builder lays road, nearest to `spot`
    /// first, so that it can walk out over the water and build a wall on a
    /// river tile. A wall needs road under it on a river tile.
    var causeway: [TilePos] = []
    /// True when the plan is a lane take: two walls on the second and third
    /// tiles of a row or column out from the pillbox, and `spot` one lane
    /// over from them. The walls stop the pillbox's shells at every point of
    /// that lane, so the tank fires only from `spot` itself.
    var lane = false

    /// The trees that the builder needs for the whole plan: a road and a
    /// wall each cost 2.
    var trees: Int { 2 * (roads.count + causeway.count + allWalls.count) }
}

/// The directions in which a tank shell from one position hits a pillbox.
struct AimWindow {
    /// The direction in the middle of the window, in radians.
    let centre: Float
    /// Half the width of the window, in radians.
    let halfWidth: Float
    /// The distance from the tank to the point where the shell enters the
    /// pillbox tile, in the middle of the window.
    let entryDistance: Float

    /// The part of each side of the window that the tank does not fire
    /// through, in radians: a shell there hits the edge.
    static let edge: Float = 0.003
    /// The smallest half width through which the tank can aim, in radians.
    static let narrowest: Float = 0.006

    /// True when the tank can aim and fire through the window.
    var isUsable: Bool { halfWidth >= Self.narrowest }
}

extension WorldModel {

    /// The step, in tiles, at which shot paths are tested. The game tests a
    /// shell every 0.14 tiles, so a smaller step is on the safe side.
    private static let shotStep: Float = 0.05

    /// The distance in tiles from a pillbox to the tile where the tank waits
    /// out of its range while the builder builds walls.
    private static let wallStagingDistance: Float = pillRange + 1.0

    /// Returns the first tile that stops a land shell from `start` in the
    /// direction `angle`, within `range` tiles, with the tiles in `walls`
    /// counted as walls. Returns nil when nothing stops the shell.
    func firstShellStop(from start: Vec2f, angle: Float, range: Float, walls: Set<TilePos> = [],
                        cutForest: Bool = false) -> TilePos? {
        let dx = cosf(angle), dy = -sinf(angle)
        var t: Float = 0
        var last = TilePos(x: Int.min, y: Int.min)
        while t <= range {
            let pos = tilePosFromVec2f(Vec2f(x: start.x + dx * t, y: start.y + dy * t))
            if pos != last {
                last = pos
                if walls.contains(pos) || (stopsLandShell(tile(at: pos)) && !(cutForest && isForestTile(at: pos))) {
                    return pos
                }
            }
            t += Self.shotStep
        }
        return nil
    }

    /// Returns the tiles that a shell of `pill` crosses on its way to a tank
    /// at `target`, up to `maxDistance` tiles from the centre of the pillbox,
    /// in order. The tile of the pillbox itself is not in the list, because the
    /// shell passes through it. This follows pilllogic() in client.c for a tank
    /// that stands still.
    func pillShotTiles(from pill: TilePos, to target: Vec2f, maxDistance: Float) -> [TilePos] {
        let centre = pill.vec2f
        let length = distance(centre, target)
        guard length > 0.8 else { return [] }
        let dx = (target.x - centre.x) / length, dy = (target.y - centre.y) / length
        var tiles: [TilePos] = []
        var t: Float = kPillShellStart
        while t <= min(maxDistance, length) {
            let pos = tilePosFromVec2f(Vec2f(x: centre.x + dx * t, y: centre.y + dy * t))
            if tiles.last != pos && pos != pill {
                tiles.append(pos)
            }
            t += Self.shotStep
        }
        return tiles
    }

    /// Returns true when a friendly pillbox stands on `pos`, alive or dead.
    /// The builder repairs a dead one, and it stops shells again.
    func isFriendlyPill(at pos: TilePos) -> Bool {
        pills.contains { $0.pos == pos && $0.ownership == .friendly }
    }

    /// Returns true when a wall or a live friendly pillbox stands on `pos`,
    /// so that the shells of a hostile pillbox stop there.
    func isShellBlock(at pos: TilePos) -> Bool {
        return isWall(at: pos) || (Parameters.walls.forestLanes > 0 && isForestTile(at: pos))
            || pills.contains { $0.pos == pos && $0.ownership == .friendly && $0.armorLevel > 0 }
    }

    /// Returns true when a wall or a friendly pillbox stops the shells of
    /// `pill` at a tank at `tank`, before they reach it.
    func wallsProtect(from tank: Vec2f, pill: TilePos) -> Bool {
        return pillShotTiles(from: pill, to: tank, maxDistance: distance(pill.vec2f, tank) - 0.4)
            .contains { isShellBlock(at: $0) }
    }

    /// Returns true when the builder can put a pillbox down on `pos` as it
    /// is: swamp, crater, rubble, grass or road, and no base.
    func canPlacePill(at pos: TilePos) -> Bool {
        guard let preparation = pillPreparation(at: pos) else { return false }
        return preparation == .ready || preparation == .road
    }

    /// Returns the widest window of directions in which a tank shell from
    /// `tank` hits `pill` before anything else, with the tiles in `walls`
    /// counted as walls, or nil when there is none. A tank shell starts 0.5
    /// tiles in front of the tank.
    func aimWindow(at pill: TilePos, from tank: Vec2f, walls: Set<TilePos> = [],
                   cutForest: Bool = false) -> AimWindow? {
        let toCentre = angleTo(from: tank, to: pill.vec2f)
        let step: Float = 0.004
        var best: (start: Float, end: Float)?
        var runStart: Float?
        var angle = toCentre - 0.3
        while angle <= toCentre + 0.3 + step / 2 {
            let start = Vec2f(x: tank.x + cosf(angle) * 0.5, y: tank.y - sinf(angle) * 0.5)
            let hits = firstShellStop(from: start, angle: angle, range: kMaxRange - 0.5 - 0.15, walls: walls,
                                      cutForest: cutForest) == pill
            if hits {
                if runStart == nil { runStart = angle }
            } else if let s = runStart {
                if best == nil || angle - step - s > best!.end - best!.start { best = (s, angle - step) }
                runStart = nil
            }
            angle += step
        }
        if let s = runStart, best == nil || toCentre + 0.3 - s > best!.end - best!.start {
            best = (s, toCentre + 0.3)
        }
        guard let window = best else { return nil }
        let centre = (window.start + window.end) / 2
        // The distance to the pillbox tile along the middle of the window.
        let start = Vec2f(x: tank.x + cosf(centre) * 0.5, y: tank.y - sinf(centre) * 0.5)
        var entry: Float = 0.5
        var t: Float = 0
        while t <= kMaxRange {
            if tilePosFromVec2f(Vec2f(x: start.x + cosf(centre) * t, y: start.y - sinf(centre) * t)) == pill {
                entry = 0.5 + t
                break
            }
            t += Self.shotStep
        }
        return AimWindow(centre: centre, halfWidth: (window.end - window.start) / 2, entryDistance: entry)
    }

    /// Returns the forest tiles that a shell fired from `from` at `angle`
    /// crosses before it reaches `pill`, in order.
    func forestTiles(from: Vec2f, angle: Float, to pill: TilePos) -> [TilePos] {
        let start = Vec2f(x: from.x + cosf(angle) * 0.5, y: from.y - sinf(angle) * 0.5)
        var tiles: [TilePos] = []
        var t: Float = 0
        while t <= kMaxRange {
            let pos = tilePosFromVec2f(Vec2f(x: start.x + cosf(angle) * t, y: start.y - sinf(angle) * t))
            if pos == pill { break }
            if tiles.last != pos && isForestTile(at: pos) { tiles.append(pos) }
            t += Self.shotStep
        }
        return tiles
    }

    /// Returns true when the builder can build a wall on `pos`.
    func canBuildWall(at pos: TilePos) -> Bool {
        switch tile(at: pos) {
        case .grassTile, .swampTile, .craterTile, .roadTile, .rubbleTile, .damagedWallTile:
            return base(at: pos) == nil
        default:
            return false
        }
    }

    /// Returns true when `pos` is forest without a mine, and
    /// `forestWallSpots` is on. A wall order on forest takes the trees, and a
    /// second order builds the wall on the grass.
    func canClearForWall(at pos: TilePos) -> Bool {
        return Parameters.walls.forestWallSpots && tile(at: pos) == .forestTile && base(at: pos) == nil
    }

    /// Returns the tile where the tank waits out of the range of `pill` and
    /// of every other hostile pillbox while the builder works on `work`:
    /// the tile nearest to `work` within 6 tiles of it that the tank can
    /// drive onto, a tile from water. With `Parameters.walls.stagingNearRivers`,
    /// a tile next to a river counts too, when the way from `current` is a
    /// straight line over land. Returns nil when no tile is at least 2 tiles
    /// nearer to `work` than `current`.
    /// - Parameter later: The work that comes after `work`. What the builder can
    ///   reach on foot from `current`, it can also reach from the tile.
    func workStagingTile(for pill: TilePos, work: TilePos, later: [TilePos], current: TilePos) -> TilePos? {
        let onFoot = ([work] + later).filter { builderCanWalk(from: current.vec2f, to: $0) }
        var best: TilePos?
        var bestDistance = current.floatDistance(to: work) - 2
        for oy in -6...6 {
            for ox in -6...6 {
                let tile = TilePos(x: work.x + ox, y: work.y + oy)
                let d = tile.floatDistance(to: work)
                guard d < bestDistance, tile.floatDistance(to: pill) > Self.pillRange + 0.6, !isWaterTile(at: tile),
                      movementCost(at: tile) != nil, pillsThreatening(tile).isEmpty else { continue }
                let around = (-1...1).flatMap { ny in (-1...1).map { nx in TilePos(x: tile.x + nx, y: tile.y + ny) } }
                if around.contains(where: { isWaterTile(at: $0) }) {
                    guard Parameters.walls.stagingNearRivers, !around.contains(where: { isDeepWater(at: $0) }),
                          tankSpeed(on: tile) >= kGrassMaxSpeed, builderCanWalk(from: current.vec2f, to: tile) else { continue }
                }
                guard onFoot.allSatisfy({ builderCanWalk(from: tile.vec2f, to: $0) }) else { continue }
                best = tile
                bestDistance = d
            }
        }
        return best
    }

    /// Returns the land tile on the line from `pill` through `spot`, about
    /// `distance` tiles from the pillbox, out of the range of every hostile
    /// pillbox and a tile from water, or nil when there is none within 3
    /// tiles of that point.
    func stagingTile(for pill: TilePos, through spot: TilePos, distance wanted: Float) -> TilePos? {
        let dx = Float(spot.x - pill.x), dy = Float(spot.y - pill.y)
        let length = max(sqrtf(dx * dx + dy * dy), 0.001)
        let ideal = Vec2f(x: pill.vec2f.x + dx / length * wanted, y: pill.vec2f.y + dy / length * wanted)
        let centre = tilePosFromVec2f(ideal)
        var best: TilePos?
        var bestDistance = Float.greatestFiniteMagnitude
        for oy in -3...3 {
            for ox in -3...3 {
                let tile = TilePos(x: centre.x + ox, y: centre.y + oy)
                guard tile.floatDistance(to: pill) > Self.pillRange + 0.6, !isWaterTile(at: tile),
                      movementCost(at: tile) != nil, pillsThreatening(tile).isEmpty else { continue }
                // A tank that drives fast to the tile can slide one tile past
                // it, so the tile keeps a tile from water.
                let nearWater = (-1...1).contains { ny in
                    (-1...1).contains { nx in isWaterTile(at: TilePos(x: tile.x + nx, y: tile.y + ny)) }
                }
                if nearWater { continue }
                let d = distance(tile.vec2f, ideal)
                if d < bestDistance {
                    best = tile
                    bestDistance = d
                }
            }
        }
        return best
    }

    /// Returns a plan to drive onto the tile `dead` while the live hostile
    /// pillbox `cover` can fire at it, or nil when there is none: one wall
    /// on the line of fire from `cover` to `dead`, and a waiting tile on
    /// that line beyond `dead`, out of range. A tank that drives from the
    /// waiting tile straight to `dead` stays on that line, so the wall stops
    /// the shells of `cover`, 5 of them.
    func shieldedPickup(of dead: TilePos, from cover: PillInfo) -> WallTake? {
        let length = cover.pos.floatDistance(to: dead)
        guard length > 1.5,
              let staging = stagingTile(for: cover.pos, through: dead, distance: Self.wallStagingDistance) else { return nil }
        let wall = pillShotTiles(from: cover.pos, to: dead.vec2f, maxDistance: min(3.6, length - 1)).first { tile in
            isWall(at: tile) || (canBuildWall(at: tile) && builderCanWalk(from: staging.vec2f, to: tile))
        }
        guard let shield = wall else { return nil }
        return WallTake(spot: dead, coverWalls: [], walls: [shield], staging: staging)
    }

    /// Returns true when the builder walks on `pos`: land that is not a wall
    /// or a hostile base.
    func builderWalks(on pos: TilePos) -> Bool {
        switch tile(at: pos) {
        case .wallTile, .damagedWallTile, .riverTile, .seaTile, .minedSeaTile, .hostileBaseTile, .unknownTile:
            return false
        case .forestTile, .minedForestTile:
            return true
        default:
            return !stopsLandShell(tile(at: pos)) || pills.contains { $0.pos == pos }
        }
    }

    /// The tiles from the pillbox to a lane spot, along the row or column.
    static let laneSpotSteps = 6
    /// The tiles from the pillbox to the lane's staging tile.
    static let laneStagingSteps = 10

    /// Returns a lane take for `pill`, or nil when there is none: the
    /// layout of the rec.games.bolo FAQ. Two walls stand on the second and
    /// third tiles of a row or column out from the pillbox, and the tank
    /// fires from the next lane over, 6 tiles out. A pillbox aims at the
    /// centre of the tank, so in that lane its shells hit the walls, while
    /// the tank's own shells pass the walls to the corner of the pillbox
    /// tile. The lane from the staging tile to the spot must be open land
    /// that no other pillbox covers, and the tank must reach the staging
    /// tile from `near` without crossing the pillbox's range. Of the plans,
    /// the one with its staging tile nearest to `near` is best. The plan is
    /// strongest with a friendly pillbox on space #3 in place of the wall:
    /// the two then stop 20 shells, enough for most of a take in one
    /// sortie.
    func laneWallTake(at pill: PillInfo, near: TilePos) -> WallTake? {
        var best: (take: WallTake, distance: Float)?
        for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
            for side in [-1, 1] {
                let sx = dy == 0 ? 0 : side, sy = dx == 0 ? 0 : side
                func at(_ k: Int, lane: Bool) -> TilePos {
                    TilePos(x: pill.pos.x + dx * k + (lane ? sx : 0), y: pill.pos.y + dy * k + (lane ? sy : 0))
                }
                let walls = [at(2, lane: false), at(3, lane: false)]
                let spot = at(Self.laneSpotSteps, lane: true)
                let staging = at(Self.laneStagingSteps, lane: true)
                guard walls.allSatisfy({ isWall(at: $0) || canBuildWall(at: $0) }) else { continue }
                let laneTiles = (Self.laneSpotSteps - 1...Self.laneStagingSteps + 1).map { at($0, lane: true) }
                // The lane is fast ground, so the tank drives in and out quickly.
                guard laneTiles.allSatisfy({ tile in
                          !isWaterTile(at: tile) && !isForestTile(at: tile) && (movementCost(at: tile) ?? 99) <= 1.5
                              && !isWall(at: tile) && pills.allSatisfy { $0.pos != tile }
                      }),
                      laneTiles.allSatisfy({ pillsThreatening($0).allSatisfy { $0.number == pill.number } }),
                      walls.allSatisfy({ isWall(at: $0) || builderCanWalk(from: staging.vec2f, to: $0) }) else { continue }
                let trial = Set(walls)
                guard (aimWindow(at: pill.pos, from: spot.vec2f, walls: trial)?.halfWidth ?? 0) >= 0.012 else { continue }
                // The tank drives to the staging tile without crossing the
                // pillbox's range, so the lane lies on the tank's side.
                guard segmentDistance(pill.pos.vec2f, near.vec2f, staging.vec2f) > Self.pillRange + 0.5 else { continue }
                let take = WallTake(spot: spot, coverWalls: [], walls: walls, staging: staging, lane: true)
                let d = staging.floatDistance(to: near)
                if best == nil || d < best!.distance { best = (take, d) }
            }
        }
        return best?.take
    }

    /// Returns the distance from `p` to the segment from `a` to `b`.
    private func segmentDistance(_ p: Vec2f, _ a: Vec2f, _ b: Vec2f) -> Float {
        let abx = b.x - a.x, aby = b.y - a.y
        let length2 = abx * abx + aby * aby
        let t = length2 > 0 ? max(0, min(1, ((p.x - a.x) * abx + (p.y - a.y) * aby) / length2)) : 0
        return distance(p, Vec2f(x: a.x + abx * t, y: a.y + aby * t))
    }

    /// The most river tiles of a causeway to a wall: 20 with
    /// `bigWallPlans`, else 10.
    private static var maxCausewayTiles: Int { Parameters.walls.bigWallPlans ? 20 : 10 }

    /// The most other pillboxes that a wall plan walls off: 4 with
    /// `bigWallPlans`, else 2.
    static var maxCoverPills: Int { Parameters.walls.bigWallPlans ? 4 : 2 }

    /// The most trees that a wall plan may need: 80 with `bigWallPlans`,
    /// which the tank gets in more than one trip, else what the tank holds.
    static var maxPlanTrees: Int { Parameters.walls.bigWallPlans ? 2 * kMaxTrees : kMaxTrees }

    /// Returns the trees that the builder needs for the parts of `take`
    /// that are not built yet: a road and a wall each cost 2.
    func treesLeft(for take: WallTake) -> Int {
        let roads = take.roads.filter { isSlowRoadSite($0) || tile(at: $0) == .riverTile }.count
            + take.causeway.filter { tile(at: $0) == .riverTile }.count
        return 2 * (roads + take.allWalls.filter { !isShellBlock(at: $0) }.count)
    }

    /// Returns the river tiles on which the builder lays road so that it
    /// can walk from `staging` straight to `wall` and build a wall there,
    /// `wall` included when it is river, nearest to `staging` first. The
    /// builder walks in a straight line to each tile that it builds on, so
    /// the causeway holds the river tiles on the lines from `staging` to
    /// each of its tiles. Returns nil when the builder cannot walk there
    /// over road: a tile on a line is neither river nor land that the
    /// builder walks on, or the causeway is too long. `spot` must be land.
    func causewayTiles(from spot: TilePos, to wall: TilePos, staging: TilePos) -> [TilePos]? {
        func line(to target: TilePos) -> [TilePos]? {
            let a = staging.vec2f, b = target.vec2f
            let steps = max(1, Int((distance(a, b) / 0.1).rounded(.up)))
            var tiles: [TilePos] = []
            var last = staging
            for i in 1...steps {
                let t = Float(i) / Float(steps)
                let next = tilePosFromVec2f(Vec2f(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
                guard next != last else { continue }
                // The builder steps onto water only from a side, never
                // across a corner: a diagonal step gets a tile between.
                var steps = [next]
                if next.x != last.x && next.y != last.y {
                    let side = TilePos(x: next.x, y: last.y)
                    let other = TilePos(x: last.x, y: next.y)
                    steps.insert(tile(at: side) == .riverTile && builderWalks(on: other) ? other : side, at: 0)
                }
                last = next
                for pos in steps {
                    if tile(at: pos) == .riverTile {
                        if !tiles.contains(pos) { tiles.append(pos) }
                    } else if pos == wall {
                        if !canBuildWall(at: pos) && !builderWalks(on: pos) { return nil }
                    } else if !builderWalks(on: pos) {
                        return nil
                    }
                }
            }
            return tiles
        }
        guard var tiles = line(to: wall) else { return nil }
        var index = 0
        while index < tiles.count {
            guard let more = line(to: tiles[index]) else { return nil }
            for t in more where !tiles.contains(t) { tiles.append(t) }
            guard tiles.count <= Self.maxCausewayTiles else { return nil }
            index += 1
        }
        guard !tiles.isEmpty, tiles.count <= Self.maxCausewayTiles else { return tiles.isEmpty ? [] : nil }
        return tiles.sorted { $0.floatDistance(to: staging) < $1.floatDistance(to: staging) }
    }

    /// Returns true when the builder can lay road on `pos` and a tank drives
    /// slower there than on grass: swamp, craters and rubble.
    func isSlowRoadSite(_ pos: TilePos) -> Bool {
        switch tile(at: pos) {
        case .swampTile, .craterTile, .rubbleTile:
            return base(at: pos) == nil
        default:
            return false
        }
    }

    /// Returns the slow tiles on the straight line from `from` to `to`, both
    /// included, in order from `from`.
    func laneRoadTiles(from: TilePos, to: TilePos) -> [TilePos] {
        let a = from.vec2f, b = to.vec2f
        let steps = max(1, Int((distance(a, b) / 0.25).rounded(.up)))
        var tiles: [TilePos] = []
        for i in 0...steps {
            let t = Float(i) / Float(steps)
            let pos = tilePosFromVec2f(Vec2f(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
            if tiles.last != pos && !tiles.contains(pos) && isSlowRoadSite(pos) {
                tiles.append(pos)
            }
        }
        return tiles
    }

    /// Returns a plan to shoot `pill` from behind up to `wallCount` walls, from
    /// a tile between `minDistance` and `maxDistance` from it, or nil when
    /// there is no such plan. Of the tiles where the pillbox's shells cross at
    /// least one tile that is a wall or that the builder can wall, and that
    /// the tank's own shells do not cross, the plan takes the one with the
    /// most walls, and of those the one nearest to `near`. The aim window
    /// must be at least 0.03 radians wide, so that the tank can aim inside
    /// it, and the builder must reach each wall from the waiting tile. The
    /// tile must be on the side of the pillbox that faces `near`, so that the
    /// tank does not drive past the pillbox to reach it. When other hostile
    /// pillboxes, at most `maxCovers`, can fire at the tile, the plan also
    /// walls each of them off, on its line of fire to the tile; a tile that
    /// no other pillbox reaches is better. With `through`, the plan must
    /// use that tile, such as a friendly pillbox next to `pill`, as one of
    /// its walls, and a forest spot counts too: the builder clears it.
    func wallTake(at pill: PillInfo, near: TilePos, minDistance: Float, maxDistance: Float,
                  wallCount: Int, maxCovers: Int = WorldModel.maxCoverPills, allRound: Bool = false,
                  through: TilePos? = nil) -> WallTake? {
        var best: (take: WallTake, score: Float)?
        // With `forestLanes`, the tank's shells cut the forest on their way,
        // and the forest that they leave stops the shells of the pillbox.
        let cutForest = Parameters.walls.forestLanes > 0
        let reach = Int(maxDistance.rounded(.up))
        for dy in -reach...reach {
            for dx in -reach...reach {
                let spot = TilePos(x: pill.pos.x + dx, y: pill.pos.y + dy)
                let d = spot.floatDistance(to: pill.pos)
                // With `wallSpotsAllRound`, a spot on the far side of the
                // pillbox counts too: the path there goes round its range.
                guard d >= minDistance && d <= maxDistance,
                      allRound || Parameters.walls.wallSpotsAllRound
                        || spot.floatDistance(to: near) <= pill.pos.floatDistance(to: near) + 2 else { continue }
                // With `forestWallSpots`, the builder clears a forest spot.
                let forestSpot = isForestTile(at: spot)
                // With `riverSpots`, the builder lays a road bridge from the
                // staging tile to a river spot.
                let riverSpot = tile(at: spot) == .riverTile && Parameters.walls.riverSpots
                // With `roadBehind`, the builder lays road on river tiles
                // behind the spot.
                let roadBehind = Parameters.roads.roadBehind
                guard !isWaterTile(at: spot) || riverSpot,
                      !forestSpot || Parameters.walls.forestWallSpots || cutForest || through != nil,
                      movementCost(at: spot) != nil,
                      roadBehind ? hasRoomBehindWithRoads(spot, awayFrom: pill.pos) : hasRoomBehind(spot, awayFrom: pill.pos)
                else { continue }
                let riverBehind = roadBehind ? riverTilesBehind(spot, awayFrom: pill.pos) : []
                let covering = pillsFiring(onSpot: spot).filter { $0.number != pill.number }
                guard covering.count <= maxCovers else { continue }
                let centre = spot.vec2f
                let candidates = pillShotTiles(from: pill.pos, to: centre, maxDistance: cutForest ? 5 : 3.6)
                    .filter { isShellBlock(at: $0) || canBuildWall(at: $0) || canClearForWall(at: $0) || tile(at: $0) == .riverTile
                        || isFriendlyPill(at: $0) }
                if let through, !candidates.contains(through) { continue }
                guard let staging = stagingTile(for: pill.pos, through: spot, distance: Self.wallStagingDistance) else { continue }
                // Wall off each covering pillbox on its line of fire, on a
                // tile that the tank's own shells do not cross.
                var coverWalls: [TilePos] = []
                for other in covering {
                    let line = Set(pillLineTiles(from: other.pos, to: spot))
                    let choice = pillShotTiles(from: other.pos, to: centre, maxDistance: 3.6).first { tile in
                        line.contains(tile) && (isWall(at: tile) || ((canBuildWall(at: tile) || canClearForWall(at: tile))
                                                                       && builderCanWalk(from: staging.vec2f, to: tile)))
                            && (aimWindow(at: pill.pos, from: centre, walls: Set(coverWalls + [tile]), cutForest: cutForest)?.halfWidth ?? 0) >= 0.015
                    }
                    guard let wall = choice else { break }
                    coverWalls.append(wall)
                }
                guard coverWalls.count == covering.count else { continue }
                // Take walls nearest to the pillbox first, as long as the
                // tank's own shells still find a way past them.
                var walls: [TilePos] = []
                var causeway: [TilePos] = []
                if riverSpot || !riverBehind.isEmpty {
                    guard var bridge = causewayTiles(from: spot, to: spot, staging: staging) else { continue }
                    var reached = true
                    for tile in riverBehind where !bridge.contains(tile) {
                        guard let more = causewayTiles(from: spot, to: tile, staging: staging) else { reached = false; break }
                        bridge += more.filter { !bridge.contains($0) }
                    }
                    guard reached else { continue }
                    causeway = bridge
                }
                for wall in candidates where walls.count < wallCount {
                    let bridge: [TilePos]
                    if isShellBlock(at: wall) || isFriendlyPill(at: wall)
                        || (tile(at: wall) != .riverTile && builderCanWalk(from: staging.vec2f, to: wall)) {
                        bridge = []
                    } else if let tiles = causewayTiles(from: spot, to: wall, staging: staging) {
                        bridge = tiles
                    } else {
                        continue
                    }
                    let trial = Set(coverWalls + walls + [wall])
                    if (aimWindow(at: pill.pos, from: centre, walls: trial, cutForest: cutForest)?.halfWidth ?? 0) >= 0.015 {
                        walls.append(wall)
                        causeway += bridge.filter { !causeway.contains($0) }
                    }
                }
                guard !walls.isEmpty || !coverWalls.isEmpty else { continue }
                if let through, !walls.contains(through) { continue }
                // The forest on the tank's lane costs a shell a tile.
                var laneForest = 0
                if cutForest, let window = aimWindow(at: pill.pos, from: centre, walls: Set(coverWalls + walls), cutForest: true) {
                    laneForest = forestTiles(from: centre, angle: window.centre, to: pill.pos).count
                    guard Float(laneForest) <= Parameters.walls.forestLanes else { continue }
                }
                let take = WallTake(spot: spot, coverWalls: coverWalls, walls: walls, staging: staging,
                                    roads: (Parameters.roads.laneRoads ? laneRoadTiles(from: staging, to: spot) : [])
                                        + retreatTiles(from: spot, awayFrom: pill.pos),
                                    causeway: causeway.sorted { $0.floatDistance(to: staging) < $1.floatDistance(to: staging) })
                let treesLeft = treesLeft(for: take)
                guard (Parameters.walls.bigWallPlans ? treesLeft : take.trees) <= Self.maxPlanTrees else { continue }
                // With `bigWallPlans`, the trees still to build count: a plan
                // that uses walls already built is cheaper.
                let score = Float(coverWalls.count) * 200 + Float(wallCount - walls.count) * 100
                    + Float(causeway.count) * 2 + spot.floatDistance(to: near) + (forestSpot ? 3 : 0) + Float(laneForest) * 2
                    + (Parameters.walls.bigWallPlans ? 0.25 * Float(treesLeft) : 0)
                if best == nil || score < best!.score {
                    best = (take, score)
                }
            }
        }
        return best?.take
    }
}
