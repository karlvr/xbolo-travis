//
//  BuilderHazards.swift
//  Travis
//
//  The shells and mines that can kill a builder on its way to a tile.
//

import Foundation

/// Keeps track of the dangers to a builder that pillboxes and enemy tanks do
/// not show: shells in flight, visible mines, and tiles that may hold a mine
/// that the game hides.
///
/// Call `update` once for each game state. Then ask `threatens(from:to:world:)`
/// before the builder goes out, and `shotEndangersBuilder(gameState:world:)` before
/// the tank fires while the builder is out.
struct BuilderHazards {
    /// A shell in flight: where it is and the distance that it moves in one
    /// tick.
    struct FlyingShell {
        var position: Vec2f
        var step: Vec2f
    }

    /// The distance in tiles that a shell may still fly. The robot does not
    /// see where a shell lands, so this is the longest range of a gun.
    static let shellReach: Float = kMaxRange
    /// The distance in tiles from the line of a shell within which a builder
    /// is in danger. A shell kills a builder only where it explodes, but the
    /// robot does not see where a shell in flight will land.
    static let shellMargin: Float = 1.0
    /// The distance in tiles from the point where a shell of the tank lands
    /// within which the builder is in danger: the radius of an explosion and
    /// half a tile more.
    static let landingMargin: Float = 1.0
    /// The time in ticks for which a tile that the tank crossed stays free of
    /// hidden mines.
    static let clearTicks = 60 * Int(kTicksPerSec)

    /// The shells in flight at the last update.
    private(set) var shells: [FlyingShell] = []
    /// True when the game hides the mines of other players and an opponent is
    /// in the game.
    private(set) var hiddenMines = false
    /// The game tick of the last update.
    private(set) var tick = 0
    /// The position of the tank at the last update, at which pillboxes fire.
    private var tankPosition = Vec2f(x: 0, y: 0)
    /// The last tick at which each tile was shown to be free of mines: the
    /// tank drove onto it, or it was a wall.
    private var cleared: [TilePos: Int] = [:]

    /// Records the shells in flight and the tile of the tank. `opponents` is
    /// true when an opponent is in the game.
    mutating func update(gameState: GSRobotGameState, opponents: Bool) {
        tick = Int(gameState.tick)
        tankPosition = gameState.tankposition
        hiddenMines = gameState.hiddenmines && opponents
        let all = UnsafeBufferPointer(start: gameState.shells, count: Int(gameState.shellscount))
        let perTick = kShellVelocity / Float(kTicksPerSec)
        shells = all.map {
            FlyingShell(position: $0.position,
                        step: Vec2f(x: cosf($0.direction) * perTick, y: -sinf($0.direction) * perTick))
        }
        if gameState.tankalive && gameState.tankhasboat == 0 {
            cleared[tilePosFromVec2f(gameState.tankposition)] = tick
        }
    }

    /// Records that `tile` holds no mine now. Use this when a wall on the
    /// tile breaks: a wall cannot hold a mine.
    mutating func noteCleared(_ tile: TilePos) {
        cleared[tile] = tick
    }

    /// Returns true when a builder that walks in a straight line from
    /// `origin` to `tile` may meet a shell in flight, or a visible or suspected
    /// mine. Without `Parameters.forts.trustsSeenMines`, each tile that the tank
    /// did not drive over lately may hold a hidden mine.
    func threatens(from origin: Vec2f, to tile: TilePos, world: WorldModel) -> Bool {
        let end = tile.vec2f
        let lines = shells.map { Self.flightLine(of: $0, world: world) }
        let steps = max(Int(distance(origin, end) / 0.25), 1)
        var last: TilePos?
        for i in 0...steps {
            let t = Float(i) / Float(steps)
            let point = Vec2f(x: origin.x + (end.x - origin.x) * t, y: origin.y + (end.y - origin.y) * t)
            if lines.contains(where: { Self.segmentDistance(from: point, $0.start, $0.end) < Self.shellMargin }) {
                return true
            }
            let pos = tilePosFromVec2f(point)
            guard pos != last else { continue }
            last = pos
            if Self.isMined(world.tile(at: pos)) { return true }
            // The tank stands on the first tile, so it holds no mine.
            if hiddenMines && !Parameters.forts.trustsSeenMines && i > 0 && !isCleared(pos) { return true }
        }
        return false
    }

    /// Returns true when a shell in flight, or the next shell of a hostile
    /// pillbox, may explode near a builder that walks in a straight line from
    /// `origin` to `tile`. Use this for an order that must wait only while
    /// shells land there.
    func shellsThreaten(from origin: Vec2f, to tile: TilePos, world: WorldModel) -> Bool {
        let end = tile.vec2f
        return shells.contains { shell in
            let line = Self.flightLine(of: shell, world: world)
            return Self.linesAreNear(origin, end, line.start, line.end, margin: Self.shellMargin)
        } || expectedLandings(world: world).contains {
            Self.segmentDistance(from: $0, origin, end) < Self.landingMargin
        }
    }

