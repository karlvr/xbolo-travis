//
//  Steering.swift
//  XBolo
//
//  Converts high-level navigation goals into low-level tank commands.
//

import Foundation
import BoloKit

// MARK: - Steering Output

struct SteeringOutput {
    var accelerate = false
    var decelerate = false
    var left = false
    var right = false
}

// MARK: - Steering Controller

/// The direction in which a tank turned last. For a target behind the tank, both
/// ways round take about as long: use this to keep the way that the tank
/// started, because a tank that changes between them never gets round.
struct TurnMemory {
    /// The ticks after which a turn does not count any more.
    let lifetime: Int32
    /// 1 for left, -1 for right, or 0 when the tank did not turn.
    private var direction: Float = 0
    private var tick: Int32 = 0

    init(lifetime: Int32) {
        self.lifetime = lifetime
    }

    /// Returns the direction of the last turn, or nil when there is none that
    /// still counts at the game tick `now`.
    func direction(at now: Int32) -> Float? {
        direction != 0 && now - tick <= lifetime ? direction : nil
    }

    /// Notes the turn of the game tick `now`.
    mutating func note(_ direction: Float, at now: Int32) {
        self.direction = direction
        tick = now
    }

    /// Forgets the last turn.
    mutating func forget() { direction = 0 }
}

class SteeringController {

    /// The distance in tiles at which the tank counts as arrived at a target.
    private let arrivalRadius: Float = 0.3

    /// The difference in radians between the heading and the direction to the
    /// target below which the tank does not turn. The tank has 16 headings, so
    /// this is half a step, and a little more: when the target is exactly
    /// between two headings, each of them must be good enough. Otherwise the
    /// tank turns back and forth between them and never drives.
    private let turnThreshold: Float = .pi / 16 * 1.03

    /// The difference in radians between the heading and the direction to the
    /// target above which the tank keeps the direction of its last turn. For a
    /// target exactly behind the tank, the shorter way round can change on
    /// each tick, and the tank would never turn away.
    private let keepTurnAngle: Float = .pi * 0.9

    /// The last turn to a target point.
    private var pointTurn = TurnMemory(lifetime: 2)
    /// The turn round to a path behind the tank that is in progress.
    private var turnRound = TurnMemory(lifetime: 5)

    /// Steer the tank toward a target position.
    /// Returns steering commands (accelerate/brake/turn).
    /// - Parameter stopAtTarget: True when the tank must stop at the target,
    ///   so it brakes when it needs the rest of the distance to stop. False
    ///   when the target is a point to drive through.
    /// Returns true when the tank is in a boat on water and `tile` is land, so
    /// driving to `tile` lands the tank. A tank lands only when it hits the
    /// shore faster than the shore push (1.5625 tiles/s), so it must not brake
    /// before a landing.
    func isLanding(at tile: TilePos, gameState: GSRobotGameState) -> Bool {
        guard let w = world else { return false }
        return w.hasBoat && w.isWaterTile(at: tilePosFromVec2f(gameState.tankposition))
            && !w.isWaterTile(at: tile)
    }

