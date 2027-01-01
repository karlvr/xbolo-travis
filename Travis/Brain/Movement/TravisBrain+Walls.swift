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
    /// The tiles where the builder could not build, for a while.
    var failedRoads = Cooldowns<TilePos>()
    /// The forest tiles where the builder could not get trees, for a while.
    var failedTrees = Cooldowns<TilePos>()
}

extension TravisBrain {

    // MARK: - Tiles where the builder failed

    /// The steps for which the brain leaves a tile alone after the builder
    /// failed there: 5 minutes. What stopped the builder, such as a wall or an
    /// enemy tank, can be gone later.
    private var failedTilePause: Int { 300 * kTicksPerSec }

    /// Returns true when the builder could not build on `tile` a short time ago.
    func roadFails(at tile: TilePos) -> Bool { groundWork.failedRoads.isPaused(tile, at: tickCount) }

    /// Returns true when the builder could not get trees from `tile` a short
    /// time ago.
    func treesFail(at tile: TilePos) -> Bool { groundWork.failedTrees.isPaused(tile, at: tickCount) }

    /// Notes that the builder could not build on `tile`.
    func noteFailedRoad(at tile: TilePos) { groundWork.failedRoads.pause(tile, for: failedTilePause, at: tickCount) }

    /// Notes that the builder could not get trees from `tile`.
    func noteFailedTrees(at tile: TilePos) { groundWork.failedTrees.pause(tile, for: failedTilePause, at: tickCount) }

    // MARK: - Deep water

    /// The distance in tiles that the tank keeps from deep water, beyond its
    /// stopping distance.
    private var deepWaterMargin: Float { 0.3 }

    /// Brakes a tank without a boat that would otherwise slide into deep water,
    /// where it drowns. The tank turns on while it brakes, and drives on when its
    /// way is clear. Call this when the drive commands of the step are complete.
    func brakeBeforeDeepWater(cmd: GSRobotCommandState) {
        guard Parameters.driving.brakesBeforeDeepWater, gameState.tankhasboat == 0 else { return }
        let reach = stoppingDistance(speed: gameState.tankspeed) + deepWaterMargin
        let slidesIn = stride(from: Float(0.1), through: reach, by: 0.1).contains {
            world.isDeepWater(at: tilePosFromVec2f(pointAhead(tiles: $0)))
        }
        guard slidesIn else { return }
        cmd.accelerate = false
        cmd.decelerate = true
    }

    // MARK: - Walls

    /// The shells that the tank needs to plan a path through walls.
    var wallBreakMinShells: Int32 {
        // With `duelWallShells`, a tank with an enemy in the game keeps its
        // shells for pillboxes and drives round walls.
        let duel = Parameters.fights.duelWallShells
        return duel > 0 && world.hasOpponents ? max(10, Int32(duel))
            : world.shellsArePlentiful ? 5 : 10
    }