    /// The distance in tiles beyond the range of a pillbox within which the tank
    /// counts as its target: a tank at the edge can drift back in.
    static let rangeEdge: Float = 0.5

    /// Returns the points where the next shells of the hostile pillboxes in range
    /// of the tank land. A pillbox fires at the tank only. Its shell explodes on
    /// the first thing that stops it, on the tank, or at the end of its reach.
    func expectedLandings(world: WorldModel) -> [Vec2f] {
        guard !world.isDeepForest(at: tilePosFromVec2f(tankPosition)) else { return [] }
        var landings: [Vec2f] = []
        for pill in world.pills where pill.ownership == .hostile && pill.armorLevel > 0 {
            let centre = pill.pos.vec2f
            let away = distance(centre, tankPosition)
            guard away > 0.5, away <= WorldModel.pillRange + Self.rangeEdge else { continue }
            let direction = Vec2f(x: (tankPosition.x - centre.x) / away, y: (tankPosition.y - centre.y) / away)
            func point(_ travelled: Float) -> Vec2f {
                Vec2f(x: centre.x + direction.x * travelled, y: centre.y + direction.y * travelled)
            }
            var travelled = kPillShellStart
            var stop: Vec2f?
            while stop == nil, travelled < WorldModel.pillRange {
                let tile = tilePosFromVec2f(point(travelled))
                if tile != pill.pos, world.stopsLandShell(world.tile(at: tile)) || world.isShellBlock(at: tile) {
                    stop = point(travelled)
                }
                travelled += 0.25
            }
            if stop.map({ distance(centre, $0) > away }) ?? true { landings.append(tankPosition) }
            landings.append(stop ?? point(WorldModel.pillRange))
        }
        return landings
    }

    /// Returns true when a shell that the tank fires now may kill its
    /// builder: the builder is out and near the point where the shell lands,
    /// on the first tile that stops it or at the gunsight.
    func shotEndangersBuilder(gameState: GSRobotGameState, world: WorldModel) -> Bool {
        guard gameState.builder == .outside else { return false }
        let start = gameState.tankposition
        let angle = gameState.tankangle
        let direction = Vec2f(x: cosf(angle), y: -sinf(angle))
        var landing = Vec2f(x: start.x + direction.x * gameState.gunrange,
                            y: start.y + direction.y * gameState.gunrange)
        var travelled: Float = 0.5
        while travelled < gameState.gunrange {
            let point = Vec2f(x: start.x + direction.x * travelled, y: start.y + direction.y * travelled)
            if world.stopsLandShell(world.tile(at: tilePosFromVec2f(point))) {
                landing = point
                break
            }
            travelled += 0.1
        }
        return distance(gameState.builderposition, landing) < Self.landingMargin
    }

    /// Returns true when the tank or a broken wall showed recently that
    /// `tile` holds no mine.
    func isCleared(_ tile: TilePos) -> Bool {
        guard let when = cleared[tile] else { return false }
        return tick - when <= Self.clearTicks
    }

    /// Returns true when `kind` shows a mine.
    static func isMined(_ kind: GSTileType) -> Bool {
        switch kind {
        case .minedSwampTile, .minedCraterTile, .minedRoadTile, .minedForestTile, .minedRubbleTile,
             .minedGrassTile, .minedSeaTile:
            return true
        default:
            return false
        }
    }

    /// Returns the line on which `shell` may still explode: from where it is
    /// to the first tile that stops it, or to the end of its reach.
    private static func flightLine(of shell: FlyingShell, world: WorldModel) -> (start: Vec2f, end: Vec2f) {
        let length = hypotf(shell.step.x, shell.step.y)
        guard length > 0 else { return (shell.position, shell.position) }
        let direction = Vec2f(x: shell.step.x / length, y: shell.step.y / length)
        var travelled: Float = 0
        while travelled < shellReach {
            let point = Vec2f(x: shell.position.x + direction.x * travelled, y: shell.position.y + direction.y * travelled)
            if world.stopsLandShell(world.tile(at: tilePosFromVec2f(point))) { return (shell.position, point) }
            travelled += 0.25
        }
        return (shell.position, Vec2f(x: shell.position.x + direction.x * shellReach,
                                      y: shell.position.y + direction.y * shellReach))
    }

    /// Returns true when a point of the line from `a` to `b` is within `margin`
    /// tiles of the line from `c` to `d`.
    private static func linesAreNear(_ a: Vec2f, _ b: Vec2f, _ c: Vec2f, _ d: Vec2f, margin: Float) -> Bool {
        let steps = max(Int(distance(a, b) / 0.25), 1)
        return (0...steps).contains { i in
            let t = Float(i) / Float(steps)
            return segmentDistance(from: Vec2f(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t), c, d) < margin
        }
    }

    private static func segmentDistance(from point: Vec2f, _ a: Vec2f, _ b: Vec2f) -> Float {
        let dx = b.x - a.x, dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return distance(point, a) }
        let t = max(0, min(1, ((point.x - a.x) * dx + (point.y - a.y) * dy) / lengthSquared))
        return distance(point, Vec2f(x: a.x + dx * t, y: a.y + dy * t))
    }
}
