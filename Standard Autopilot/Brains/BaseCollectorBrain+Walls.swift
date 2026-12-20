//
//  BaseCollectorBrain+Walls.swift
//  Standard Autopilot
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

extension BaseCollectorBrain {

    // MARK: - Walls

    /// The shells that the tank needs to plan a path through walls.
    var wallBreakMinShells: Int32 { 10 }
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
                    wallPressTick = tickCount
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
        if wallShots?.wall != wall {
            wallShots = WallShots(wall: wall, whole: world.tile(at: wall) == .wallTile)
        }
        let step = Int(gameState.tick)
        guard wallShots!.mayFire(at: step) else { return false }
        if gameState.gunready {
            let flight = (distance(gameState.tankposition, wall.vec2f) - 0.5) / kShellVelocity
            wallShots!.recordShot(at: step, flightSteps: Int(flight * Float(kTicksPerSec)) + 3)
        }
        return true
    }

    /// The distance along the path within which the builder lays road on a
    /// slow tile ahead.
    var roadAheadDistance: Float { 3.0 }

    /// Lays road on a river or rubble tile on `path` ahead of the tank, and
    /// brakes before a river tile until the road is down. River without a
    /// boat drains a shell and a mine every 15 ticks from a tank at a quarter
    /// of its speed on grass. Rubble slows the tank to the same speed.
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
            case .rubbleTile: return params.rubbleRoads > 0
            default: return false
            }
        }
        let ahead = Array(path.waypoints[nearest...])
        guard let index = ahead.firstIndex(where: { $0 != tankTile && wanted($0) }),
              distance(ahead[index].vec2f, position) <= roadAheadDistance else { return false }
        let tile = ahead[index]
        let rubble = world.tile(at: tile) == .rubbleTile
        // True when the tank brakes before the tile until the road is down.
        let waits = !rubble || params.rubbleRoads >= 2
        // A path that takes a boat crosses the water in the boat.
        if ahead.contains(where: { [.boatTile, .seaTile, .minedSeaTile].contains(world.tile(at: $0)) }) { return false }
        // A tank at speed keeps its speed over one river tile, and the
        // engine drains only a slow tank. So one river tile between land or
        // road needs no road.
        let run = ahead[index...].prefix { world.tile(at: $0) == .riverTile }.count
        let before = index > 0 ? world.tile(at: ahead[index - 1]) : world.tile(at: tankTile)
        if !rubble && run < 2 && before != .riverTile && gameState.tankspeed > 1.5 { return false }
        if gameState.builderstate == 2 {
            // The builder is out: wait before the tile while it may be the
            // road.
            if waits && gameState.buildertargetx == Int32(tile.x) && gameState.buildertargety == Int32(tile.y) {
                cmd.decelerate = true
                return true
            }
            return false
        }
        let trees = gameState.tankpillcount > 0 ? roadMinTrees : 2
        guard gameState.builderstate == 1, gameState.tanktrees >= trees, cmd.buildercommand == .BUILDERNILL,
              !failedRoads.contains(tile), builderIsSafe(at: tile, from: position),
              world.builderCanWalk(from: position, to: tile) else { return false }
        NSLog("[Brain] Builder: road ahead at (%d, %d) on %@", tile.x, tile.y, rubble ? "rubble" : "river")
        builderJob = .road(tile: tile, before: world.tile(at: tile))
        cmd.buildercommand = .BUILDERROAD
        cmd.builderx = Int32(tile.x)
        cmd.buildery = Int32(tile.y)
        guard waits else { return false }
        cmd.decelerate = true
        return true
    }

    /// Returns the first wall on `path` that is within `wallLookAhead` tiles
    /// of the tank, or nil. Walls that the tank passed are rubble.
    func nextWall(on path: PathResult, gameState: GSRobotGameState) -> TilePos? {
        for waypoint in path.waypoints where world.isWall(at: waypoint) {
            return distance(gameState.tankposition, waypoint.vec2f) <= wallLookAhead ? waypoint : nil
        }
        return nil
    }

}