    func steerToward(target: Vec2f, gameState: GSRobotGameState, stopAtTarget: Bool = false) -> SteeringOutput {
        var output = SteeringOutput()
        let tankPos = gameState.tankposition

        let dist = distance(tankPos, target)
        if dist < arrivalRadius && stopAtTarget {
            // Close enough to the goal, just brake. A point to drive through
            // can be this close too, for example a waypoint that the wall
            // nudge moved toward the tank, so the tank does not stop for it.
            output.decelerate = true
            return output
        }

        // Calculate desired angle to target
        let desiredAngle = angleTo(from: tankPos, to: target)

        // The direction that the tank moves in (0-15)
        let currentAngle = headingToRadians(Int(gameState.tankheading))

        // Calculate angular difference
        let angleDiff = normalizeAngle(desiredAngle - currentAngle)

        // Turn toward the target, the shorter way round.
        let tick = gameState.tick
        var turn: Float = 0
        if abs(angleDiff) > turnThreshold {
            turn = (abs(angleDiff) > keepTurnAngle ? pointTurn.direction(at: tick) : nil) ?? (angleDiff > 0 ? 1 : -1)
        }
        pointTurn.note(turn, at: tick)
        output.left = turn > 0
        output.right = turn < 0

        // Accelerate if roughly facing target, brake if facing away
        let facingThreshold: Float = .pi / 3 // 60 degrees
        if abs(angleDiff) < facingThreshold {
            output.accelerate = true
            // Slow down near a goal when the tank still has to turn to it, so
            // it does not overshoot. A point to drive through keeps the speed.
            if stopAtTarget && dist < 2.0 && abs(angleDiff) > turnThreshold {
                output.accelerate = false
                output.decelerate = true
            }
        } else if abs(angleDiff) > .pi / 2 {
            // Facing away from target - brake and turn
            output.decelerate = true
        }

        // The tank keeps its speed until it brakes, so start to brake when
        // the stopping distance reaches the target, except for a landing.
        if stopAtTarget && output.accelerate
            && dist - arrivalRadius <= stoppingDistance(speed: gameState.tankspeed)
            && !isLanding(at: tilePosFromVec2f(target), gameState: gameState) {
            output.accelerate = false
            output.decelerate = true
        }

        return output
    }

    /// Reference to the world model for checking terrain near waypoints.
    var world: WorldModel?

    /// The index of the path segment that the tank followed last. It only
    /// moves forward, so on a U-shaped path the tank does not jump back to a
    /// segment that happens to be near.
    private var lastSegmentIdx = 0

    /// Reset path progress tracking (call when path changes).
    func resetPathProgress() {
        lastSegmentIdx = 0
    }

    /// The distance ahead along the path that the tank steers to, in tiles,
    /// near walls. It is small, so the tank keeps to the centre line of a
    /// corridor one tile wide.
    private let preciseLookahead: Float = 0.6

    /// The path tolerance for a goal that needs the exact path, such as a
    /// sortie to a firing spot, a wall take, an escape or a defence post.
    static let exactPath: Float = 0
    /// The path tolerance for plain travel. The tank moves only along its 16
    /// headings, so a path between two headings needs a change of heading now
    /// and then. Within this distance in tiles of the path, the tank keeps its
    /// heading, so the changes are rare and the straight runs long. The centre
    /// of the tank stays in the tiles of the path.
    static let travelTolerance: Float = 0.35

    /// Follows a path by steering to a point a short distance ahead of the
    /// tank along the line through the tile centres of the path. On open
    /// ground, the tank keeps its heading while it stays within `tolerance`
    /// tiles of the path and the heading points within one step of the aim
    /// point: use `exactPath` when the goal needs the exact path, and
    /// `travelTolerance` for plain travel. Near walls the tank follows the path
    /// exactly, whatever the tolerance.
    func followPath(_ path: PathResult, gameState: GSRobotGameState, tolerance: Float) -> SteeringOutput {
        let output = steerAlong(path, gameState: gameState, tolerance: tolerance)
        return keepTurningRound(output, path: path, gameState: gameState)
    }

    /// The angle in radians between the heading of the tank and its path above
    /// which the tank turns round.
    private let turnRoundAngle: Float = 0.6 * .pi

