//
//  TravisBrain+Walls.swift
//  Travis
//
//  Shoots walls on the path to rubble.
//

import Foundation
import BoloKit

/// The shells that the tank sent at one wall, so that it sends no more than
/// the wall needs. A whole wall takes 5 hits. The robot does not see how
/// damaged a damaged wall is, so the tank sends a few shells at a time at it.
/// Use `mayFire` before a shot and `recordShot` after it.
struct WallShots {
    /// The wall.
    let wall: TilePos
    /// The shells that the tank may send before it waits for them to land.
    private(set) var allowed: Int
    /// The shells that the tank sent.
    private(set) var sent = 0
    /// The step at which the last shell sent lands.
    private(set) var landsAt = 0

    /// The hits that a whole wall takes.
    static let wholeWallHits = 5
    /// The shells that the tank sends at a time at a damaged wall.
    static let damagedWallShells = 2

    /// Makes the count for `wall`, which is a whole wall when `whole`.
    init(wall: TilePos, whole: Bool) {
        self.wall = wall
        self.allowed = whole ? Self.wholeWallHits : Self.damagedWallShells
    }

    /// Returns true when the tank may fire at the wall at `step`. When all
    /// the shells sent have landed and the wall still stands, a shell
    /// missed or the wall was more damaged than the count, so the tank may
    /// send a few more.
    mutating func mayFire(at step: Int) -> Bool {
        if sent >= allowed && step > landsAt {
            allowed = sent + Self.damagedWallShells
        }
        return sent < allowed
    }

    /// Records a shell sent at `step` that lands after `flightSteps`.
    mutating func recordShot(at step: Int, flightSteps: Int) {
        sent += 1
        landsAt = max(landsAt, step + flightSteps)
    }
}

/// The work on the way of the tank: the walls that it shoots, and the tiles where
/// the builder could not work.
struct GroundWork {
    /// The shells that the tank sent at the wall that it shoots now.
    var wallShots: WallShots?
    /// The step at which the tank last pressed against a wall on its path
    /// that it shoots.
    var wallPressTick = Int.min / 2
    /// The river tile on which the brain last did not lay a road, for the
    /// log.
    var lastSkippedRoad: TilePos?
    /// The tiles where the builder could not build a road or get trees.
    var failedRoads: Set<TilePos> = []
}

extension TravisBrain {

    // MARK: - Walls

    /// The shells that the tank needs to plan a path through walls.
    var wallBreakMinShells: Int32 {
        // With `duelWallShells`, a tank with an enemy in the game keeps its
        // shells for pillboxes and drives round walls.
        let duel = TakeParameters.active.duelWallShells
        return duel > 0 && world.hasOpponents ? max(10, Int32(duel)) : 10
    }
    /// The distance from a wall on the path within which the tank stops and
    /// shoots it.
    var wallShootDistance: Float { 3.0 }
    /// The distance from a wall on the path within which a tank that fires on
    /// the way and stands still turns to the wall to finish it.
    var wallStopDistance: Float { 1.5 }
    /// The distance along the path within which the brain looks for a wall.
    var wallLookAhead: Float { 5.0 }

    /// Follows `path` with the path `tolerance` of `SteeringController`. When a
    /// wall on the path is near, the tank stops and shoots it to rubble first.
    func followPathBreakingWalls(_ path: PathResult, cmd: GSRobotCommandState, gameState: GSRobotGameState,
                                 tolerance: Float) {
        if roadAhead(on: path, cmd: cmd, gameState: gameState) { return }
        if shootMineAhead(on: path, cmd: cmd, gameState: gameState) { return }
        if let wall = nextWall(on: path, gameState: gameState) {
            let dist = distance(gameState.tankposition, wall.vec2f)
            let clear = gameState.tankhasboat == 0 && world.shellPathIsClear(from: gameState.tankposition, to: wall)
            if TakeParameters.active.driveThroughWalls > 0 {
                // Fire on the way in. Driving into the wall does no harm:
                // the tank only turns to it when it stands against the wall
                // and does not point at it.
                if clear && dist <= wallStopDistance {
                    // A tank that presses against the wall that it shoots
                    // is not stuck. Without a clear shot it is.
                    groundWork.wallPressTick = tickCount
                }
                if clear && dist <= wallStopDistance && gameState.tankspeed < 0.3 {
                    shoot(wall: wall, cmd: cmd, gameState: gameState)
                    return
                }
                applySteeringToCmd(steering.followPath(path, gameState: gameState, tolerance: tolerance), cmd: cmd)
                if clear {
                    let aim = aiming.aimAtSolid(tile: wall, gameState: gameState)
                    cmd.gunup = aim.gunup
                    cmd.gundown = aim.gundown
                    cmd.fire = aim.fire && countedShot(at: wall, gameState: gameState)
                }
                return
            }
            if dist <= wallShootDistance && clear {
                shoot(wall: wall, cmd: cmd, gameState: gameState)
                return
            }
        }
        applySteeringToCmd(steering.followPath(path, gameState: gameState, tolerance: tolerance), cmd: cmd)
    }

