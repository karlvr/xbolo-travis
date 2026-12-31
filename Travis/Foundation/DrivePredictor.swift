//
//  DrivePredictor.swift
//  Travis
//
//  Predicts how a tank drives along a path, to choose the fastest line.
//

import Foundation

/// Chooses the keys that bring a tank furthest along its path.
///
/// The predictor moves a copy of the tank as the game moves it, for each of
/// several ways to drive: how far ahead the tank aims, and how long it brakes
/// first. It takes the way after which the tank needs the least time for the
/// rest of the path. A tank that hits a wall slides along it and keeps its
/// speed, so the fastest line can lean on a wall.
///
/// Near the end of the path, the way that stops the tank there soonest wins.
/// Use it on land: it does not predict boats.
struct DrivePredictor {

    /// What the tank meets on a tile.
    struct Ground {
        /// The top speed in tiles per second, or 0 on a tile that stops the tank.
        var speed: Float
        /// The turn rate in radians per second.
        var turnRate: Float
        /// The time in seconds that a tick on this tile costs more than its
        /// duration, for example in water.
        var penalty: Float = 0
        /// True when a tank does not enter the tile, and slides along it.
        var isSolid: Bool { speed <= 0 }
    }

    /// The state of the tank that the game changes on each tick.
    struct Tank {
        var position: Vec2f
        /// The angle in radians, which the tank turns continuously.
        var angle: Float
        /// The turn rate in radians per second, positive to the left.
        var turnSpeed: Float
        var speed: Float
    }

    /// The keys of one tick.
    struct Keys {
        var accelerate = false
        var brake = false
        /// 1 for left, -1 for right, 0 for no turn.
        var turn: Float = 0
    }

    /// The part of the path ahead: tile centres, with the time that the tank
    /// needs from each of them to the last one.
    private let points: [Vec2f]
    private let timeFrom: [Float]
    /// The length of the path in tiles from each of the points to the last one.
    private let lengthFrom: [Float]
    /// True when the last point is the end of the path, where the tank stops.
    private let endsPath: Bool
    /// The ground around the tank, row by row, from the tile `origin`.
    private let ground: [Ground]
    private let origin: TilePos

    /// The tiles around the tank whose ground counts, to each side.
    private static let reach = 8
    private static let width = 2 * reach + 1
    /// The ticks that the prediction looks ahead.
    private static let horizon = 64
    /// The waypoints ahead that count: more than a tank drives over the horizon.
    static let waypointsAhead = 12
    /// The distance in tiles from the end of the path at which the tank has
    /// arrived, and the speed below which it counts as stopped there.
    static let arrivalDistance: Float = 0.3
    private static let arrivalSpeed: Float = 0.6

    /// The distances ahead along the path, in tiles, to which a way to drive aims.
    private static let aims: [Float] = [0.6, 1.0, 1.5, 2.2]
    /// The ticks for which a way to drive brakes before it accelerates.
    private static let brakes = [0, 8, 18, 32]
    /// The time in seconds that a way to drive costs more when it turns against
    /// the present turn. For a goal behind the tank, both ways round take the
    /// same time, and without this cost the tank changes between them on each
    /// tick and never turns.
    private static let turnBackCost: Float = 0.15
    /// The radius of a tank against walls, in tiles.
    private static let tankRadius: Float = 0.375
    private static let angularAcceleration: Float = 4 * .pi
    /// The difference in radians from the aim below which the tank does not
    /// turn: half a heading step, and a little more.
    private static let turnThreshold: Float = .pi / 16 * 1.03
    private static let directions: [Vec2f] = (0..<16).map { i in
        let angle = Float(i) * .pi / 8
        return Vec2f(x: cosf(angle), y: -sinf(angle))
    }