    /// Returns `output` with the turn that the tank started, while its path leads
    /// back behind it. Both ways round take about as long, so without this a
    /// tank on slow ground can change between them and never get round.
    private func keepTurningRound(_ output: SteeringOutput, path: PathResult, gameState: GSRobotGameState) -> SteeringOutput {
        let waypoints = path.waypoints
        guard gameState.tankhasboat == 0, waypoints.count > 1 else { return output }
        let next = waypoints[min(lastSegmentIdx + 2, waypoints.count - 1)].vec2f
        let angle = normalizeAngle(angleTo(from: gameState.tankposition, to: next) - gameState.tankangle)
        guard abs(angle) > turnRoundAngle, distance(next, gameState.tankposition) > 0.5 else {
            turnRound.forget()
            return output
        }
        let wanted: Float = output.left ? 1 : output.right ? -1 : 0
        let turn = turnRound.direction(at: gameState.tick) ?? wanted
        turnRound.note(turn, at: gameState.tick)
        guard turn != 0 else { return output }
        var kept = output
        kept.left = turn > 0
        kept.right = turn < 0
        return kept
    }

    /// Returns the keys along `path`, without a memory of the last turn.
    private func steerAlong(_ path: PathResult, gameState: GSRobotGameState, tolerance: Float) -> SteeringOutput {
        let tankPos = gameState.tankposition
        let waypoints = path.waypoints

        guard let last = waypoints.last else {
            return SteeringOutput(decelerate: true)
        }
        if waypoints.count == 1 {
            return steerToward(target: last.vec2f, gameState: gameState, stopAtTarget: true)
        }

        // Find the segment nearest to the tank, from the last segment on.
        var segment = min(lastSegmentIdx, waypoints.count - 2)
        var along: Float = 0
        var bestDistSq = Float.infinity
        let tankTile = tilePosFromVec2f(tankPos)
        for i in segment...min(waypoints.count - 2, segment + 6) {
            // The way back lies on the way out, so it does not count before
            // the tank has been at the tile where the path turns back.
            if i > segment, turnsBack(waypoints, at: i), tankTile != waypoints[i] { break }
            let (t, distSq) = project(tankPos, waypoints[i].vec2f, waypoints[i + 1].vec2f)
            // On a near tie, prefer the later segment.
            if distSq <= bestDistSq + 0.01 {
                segment = i
                along = t
                bestDistSq = distSq
            }
        }
        lastSegmentIdx = segment

        // The prediction stops the tank on the last tile. A base on the way
        // only needs a touch, so plain travel ends without that care.
        if Parameters.driving.predictsDriving,
           let output = predictedSteering(waypoints, from: segment, gameState: gameState,
                                              leastLength: tolerance == Self.exactPath ? 0.8 : 4) {
            return output
        }

        // Steer to the point that is `lookahead` tiles further along the path.
        let precise = needsPrecision(waypoints, from: segment)
        let lookahead = precise ? preciseLookahead : min(2.5, max(1.0, gameState.tankspeed * 0.8))
        var point = lerp(waypoints[segment].vec2f, waypoints[segment + 1].vec2f, along)
        var remaining = lookahead
        var index = segment + 1
        var isPathEnd = false
        while true {
            let next = waypoints[index].vec2f
            let length = distance(point, next)
            if length >= remaining {
                point = lerp(point, next, remaining / length)
                break
            }
            remaining -= length
            point = next
            if index < waypoints.count - 1, turnsBack(waypoints, at: index), tankTile != waypoints[index] { break }
            if index == waypoints.count - 1 {
                isPathEnd = true
                break
            }
            index += 1
        }

        var output = steerToward(target: point, gameState: gameState, stopAtTarget: isPathEnd)

        // On open ground, keep the heading while the tank stays within the
        // tolerance of the path and the heading points within one step of the
        // aim point. Near walls a narrow tolerance gave more changes, not
        // fewer.
        if tolerance > 0 && !precise && !isPathEnd && (output.left || output.right)
            && bestDistSq < tolerance * tolerance {
            let heading = headingToRadians(Int(gameState.tankheading))
            if abs(normalizeAngle(angleTo(from: tankPos, to: point) - heading)) <= .pi / 8 {
                output.left = false
                output.right = false
            }
        }

        // Near walls, brake when the tank cannot slow down to the speed of the
        // next corner before it reaches it. The tank keeps its speed when it
        // does not accelerate, so this applies also while it only turns. A
        // landing never brakes.
        if let corner = nextCorner(waypoints, from: segment, tankPos: tankPos),
           precise || (Parameters.driving.slowCornerBrake && hasSlowerGround(around: waypoints[corner.index])) {
            // On slow terrain the tank turns more slowly, so it must be slower
            // for the same corner.
            let turnRate = min(world?.turnRate(at: tilePosFromVec2f(tankPos)) ?? kRoadTurnRate,
                               world?.turnRate(at: waypoints[corner.index]) ?? kRoadTurnRate)
            let cornerSpeed = speedForTurn(corner.angle) * turnRate / kRoadTurnRate
            let speed = gameState.tankspeed
            let neededDistance = (speed * speed - cornerSpeed * cornerSpeed) / (2 * kTankAcceleration)
            let landing = (segment + 1...corner.index).contains { isLanding(at: waypoints[$0], gameState: gameState) }
            if speed > cornerSpeed && neededDistance >= corner.distance && !landing {
                output.accelerate = false
                output.decelerate = true
            }
        }

        return output
    }