    /// Stops the tank, turns it toward `wall`, sets the gun range and fires
    /// when the gun points at the wall. Call this when a clear line of fire
    /// leads to `wall` and the tank is in range.
    func shoot(wall: TilePos, cmd: GSRobotCommandState, gameState: GSRobotGameState) {
        let dist = distance(gameState.tankposition, wall.vec2f)
        cmd.decelerate = true
        let diff = normalizeAngle(angleTo(from: gameState.tankposition, to: wall.vec2f) - gameState.tankangle)
        let turnThreshold = aiming.hitTolerance(distance: dist) / 2
        if diff > turnThreshold {
            cmd.left = true
        } else if diff < -turnThreshold {
            cmd.right = true
        }
        let aim = aiming.aimAtSolid(tile: wall, gameState: gameState)
        cmd.gunup = aim.gunup
        cmd.gundown = aim.gundown
        cmd.fire = aim.fire && countedShot(at: wall, gameState: gameState)
    }

    /// Returns true when the tank may fire a shell at `wall` now, and counts
    /// the shell. Call this only when the gun points at the wall.
    func countedShot(at wall: TilePos, gameState: GSRobotGameState) -> Bool {
        guard TakeParameters.active.countWallShells > 0 else { return true }
        if groundWork.wallShots?.wall != wall {
            NSLog("[Brain] Shooting the wall at (%d, %d) in state %@", wall.x, wall.y, "\(state)")
            groundWork.wallShots = WallShots(wall: wall, whole: world.tile(at: wall) == .wallTile)
        }
        let step = Int(gameState.tick)
        guard groundWork.wallShots!.mayFire(at: step) else { return false }
        if gameState.gunready {
            let flight = (distance(gameState.tankposition, wall.vec2f) - 0.5) / kShellVelocity
            groundWork.wallShots!.recordShot(at: step, flightSteps: Int(flight * Float(kTicksPerSec)) + 3)
        }
        return true
    }

    /// The distance along the path within which the builder lays road on a
    /// slow tile ahead.
    var roadAheadDistance: Float { 3.0 }