    /// Returns true when a base near gives the tank the shells back that it
    /// spends on walls: a neutral or friendly base within
    /// `Parameters.walls.plentifulBaseTiles` tiles, with the shells for a full
    /// tank and outside the range of hostile pillboxes. Neutral bases are full.
    func hasPlentifulShells() -> Bool {
        let reach = Parameters.walls.plentifulBaseTiles
        guard reach > 0 else { return false }
        return world.bases.contains { base in
            base.ownership != .hostile && base.pos.floatDistance(to: tankTile) <= reach
                && (base.ownership == .neutral || stocksOf(base, at: gameTick).shells >= Float(kMaxShells))
                && world.pillsInRange(base.pos).isEmpty
        }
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
    func followPathBreakingWalls(_ path: PathResult, cmd: GSRobotCommandState,
                                 tolerance: Float) {
        if roadAhead(on: path, cmd: cmd) { return }
        if shootMineAhead(on: path, cmd: cmd) { return }
        if let wall = nextWall(on: path) {
            let dist = distance(gameState.tankposition, wall.vec2f)
            let clear = gameState.tankhasboat == 0 && world.shellPathIsClear(from: gameState.tankposition, to: wall)
            if Parameters.driving.driveThroughWalls {
                // Fire on the way in. Driving into the wall does no harm:
                // the tank only turns to it when it stands against the wall
                // and does not point at it.
                if clear && dist <= wallStopDistance {
                    // A tank that presses against the wall that it shoots
                    // is not stuck. Without a clear shot it is.
                    groundWork.wallPressTick = tickCount
                }
                if clear && dist <= wallStopDistance && gameState.tankspeed < 0.3 {
                    shoot(wall: wall, cmd: cmd)
                    return
                }
                applySteeringToCmd(steering.followPath(path, gameState: gameState, tolerance: tolerance), cmd: cmd)
                if clear {
                    let aim = aiming.aimAtSolid(tile: wall, gameState: gameState)
                    cmd.gunup = aim.gunup
                    cmd.gundown = aim.gundown
                    cmd.fire = aim.fire && countedShot(at: wall)
                }
                return
            }
            if dist <= wallShootDistance && clear {
                shoot(wall: wall, cmd: cmd)
                return
            }
        }
        applySteeringToCmd(steering.followPath(path, gameState: gameState, tolerance: tolerance), cmd: cmd)
    }

    /// Follows `path` with the path `tolerance` of `SteeringController`, and
    /// lays the roads that the path needs. The planner prices a river tile as
    /// one that gets a road, so a drive that does not shoot walls uses this.
    func followPathOverRoads(_ path: PathResult, cmd: GSRobotCommandState, tolerance: Float) {
        if Parameters.roads.roadsOnAllDrives, roadAhead(on: path, cmd: cmd) { return }
        applySteeringToCmd(steering.followPath(path, gameState: gameState, tolerance: tolerance), cmd: cmd)
    }

    /// Gets a tank out of river water, which drains its shells and mines: the
    /// builder lays a road under it, and a tank that stands still without one
    /// drives to dry ground. Call this when the commands of the step are
    /// complete but for the dodge of shells.
    func leaveWater(cmd: GSRobotCommandState) {
        guard Parameters.roads.leaveWater, gameState.tankhasboat == 0, world.tile(at: tankTile) == .riverTile,
              gameState.tankspeed <= kRubbleMaxSpeed, builderJob == nil else { return }
        if gameState.builder == .inTank, cmd.buildercommand == .BUILDERNILL, stocks.trees >= 2,
           !roadFails(at: tankTile), roadIsSafe(at: tankTile, from: gameState.tankposition) {
            NSLog("[Brain] Builder: road under the tank at (%d, %d) in the river", tankTile.x, tankTile.y)
            builderJob = .road(tile: tankTile, before: world.tile(at: tankTile))
            cmd.sendBuilder(.BUILDERROAD, to: tankTile)
            return
        }
        let stands = cmd.decelerate && !cmd.accelerate && !cmd.left && !cmd.right && !cmd.fire
        guard stands, !state.isUnderPillFire, let dry = world.nearestDryTile(to: tankTile) else { return }
        applySteeringToCmd(steering.steerToward(target: dry.vec2f, gameState: gameState, stopAtTarget: true), cmd: cmd)
    }

    /// Stops the tank, turns it toward `wall`, sets the gun range and fires
    /// when the gun points at the wall. Call this when a clear line of fire
    /// leads to `wall` and the tank is in range.
    func shoot(wall: TilePos, cmd: GSRobotCommandState) {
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
        cmd.fire = aim.fire && countedShot(at: wall)
    }

    /// Returns true when the tank may fire a shell at `wall` now, and counts
    /// the shell. Call this only when the gun points at the wall.
    func countedShot(at wall: TilePos) -> Bool {
        guard Parameters.walls.countWallShells else { return true }
        if groundWork.wallShots?.wall != wall {
            NSLog("[Brain] Shooting the wall at (%d, %d) in state %@", wall.x, wall.y, "\(state.kind)")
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
    func roadAhead(on path: PathResult, cmd: GSRobotCommandState) -> Bool {
        guard Parameters.roads.riverRoads || Parameters.roads.rubbleRoads > 0, gameState.tankhasboat == 0 else { return false }
        let position = gameState.tankposition
        let tankTile = tilePosFromVec2f(position)
        // The waypoints ahead of the tank: from the nearest one on.
        guard let nearest = path.waypoints.indices.min(by: {
            distance(path.waypoints[$0].vec2f, position) < distance(path.waypoints[$1].vec2f, position)
        }) else { return false }
        func wanted(_ tile: TilePos) -> Bool {
            switch world.tile(at: tile) {
            case .riverTile: return Parameters.roads.riverRoads
            case .rubbleTile, .swampTile:
                // With `frequentRoads`, only a tile that costs a lot gets the
                // road: one under pillbox fire, or one on a route that the
                // tank uses often.
                return Parameters.roads.rubbleRoads > 0
                    && (Parameters.roads.frequentRoads <= 0 || !world.pillsThreatening(tile).isEmpty
                        || Float(traffic.count(at: tile)) >= Parameters.roads.frequentRoads)
            default: return false
            }
        }
        let ahead = Array(path.waypoints[nearest...])
        // A slow tank on a river tile drains its shells and mines: the road
        // goes on its own tile too.
        let drains = world.tile(at: tankTile) == .riverTile && gameState.tankspeed <= kRubbleMaxSpeed
            && Parameters.roads.roadUnderTank && !roadFails(at: tankTile)
        guard let index = ahead.firstIndex(where: { ($0 != tankTile || drains) && wanted($0) }),
              distance(ahead[index].vec2f, position) <= (world.tile(at: ahead[index]) == .riverTile
                                                            ? riverRoadDistance : roadAheadDistance) else { return false }
        let tile = ahead[index]
        let rubble = world.tile(at: tile) != .riverTile
        // True when the tank brakes before the tile until the road is down.
        let waits = !rubble || Parameters.roads.rubbleRoads >= 2
        // A path that takes a boat crosses the water in the boat.
        if ahead.contains(where: { [.boatTile, .seaTile, .minedSeaTile].contains(world.tile(at: $0)) }) { return false }
        if gameState.builder == .outside {
            // The builder is out: wait before the tile while it may be the
            // road.
            if waits && gameState.buildertargetx == Int32(tile.x) && gameState.buildertargety == Int32(tile.y) {
                return brakes(before: tile, cmd: cmd)
            }
            return false
        }
        // An urgent river crossing uses the trees kept for a pillbox.
        let trees = stocks.pills > 0 && (rubble || !world.urgentCrossing) ? roadMinTrees : 2
        // A job that the builder has not started yet stays; ordering it again
        // would restart its check.
        let reason: String? = builderJob != nil ? "the builder has a job"
            : gameState.builder != .inTank ? "the builder is out"
            : stocks.trees < trees ? "too few trees"
            : cmd.buildercommand != .BUILDERNILL ? "the builder has another order"
            : roadFails(at: tile) ? "a failed road"
            : !roadIsSafe(at: tile, from: position) ? "the builder is not safe"
            : !world.builderCanWalk(from: position, to: tile) ? "the builder cannot walk there"
            : nil
        // A river road without trees: the builder gets them from forest
        // near the tank first, and the tank waits. Each forest tile gives 4
        // trees, 2 road tiles.
        if reason == "too few trees", !rubble, Parameters.roads.bridgePaths, gameState.builder == .inTank,
           cmd.buildercommand == .BUILDERNILL, builderJob == nil,
           let forest = world.nearestForest(to: tankTile, within: Int(builderReach)),
           !treesFail(at: forest), builderIsSafe(at: forest), world.builderCanWalk(from: position, to: forest) {
            NSLog("[Brain] Builder: trees at (%d, %d) for the river road at (%d, %d)", forest.x, forest.y, tile.x, tile.y)
            builderJob = .road(tile: forest, before: world.tile(at: forest))
            cmd.sendBuilder(.BUILDERTREE, to: forest)
            return brakes(before: tile, cmd: cmd)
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
        cmd.sendBuilder(.BUILDERROAD, to: tile)
        return waits && brakes(before: tile, cmd: cmd)
    }

    /// The distance in tiles from the tank to a river tile at which the builder
    /// goes out for the road: the builder is faster than a tank on grass, so
    /// the road can be down before the tank is there.
    var riverRoadDistance: Float { Parameters.roads.drivesToBridges ? 6 : roadAheadDistance }

    /// The distance in tiles that the tank keeps from the edge of a tile that
    /// it stops before.
    private var brakeMargin: Float { 0.4 }

    /// Returns true when the tank must brake now to stop before `tile`. With
    /// `Parameters.roads.drivesToBridges` false, it always must.
    func mustBrake(before tile: TilePos) -> Bool {
        guard Parameters.roads.drivesToBridges else { return true }
        // The tile reaches half a tile from its centre, along either axis.
        let position = gameState.tankposition
        let gap = max(abs(tile.vec2f.x - position.x), abs(tile.vec2f.y - position.y)) - 0.5
        return gap <= stoppingDistance(speed: gameState.tankspeed) + brakeMargin
    }

    /// Brakes when the tank must stop before `tile` now. Returns true when it
    /// brakes, and false when the tank drives on.
    private func brakes(before tile: TilePos, cmd: GSRobotCommandState) -> Bool {
        guard mustBrake(before: tile) else { return false }
        cmd.decelerate = true
        return true
    }

    /// Returns true when the builder can lay a road on `tile` ahead of the
    /// tank. A pillbox fires at the tank, not at the builder, so the range
    /// of a pillbox counts only while the tank is under fire.
    func roadIsSafe(at tile: TilePos, from position: Vec2f) -> Bool {
        guard Parameters.roads.roadInPillRange else { return builderIsSafe(at: tile, from: position) }
        let underFire = gameState.tick - lastHitTick <= roadHitTicks
        return !hazards.threatens(from: position, to: tile, world: world)
            && (!underFire || world.pillsThreatening(tile).isEmpty)
            && !world.enemyTanks.contains { distance($0.position, tile.vec2f) < builderEnemyDistance }
    }

    /// The ticks after a hit on the tank in which the builder does not lay
    /// roads in the range of a pillbox: 2 seconds.
    var roadHitTicks: Int32 { 100 }

    /// Returns true when the tank must get across water fast: it goes to
    /// refuel, or it has little armour or few shells left. A river road may
    /// then use the trees that the brain keeps for later, as a last shell
    /// may go on a wall in the way to a base.
    func isUrgentCrossing() -> Bool {
        state.kind == .retreatingToRefuel || state.kind == .escaping
            || stocks.armour <= Int32(kMaxArmor / 3) || stocks.shells <= Int32(kLowShellsThreshold)
    }

    /// The distance in tiles from an enemy tank within which the tank does not
    /// wade through a river.
    var wadeEnemyDistance: Float { 14 }

    /// Returns the conditions for a way through rivers, or nil when the tank does
    /// not take one. A tank that gets away with carried pillboxes gives up its
    /// shells for the shorter way: the pillboxes are worth more.
    func wadingForEscape() -> WorldModel.Wading? {
        guard Parameters.paths.wadesWithPills, stocks.pills > 0, fightOrFlight.threat == nil,
              state.kind == .retreatingToRefuel || state.kind == .escaping else { return nil }
        let hot = world.pills.filter {
            $0.ownership == .hostile && $0.armorLevel > 0
                && pillHeat.fireInterval(of: $0.number) < PillHeatTracker.calmInterval
        }
        return WorldModel.Wading(hotPills: Set(hot.map(\.number)), enemyDistance: wadeEnemyDistance)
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
    func shootMineAhead(on path: PathResult, cmd: GSRobotCommandState) -> Bool {
        guard Parameters.paths.avoidMines, world.canClearMines else { return false }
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
        if aim.fire { world.noteMineShot(at: mine, tick: Int(gameState.tick)) }
        return true
    }

    func nextWall(on path: PathResult) -> TilePos? {
        for waypoint in path.waypoints where world.isWall(at: waypoint) {
            return distance(gameState.tankposition, waypoint.vec2f) <= wallLookAhead ? waypoint : nil
        }
        return nil
    }


    /// Logs the tile when the tank drives on slow ground that its path does
    /// not cross, once for each tile: the steering left the path there.
    func noteSlowGroundOffPath() {
        guard tankTile != lastSlowTile, gameState.tankhasboat == 0, world.tankSpeed(on: tankTile) < kGrassMaxSpeed,
              let path = route.path, !path.waypoints.contains(tankTile) else { return }
        lastSlowTile = tankTile
        let nearest = path.waypoints.min { $0.distance(to: tankTile) < $1.distance(to: tankTile) }
        NSLog("[Brain] Off the path on slow ground at (%d, %d) in the state %@, the nearest waypoint (%d, %d)",
              tankTile.x, tankTile.y, "\(state.kind)", nearest?.x ?? -1, nearest?.y ?? -1)
    }
}