    /// Returns the keys that bring the tank furthest along the path, or nil
    /// where `DrivePredictor` does not apply: in a boat, with less than
    /// `leastLength` tiles of the path left, where the path turns back, and before water or a tile that stops
    /// the tank.
    private func predictedSteering(_ waypoints: [TilePos], from segment: Int,
                                   gameState: GSRobotGameState, leastLength: Float) -> SteeringOutput? {
        guard let world, gameState.tankhasboat == 0 else { return nil }
        let end = min(waypoints.count - 1, segment + DrivePredictor.waypointsAhead)
        var length = distance(gameState.tankposition, waypoints[segment + 1].vec2f)
        for i in (segment + 1)...end {
            if world.isWaterTile(at: waypoints[i]) || world.tankSpeed(on: waypoints[i]) <= 0 { return nil }
            if i < end {
                if turnsBack(waypoints, at: i) { return nil }
                length += distance(waypoints[i].vec2f, waypoints[i + 1].vec2f)
            }
        }
        guard length > leastLength else { return nil }
        let onPath = Set(waypoints[segment...end])
        let predictor = DrivePredictor(waypoints: waypoints, from: segment, position: gameState.tankposition) { tile in
            var ground = DrivePredictor.Ground(speed: world.tankSpeed(on: tile), turnRate: world.turnRate(at: tile))
            if world.isDeepWater(at: tile) {
                ground.speed = kRubbleMaxSpeed
                ground.penalty = 10
            } else if !onPath.contains(tile) {
                if BuilderHazards.isMined(world.tile(at: tile)) { ground.penalty = 1 }
                if world.isWaterTile(at: tile) { ground.penalty = 0.1 }
            }
            return ground
        }
        let keys = predictor.bestKeys(for: DrivePredictor.Tank(position: gameState.tankposition,
                                                               angle: gameState.tankangle,
                                                               turnSpeed: gameState.tankturnspeed,
                                                               speed: gameState.tankspeed))
        return SteeringOutput(accelerate: keys.accelerate, decelerate: keys.brake, left: keys.turn > 0, right: keys.turn < 0)
    }

    /// Returns true when a tile next to `tile` is water or slower than
    /// `tile`: a tank that runs wide at a corner there loses speed.
    private func hasSlowerGround(around tile: TilePos) -> Bool {
        guard let world else { return false }
        let speed = world.tankSpeed(on: tile)
        return (-1...1).contains { dy in (-1...1).contains { dx in
            let next = TilePos(x: tile.x + dx, y: tile.y + dy)
            return (dx != 0 || dy != 0) && (world.isWaterTile(at: next) || world.tankSpeed(on: next) < speed)
        } }
    }