    /// Lays road on a river or rubble tile on `path` ahead of the tank, and
    /// brakes before a river tile until the road is down. River without a
    /// boat drains a shell and a mine every 15 ticks from a tank at a quarter
    /// of its speed on grass. Rubble and swamp slow the tank to the same
    /// speed.
    /// Returns true when the tank waits for the road.
    func roadAhead(on path: PathResult, cmd: GSRobotCommandState, gameState: GSRobotGameState) -> Bool {
        let params = TakeParameters.active
        guard params.riverRoads > 0 || params.rubbleRoads > 0, gameState.tankhasboat == 0 else { return false }
        let position = gameState.tankposition
        let tankTile = tilePosFromVec2f(position)
        // The waypoints ahead of the tank: from the nearest one on.
        guard let nearest = path.waypoints.indices.min(by: {
            distance(path.waypoints[$0].vec2f, position) < distance(path.waypoints[$1].vec2f, position)
        }) else { return false }
        func wanted(_ tile: TilePos) -> Bool {
            switch world.tile(at: tile) {
            case .riverTile: return params.riverRoads > 0
            case .rubbleTile, .swampTile:
                // With `frequentRoads`, only a tile that costs a lot gets the
                // road: one under pillbox fire, or one on a route that the
                // tank uses often.
                return params.rubbleRoads > 0
                    && (params.frequentRoads <= 0 || !world.pillsThreatening(tile).isEmpty
                        || Float(traffic.count(at: tile)) >= params.frequentRoads)
            default: return false
            }
        }
        let ahead = Array(path.waypoints[nearest...])
        // A slow tank on a river tile drains its shells and mines: the road
        // goes on its own tile too.
        let drains = world.tile(at: tankTile) == .riverTile && gameState.tankspeed <= kRubbleMaxSpeed
            && TakeParameters.active.roadUnderTank > 0 && !groundWork.failedRoads.contains(tankTile)
        guard let index = ahead.firstIndex(where: { ($0 != tankTile || drains) && wanted($0) }),
              distance(ahead[index].vec2f, position) <= roadAheadDistance else { return false }
        let tile = ahead[index]
        let rubble = world.tile(at: tile) != .riverTile
        // True when the tank brakes before the tile until the road is down.
        let waits = !rubble || params.rubbleRoads >= 2
        // A path that takes a boat crosses the water in the boat.
        if ahead.contains(where: { [.boatTile, .seaTile, .minedSeaTile].contains(world.tile(at: $0)) }) { return false }
        if gameState.builderstate == 2 {
            // The builder is out: wait before the tile while it may be the
            // road.
            if waits && gameState.buildertargetx == Int32(tile.x) && gameState.buildertargety == Int32(tile.y) {
                cmd.decelerate = true
                return true
            }
            return false
        }
        // An urgent river crossing uses the trees kept for a pillbox.
        let trees = gameState.tankpillcount > 0 && (rubble || !world.urgentCrossing) ? roadMinTrees : 2
        // A job that the builder has not started yet stays; ordering it again
        // would restart its check.
        let reason: String? = builderJob != nil ? "the builder has a job"
            : gameState.builderstate != 1 ? "the builder is out"
            : gameState.tanktrees < trees ? "too few trees"
            : cmd.buildercommand != .BUILDERNILL ? "the builder has another order"
            : groundWork.failedRoads.contains(tile) ? "a failed road"
            : !roadIsSafe(at: tile, from: position, gameState: gameState) ? "the builder is not safe"
            : !world.builderCanWalk(from: position, to: tile) ? "the builder cannot walk there"
            : nil
        // A river road without trees: the builder gets them from forest
        // near the tank first, and the tank waits. Each forest tile gives 4
        // trees, 2 road tiles.
        if reason == "too few trees", !rubble, params.bridgePaths > 0, gameState.builderstate == 1,
           cmd.buildercommand == .BUILDERNILL, builderJob == nil,
           let forest = world.nearestForest(to: tankTile, within: Int(builderReach)),
           !groundWork.failedRoads.contains(forest), builderIsSafe(at: forest), world.builderCanWalk(from: position, to: forest) {
            NSLog("[Brain] Builder: trees at (%d, %d) for the river road at (%d, %d)", forest.x, forest.y, tile.x, tile.y)
            builderJob = .road(tile: forest, before: world.tile(at: forest))
            cmd.buildercommand = .BUILDERTREE
            cmd.builderx = Int32(forest.x)
            cmd.buildery = Int32(forest.y)
            cmd.decelerate = true
            return true
        }
        if let reason {
            if !rubble, tile != groundWork.lastSkippedRoad {
                groundWork.lastSkippedRoad = tile
                NSLog("[Brain] No road on the river at (%d, %d): %@", tile.x, tile.y, reason)
            }
            return false
        }
        NSLog("[Brain] Builder: road ahead at (%d, %d) on %@", tile.x, tile.y,
              world.tile(at: tile) == .swampTile ? "swamp" : (rubble ? "rubble" : "river"))
        builderJob = .road(tile: tile, before: world.tile(at: tile))
        cmd.buildercommand = .BUILDERROAD
        cmd.builderx = Int32(tile.x)
        cmd.buildery = Int32(tile.y)
        guard waits else { return false }
        cmd.decelerate = true
        return true
    }

    /// Returns true when the builder can lay a road on `tile` ahead of the
    /// tank. A pillbox fires at the tank, not at the builder, so the range
    /// of a pillbox counts only while the tank is under fire.
    func roadIsSafe(at tile: TilePos, from position: Vec2f, gameState: GSRobotGameState) -> Bool {
        guard TakeParameters.active.roadInPillRange > 0 else { return builderIsSafe(at: tile, from: position) }
        let underFire = gameState.tick - lastHitTick <= roadHitTicks
        return !hazards.threatens(from: position, to: tile, world: world)
            && (!underFire || world.pillsThreatening(tile).isEmpty)
            && !world.enemyTanks.contains { distance($0.position, tile.vec2f) < builderEnemyDistance }
    }