    /// Reads the ground around `position` and the path from the waypoint
    /// `segment` on.
    init(waypoints: [TilePos], from segment: Int, position: Vec2f, groundAt: (TilePos) -> Ground) {
        let tile = tilePosFromVec2f(position)
        origin = TilePos(x: tile.x - Self.reach, y: tile.y - Self.reach)
        var ground: [Ground] = []
        ground.reserveCapacity(Self.width * Self.width)
        for y in 0..<Self.width {
            for x in 0..<Self.width {
                ground.append(groundAt(TilePos(x: origin.x + x, y: origin.y + y)))
            }
        }
        self.ground = ground
        let ahead = waypoints[segment...min(waypoints.count - 1, segment + Self.waypointsAhead)]
        points = ahead.map { $0.vec2f }
        endsPath = segment + Self.waypointsAhead >= waypoints.count - 1
        var times = [Float](repeating: 0, count: points.count)
        var lengths = times
        let speeds = ahead.map { max(groundAt($0).speed, kRubbleMaxSpeed) }
        for i in stride(from: points.count - 2, through: 0, by: -1) {
            lengths[i] = lengths[i + 1] + distance(points[i], points[i + 1])
            times[i] = times[i + 1] + distance(points[i], points[i + 1]) * 0.5 * (1 / speeds[i] + 1 / speeds[i + 1])
        }
        timeFrom = times
        lengthFrom = lengths
    }

    /// Returns the keys for the next tick.
    func bestKeys(for tank: Tank) -> Keys {
        var best = Keys(accelerate: true)
        var bestTime = Float.infinity
        for brake in Self.brakes where brake == 0 || tank.speed > kRubbleMaxSpeed {
            for aim in Self.aims {
                var (keys, time) = drive(tank, aim: aim, brake: brake, limit: bestTime)
                if keys.turn * tank.turnSpeed < 0 { time += Self.turnBackCost }
                // On a near tie, the earlier way brakes less.
                if time < bestTime - 0.005 {
                    best = keys
                    bestTime = time
                }
            }
        }
        return best
    }

    /// Returns the first keys of a way to drive, and the time in seconds that
    /// the tank needs from now to the last point.
    private func drive(_ start: Tank, aim: Float, brake: Int, limit: Float) -> (Keys, Float) {
        var tank = start
        var first: Keys?
        var segment = 0
        var penalty: Float = 0
        for tick in 0..<Self.horizon {
            let place = progress(of: tank.position, from: segment)
            segment = place.segment
            let target = point(aim, beyond: place.along, in: segment)
            let heading = Self.heading(tank.angle)
            let toTarget = atan2f(-(target.y - tank.position.y), target.x - tank.position.x)
            let turn = normalizeAngle(toTarget - Float(heading) * .pi / 8)
            var keys = Keys()
            if abs(turn) > Self.turnThreshold { keys.turn = turn > 0 ? 1 : -1 }
            let rest = lengthFrom[segment] + (lengthFrom[segment + 1] - lengthFrom[segment]) * place.along
            if endsPath {
                let end = distance(tank.position, points[points.count - 1])
                if end < Self.arrivalDistance, tank.speed < Self.arrivalSpeed, let first {
                    return (first, Float(tick - Self.horizon) / Float(kTicksPerSec) + penalty)
                }
                if max(rest, end) - Self.arrivalDistance <= stoppingDistance(speed: tank.speed) { keys.brake = true }
            }
            if keys.brake || tick < brake { keys.brake = true } else { keys.accelerate = true }
            if first == nil { first = keys }
            move(&tank, keys: keys)
            penalty += ground(at: tank.position).penalty
            if penalty > limit { return (first ?? keys, .infinity) }
        }
        let end = progress(of: tank.position, from: segment)
        let i = end.segment
        let left = timeFrom[i] + (timeFrom[i + 1] - timeFrom[i]) * end.along
        // The way back to the path, the speed that the tank still has to gain
        // and the turn that it still has to make all cost time.
        let speed = max(ground(at: tank.position).speed, kRubbleMaxSpeed)
        let along = atan2f(-(points[i + 1].y - points[i].y), points[i + 1].x - points[i].x)
        let rest = lengthFrom[i] + (lengthFrom[i + 1] - lengthFrom[i]) * end.along
        let overrun = endsPath ? max(0, stoppingDistance(speed: tank.speed) - rest - Self.arrivalDistance) : 0
        // The speed that the tank still gains is of use only on the way.
        let slack = endsPath && rest < 1 ? 0 : max(0, speed - tank.speed)
        let time = left + 2 * overrun / speed + end.offset / speed
            + slack * slack / (2 * kTankAcceleration * speed)
            + abs(normalizeAngle(along - tank.angle)) / kRoadTurnRate * 0.5
        return (first ?? Keys(), time + penalty)
    }