    /// Returns true when the path turns back at the waypoint `index`, by more
    /// than 90 degrees. A path does so when it fetches a boat, for example.
    private func turnsBack(_ waypoints: [TilePos], at index: Int) -> Bool {
        let a = waypoints[index - 1], b = waypoints[index], c = waypoints[index + 1]
        return (b.x - a.x) * (c.x - b.x) + (b.y - a.y) * (c.y - b.y) < 0
    }

    /// Returns the speed in tiles per second at which the tank can make a
    /// turn of `angle` radians near walls. At the road turn rate (2.5 rad/s)
    /// a tank at speed v turns on a radius of v / 2.5 tiles. A corridor one
    /// tile wide leaves a radius of about 0.6 tiles for a right angle, so
    /// about 1.5 tiles per second.
    private func speedForTurn(_ angle: Float) -> Float {
        if angle < .pi / 8 { return kRoadMaxSpeed }
        if angle < .pi / 3 { return 2.5 }
        if angle < .pi * 2 / 3 { return 1.5 }
        return 0.8
    }

    /// Returns the next corner of the path after `segment`: the index of its
    /// waypoint, the distance from the tank along the path, and the angle of
    /// the turn. Only the next 4 waypoints count.
    private func nextCorner(_ waypoints: [TilePos], from segment: Int, tankPos: Vec2f) -> (index: Int, distance: Float, angle: Float)? {
        var dist = distance(tankPos, waypoints[segment + 1].vec2f)
        let lastIndex = min(waypoints.count - 2, segment + 4)
        guard segment + 1 <= lastIndex else { return nil }
        for i in (segment + 1)...lastIndex {
            let a = waypoints[i - 1], b = waypoints[i], c = waypoints[i + 1]
            let inAngle = atan2f(Float(b.y - a.y), Float(b.x - a.x))
            let outAngle = atan2f(Float(c.y - b.y), Float(c.x - b.x))
            let turn = abs(normalizeAngle(outAngle - inAngle))
            if turn > 0.01 {
                return (i, dist, turn)
            }
            dist += distance(b.vec2f, c.vec2f)
        }
        return nil
    }

    /// Returns true when the next few waypoints from `segment` are next to a
    /// wall or another impassable tile, or, in a boat, next to land. There the
    /// tank must keep to the centre line.
    private func needsPrecision(_ waypoints: [TilePos], from segment: Int) -> Bool {
        guard let w = world else { return false }
        let slowEdges = Parameters.driving.slowEdgePrecision
        for i in segment...min(waypoints.count - 1, segment + 3) {
            let wp = waypoints[i]
            let speed = w.tankSpeed(on: wp)
            for dy in -1...1 {
                for dx in -1...1 where dx != 0 || dy != 0 {
                    let neighbor = TilePos(x: wp.x + dx, y: wp.y + dy)
                    if w.movementCost(at: neighbor) == nil { return true }
                    // A corner cut onto much slower ground costs more than the
                    // corner.
                    if slowEdges && w.tankSpeed(on: neighbor) < speed * 0.6 { return true }
                    if w.hasBoat && w.isWaterTile(at: wp) && !w.isWaterTile(at: neighbor) { return true }
                }
            }
        }
        return false
    }

    /// Returns the position of `p` along the segment from `a` to `b`, from 0
    /// to 1, and the squared distance from `p` to that point.
    private func project(_ p: Vec2f, _ a: Vec2f, _ b: Vec2f) -> (t: Float, distSq: Float) {
        let abx = b.x - a.x, aby = b.y - a.y
        let lengthSq = abx * abx + aby * aby
        var t: Float = 0
        if lengthSq > 0 {
            t = min(max(((p.x - a.x) * abx + (p.y - a.y) * aby) / lengthSq, 0), 1)
        }
        let q = Vec2f(x: a.x + abx * t, y: a.y + aby * t)
        return (t, distanceSquared(p, q))
    }

    /// Returns the point at fraction `t` of the way from `a` to `b`.
    private func lerp(_ a: Vec2f, _ b: Vec2f, _ t: Float) -> Vec2f {
        return Vec2f(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }
}