    /// The ticks after a hit on the tank in which the builder does not lay
    /// roads in the range of a pillbox: 2 seconds.
    var roadHitTicks: Int32 { 100 }

    /// Returns the first wall on `path` that is within `wallLookAhead` tiles
    /// of the tank, or nil. Walls that the tank passed are rubble.
    /// Returns true when the tank must get across water fast: it goes to
    /// refuel, or it has little armour or few shells left. A river road may
    /// then use the trees that the brain keeps for later, as a last shell
    /// may go on a wall in the way to a base.
    func isUrgentCrossing(gameState: GSRobotGameState) -> Bool {
        state == .retreatingToRefuel || state == .escaping
            || gameState.tankarmor <= Int32(kMaxArmor / 3) || gameState.tankshells <= Int32(kLowShellsThreshold)
    }

    /// The nearest distance in tiles from which the tank shoots a mine: the
    /// blast also hurts a tank next to the mine.
    var mineShotMinDistance: Float { 2.2 }
    /// The farthest distance in tiles from which the tank shoots a mine on
    /// its path.
    var mineShotMaxDistance: Float { 5 }

    /// Stops the tank and shoots the next mine that it sees on `path`, out
    /// of the range of pillboxes, so that it drives over the crater and not
    /// over the mine. Returns true when the tank shoots. A tank nearer than
    /// `mineShotMinDistance` does not shoot.
    func shootMineAhead(on path: PathResult, cmd: GSRobotCommandState, gameState: GSRobotGameState) -> Bool {
        guard TakeParameters.active.avoidMines > 0, world.canClearMines else { return false }
        let position = gameState.tankposition
        guard let mine = path.waypoints.first(where: { BuilderHazards.isMined(world.tile(at: $0)) }),
              world.pillsThreatening(mine).isEmpty else { return false }
        let dist = distance(position, mine.vec2f)
        guard dist <= mineShotMaxDistance, world.shellPathIsClear(from: position, to: mine) else { return false }
        // Too near for a shot: the blast would hurt the tank too.
        if dist < mineShotMinDistance { return false }
        if mine != mineWork.lastShot {
            mineWork.lastShot = mine
            NSLog("[Brain] Shooting the mine at (%d, %d) on the path", mine.x, mine.y)
        }
        cmd.decelerate = true
        let turn = normalizeAngle(angleTo(from: position, to: mine.vec2f) - gameState.tankangle)
        let threshold = aiming.hitTolerance(distance: dist) / 2
        if turn > threshold { cmd.left = true } else if turn < -threshold { cmd.right = true }
        let aim = aiming.aimAtStationary(target: mine.vec2f, gameState: gameState)
        cmd.gunup = aim.gunup
        cmd.gundown = aim.gundown
        cmd.fire = aim.fire
        return true
    }

    func nextWall(on path: PathResult, gameState: GSRobotGameState) -> TilePos? {
        for waypoint in path.waypoints where world.isWall(at: waypoint) {
            return distance(gameState.tankposition, waypoint.vec2f) <= wallLookAhead ? waypoint : nil
        }
        return nil
    }


    /// Logs the tile when the tank drives on slow ground that its path does
    /// not cross, once for each tile: the steering left the path there.
    func noteSlowGroundOffPath(gameState: GSRobotGameState, tankTile: TilePos) {
        guard tankTile != lastSlowTile, gameState.tankhasboat == 0, world.tankSpeed(on: tankTile) < kGrassMaxSpeed,
              let path = route.path, !path.waypoints.contains(tankTile) else { return }
        lastSlowTile = tankTile
        let nearest = path.waypoints.min { $0.distance(to: tankTile) < $1.distance(to: tankTile) }
        NSLog("[Brain] Off the path on slow ground at (%d, %d) in the state %@, the nearest waypoint (%d, %d)",
              tankTile.x, tankTile.y, "\(state)", nearest?.x ?? -1, nearest?.y ?? -1)
    }
}