    /// Moves `tank` by one tick, as the game does.
    private func move(_ tank: inout Tank, keys: Keys) {
        let dt = 1 / Float(kTicksPerSec)
        let under = ground(at: tank.position)
        if keys.turn == 0 {
            tank.turnSpeed = 0
        } else {
            let rate = max(0, tank.turnSpeed * keys.turn)
            let change = Self.angularAcceleration * dt
            tank.turnSpeed = keys.turn * (rate > under.turnRate ? max(under.turnRate, rate - change)
                                                                : min(under.turnRate, rate + change))
        }
        tank.angle += tank.turnSpeed * dt
        let step = kTankAcceleration * dt
        if keys.brake {
            tank.speed = max(0, tank.speed - step)
        } else if tank.speed > under.speed {
            tank.speed = max(under.speed, tank.speed - step)
        } else if keys.accelerate {
            tank.speed = min(under.speed, tank.speed + step)
        }
        let direction = Self.directions[Self.heading(tank.angle)]
        tank.position.x += direction.x * tank.speed * dt
        tank.position.y += direction.y * tank.speed * dt
        tank.position = slide(tank.position)
    }

    /// Returns the position to which walls push a tank at `p`.
    private func slide(_ p: Vec2f) -> Vec2f {
        let radius = Self.tankRadius
        let x = floorf(p.x), y = floorf(p.y)
        let low = Vec2f(x: p.x - x, y: p.y - y)
        let high = Vec2f(x: 1 - low.x, y: 1 - low.y)
        func solid(_ dx: Float, _ dy: Float) -> Bool {
            ground(at: Vec2f(x: x + dx + 0.5, y: y + dy + 0.5)).isSolid
        }
        let west = low.x < radius && solid(-1, 0), east = high.x < radius && solid(1, 0)
        let north = low.y < radius && solid(0, -1), south = high.y < radius && solid(0, 1)
        var result = p
        if west { result.x = east ? x + 0.5 : x + radius } else if east { result.x = x + 1 - radius }
        if north { result.y = south ? y + 0.5 : y + radius } else if south { result.y = y + 1 - radius }
        func corner(_ dx: Float, _ dy: Float, _ a: Float, _ b: Float) {
            let square = a * a + b * b
            guard square < radius * radius, square > 0, solid(dx, dy) else { return }
            let scale = radius / sqrtf(square)
            result.x = dx < 0 ? x + scale * a : x + 1 - scale * a
            result.y = dy < 0 ? y + scale * b : y + 1 - scale * b
        }
        if !west && !north { corner(-1, -1, low.x, low.y) }
        if !east && !north { corner(1, -1, high.x, low.y) }
        if !west && !south { corner(-1, 1, low.x, high.y) }
        if !east && !south { corner(1, 1, high.x, high.y) }
        return result
    }

    private static func heading(_ angle: Float) -> Int {
        Int((angle / (.pi / 8)).rounded()) & 15
    }

    private func ground(at position: Vec2f) -> Ground {
        let x = min(max(Int(position.x) - origin.x, 0), Self.width - 1)
        let y = min(max(Int(position.y) - origin.y, 0), Self.width - 1)
        return ground[y * Self.width + x]
    }

    /// Returns the place on the path nearest to `p`, from `segment` on: the
    /// segment, the part of it that is done, and the distance from it.
    private func progress(of p: Vec2f, from segment: Int) -> (segment: Int, along: Float, offset: Float) {
        var best = (segment: segment, along: Float(0), offset: Float.infinity)
        for i in segment...min(points.count - 2, segment + 2) {
            let a = points[i], b = points[i + 1]
            let dx = b.x - a.x, dy = b.y - a.y
            let t = min(max(((p.x - a.x) * dx + (p.y - a.y) * dy) / (dx * dx + dy * dy), 0), 1)
            let d = distance(p, Vec2f(x: a.x + dx * t, y: a.y + dy * t))
            if d <= best.offset + 0.01 { best = (i, t, d) }
        }
        return best
    }

    /// Returns the point `length` tiles further along the path than the part
    /// `along` of `segment`.
    private func point(_ length: Float, beyond along: Float, in segment: Int) -> Vec2f {
        var remaining = length
        var from = points[segment]
        let next = points[segment + 1]
        from = Vec2f(x: from.x + (next.x - from.x) * along, y: from.y + (next.y - from.y) * along)
        for i in (segment + 1)..<points.count {
            let d = distance(from, points[i])
            if d >= remaining, d > 0 {
                return Vec2f(x: from.x + (points[i].x - from.x) * remaining / d,
                             y: from.y + (points[i].y - from.y) * remaining / d)
            }
            remaining -= d
            from = points[i]
        }
        return from
    }
}
