//
//  ShellDodger.swift
//  XBolo
//
//  Predicts shell hits and chooses a change of speed that makes them miss.
//

import Foundation
import BoloKit

/// Chooses a change of speed, and if necessary a short turn, that makes
/// approaching shells miss the tank.
///
/// A pillbox aims where the tank will be if it keeps its velocity, so a change
/// of speed or of direction during the flight of a shell makes the shell
/// miss. A change of speed moves the tank only a little in the short flight
/// of a shell from a near pillbox. A turn of one direction step moves it
/// sideways much faster. The dodger turns only when no change of speed makes
/// the shells miss, and only onto clear ground. Use `dodge` after the
/// steering has chosen its command.
struct ShellDodger {

    /// A change of speed for the next tick.
    enum SpeedChange {
        case brake
        case keep
        case accelerate
    }

    /// The distance in tiles between a shell and the centre of the tank below
    /// which the shell hits. The tank radius is 0.375 tiles; the rest is a
    /// margin for the rounding of the heading.
    let hitDistance: Float

    /// How far ahead the dodger looks, in seconds: the flight time of a
    /// pillbox shell over its whole range, with a margin.
    let horizon: Float

    /// True when the dodger prefers, of the speed changes that make the
    /// shells miss, the one that keeps the most speed. A tank that stops is
    /// easy for the next shell of a pillbox, which aims at a tank that stands
    /// still.
    let keepsSpeed: Bool

    /// Returns true when the tile at a point stops a shell that flies over it. A
    /// shell that such a tile stops before it reaches the tank does not count.
    var stopsShell: (Vec2f) -> Bool = { _ in false }

    /// The step in tiles in which the dodger follows a shell to the tank.
    static let coverStep: Float = 0.2

    /// A turn command for the next tick.
    enum Turn {
        case left
        case none
        case right
    }

    /// A change of speed and a turn command, for the next tick or for a
    /// number of ticks.
    struct Dodge: Equatable {
        let speed: SpeedChange
        let turn: Turn
        /// The number of ticks for which the dodge holds the turn. It is 1
        /// for a dodge that does not turn.
        var ticks = 1
        /// The number of ticks for which the dodge holds its plan: its speed
        /// change for the whole time, its turn for `ticks` ticks, and then a
        /// straight course until the shells pass. It is 1 for a dodge that
        /// does not turn.
        var holdTicks = 1
    }

    /// The numbers of ticks of the turns that the dodger tries. After the
    /// turn, the tank keeps its new direction until the shells pass.
    static let turnLengths = [6, 10, 15, 22]

    /// The margin in seconds that the standard horizon adds to the flight time
    /// of a pillbox shell over its whole range.
    static let standardHorizonMargin: Float = 0.15

    /// Makes a dodger that counts a shell within `hitDistance` tiles of the
    /// tank as a hit and looks ahead for the flight time of a pillbox shell
    /// over its whole range plus `horizonMargin` seconds. With `keepsSpeed`, it
    /// prefers the speed change that keeps the most speed.
    init(hitDistance: Float = 0.6, horizonMargin: Float = ShellDodger.standardHorizonMargin, keepsSpeed: Bool = false) {
        self.hitDistance = hitDistance
        self.keepsSpeed = keepsSpeed
        self.horizon = (WorldModel.pillRange - kPillShellStart) / kShellVelocity + horizonMargin
    }

    /// Returns true when a shell in flight will hit the tank if the tank makes
    /// `current` until the shell arrives.
    func hitIsComing(gameState: GSRobotGameState, current: SpeedChange) -> Bool {
        let all = UnsafeBufferPointer(start: gameState.shells, count: Int(gameState.shellscount))
        let state = TankMotion(position: gameState.tankposition, heading: gameState.tankheading, speed: gameState.tankspeed)
        let shells = approachingShells(all, tank: state.position)
        return !shells.isEmpty && closestApproach(shells, state: state, change: current) < hitDistance
    }

    /// Returns the nearest distance in tiles between the tank and the shells
    /// in flight towards it, for each change of speed that the tank makes
    /// until the shells pass, without a turn: brake, keep and accelerate, in
    /// that order. Each distance is `Float.infinity` when no shell flies
    /// towards the tank.
    func closestApproaches(gameState: GSRobotGameState) -> [Float] {
        let all = UnsafeBufferPointer(start: gameState.shells, count: Int(gameState.shellscount))
        let state = TankMotion(position: gameState.tankposition, heading: gameState.tankheading, speed: gameState.tankspeed)
        let shells = approachingShells(all, tank: state.position)
        if shells.isEmpty { return [.infinity, .infinity, .infinity] }
        return [SpeedChange.brake, .keep, .accelerate].map { closestApproach(shells, state: state, change: $0) }
    }

    /// Returns the speed change that makes the shells miss by the most, or nil
    /// when `current`, the speed change of the steering, already misses.
    func dodge(gameState: GSRobotGameState, current: SpeedChange) -> SpeedChange? {
        let shells = UnsafeBufferPointer(start: gameState.shells, count: Int(gameState.shellscount))
        return dodge(tank: gameState.tankposition, heading: gameState.tankheading, speed: gameState.tankspeed,
                     shells: shells, current: current)
    }

    /// Returns the speed change that makes `shells` miss a tank at `tank`
    /// with the heading `heading` and the speed `speed` (tiles per second) by
    /// the most, or nil when `current`, the speed change of the steering,
    /// already misses.
    func dodge<Shells: Collection>(tank: Vec2f, heading: Int32, speed: Float, shells all: Shells,
                                   current: SpeedChange) -> SpeedChange? where Shells.Element == Shell {
        let state = TankMotion(position: tank, heading: heading, speed: speed)
        let shells = approachingShells(all, tank: tank)
        if shells.isEmpty { return nil }
        if closestApproach(shells, state: state, change: current) >= hitDistance { return nil }

        if keepsSpeed {
            for change in [SpeedChange.accelerate, .keep, .brake] where change != current {
                if closestApproach(shells, state: state, change: change) >= hitDistance {
                    return change
                }
            }
        }
        var best = current
        var bestDistance = closestApproach(shells, state: state, change: current)
        for change in [SpeedChange.brake, .keep, .accelerate] where change != current {
            let d = closestApproach(shells, state: state, change: change)
            if d > bestDistance {
                best = change
                bestDistance = d
            }
        }
        return best == current ? nil : best
    }

    /// Returns the speed change and turn that make the shells miss by the
    /// most, or nil when the commands of the steering already make them miss.
    /// `currentTurn` is the turn command of the steering. `isClear` returns
    /// true when the tank can drive at full speed over a point. A dodge turns
    /// only when no change of speed makes the shells miss, and only when the
    /// tank stays on clear points while it turns. `room` is the distance in
    /// tiles to the goal of the tank: a turn must leave room to come back to
    /// the path before the goal, because a tank that misses its goal loses
    /// more time than a hit costs.
    func dodge(gameState: GSRobotGameState, current: SpeedChange, currentTurn: Turn,
               isClear: (Vec2f) -> Bool, speedLimit: (Vec2f) -> Float, room: Float) -> Dodge? {
        let all = UnsafeBufferPointer(start: gameState.shells, count: Int(gameState.shellscount))
        let state = TankMotion(position: gameState.tankposition, heading: gameState.tankheading,
                               speed: gameState.tankspeed, angle: gameState.tankangle,
                               turnRate: gameState.tankturnspeed)
        let shells = approachingShells(all, tank: state.position)
        if shells.isEmpty { return nil }
        if closestApproach(shells, state: state, change: current) >= hitDistance { return nil }

        var best = current
        var bestDistance = closestApproach(shells, state: state, change: current)
        for change in [SpeedChange.brake, .keep, .accelerate] where change != current {
            let d = closestApproach(shells, state: state, change: change)
            if d > bestDistance {
                best = change
                bestDistance = d
            }
        }
        var choice = Dodge(speed: best, turn: currentTurn)
        if bestDistance < Self.turnHitDistance && state.speed > 0.5 {
            for turn in [Turn.left, .right] {
                for change in [SpeedChange.keep, .accelerate, .brake] {
                    for length in Self.turnLengths {
                        guard let plan = turningApproach(shells, state: state, change: change, turn: turn,
                                                         ticks: length, isClear: isClear,
                                                         speedLimit: speedLimit) else { continue }
                        let travel = state.speed * Float(plan.holdTicks) / Float(kTicksPerSec)
                        guard travel * Self.returnFactor + Self.arrivalRoom <= room else { continue }
                        if plan.distance > bestDistance + 0.05 {
                            bestDistance = plan.distance
                            choice = Dodge(speed: change, turn: turn, ticks: length, holdTicks: plan.holdTicks)
                        }
                    }
                }
            }
        }
        return choice == Dodge(speed: current, turn: currentTurn) ? nil : choice
    }

    /// Returns true when a turning dodge that is under way still makes the
    /// shells miss: the tank makes `speed` for the rest of the plan, turns
    /// toward `turn` for `turnTicks` more ticks and then drives straight, on
    /// clear points. Use this on each tick of a held dodge, because a
    /// pillbox can fire new shells while the tank holds its plan.
    func planStillClears(gameState: GSRobotGameState, speed: SpeedChange, turn: Turn, turnTicks: Int,
                         isClear: (Vec2f) -> Bool, speedLimit: (Vec2f) -> Float) -> Bool {
        let all = UnsafeBufferPointer(start: gameState.shells, count: Int(gameState.shellscount))
        let state = TankMotion(position: gameState.tankposition, heading: gameState.tankheading,
                               speed: gameState.tankspeed, angle: gameState.tankangle,
                               turnRate: gameState.tankturnspeed)
        let shells = approachingShells(all, tank: state.position)
        if shells.isEmpty { return true }
        guard let plan = turningApproach(shells, state: state, change: speed, turn: turn, ticks: turnTicks,
                                         isClear: isClear, speedLimit: speedLimit) else { return false }
        return plan.distance >= Self.turnHitDistance
    }

    /// The motion of the tank that a dodge starts from.
    private struct TankMotion {
        let position: Vec2f
        let heading: Int32
        let speed: Float
        /// The exact angle of the tank, in radians.
        var angle: Float = 0
        /// The turn rate of the tank, in radians per second, positive to the
        /// left.
        var turnRate: Float = 0
    }

    /// Returns the smallest distance between the tank and the shells over the
    /// horizon when the tank makes `change` for the whole time, turns toward
    /// `turn` for `ticks` ticks and then drives straight. Also returns the
    /// number of ticks until the near shells pass, which is the time that the
    /// tank must hold this plan. Returns nil when the tank leaves clear points
    /// before that time or soon after it. The tank moves along the direction
    /// step nearest to its angle, and its speed moves toward the speed limit
    /// of its point, as the game moves them.
    private func turningApproach(_ shells: [(position: Vec2f, velocity: Vec2f)], state: TankMotion,
                                 change: SpeedChange, turn: Turn, ticks: Int,
                                 isClear: (Vec2f) -> Bool,
                                 speedLimit: (Vec2f) -> Float) -> (distance: Float, holdTicks: Int)? {
        let dt = 1.0 / Float(kTicksPerSec)
        let steps = Int(horizon / dt)
        var shellClosest = [Float](repeating: .infinity, count: shells.count)
        var shellClosestStep = [Int](repeating: 0, count: shells.count)
        var firstUnclearStep = Int.max
        let speedStep = kTankAcceleration * dt
        let sign: Float = turn == .left ? 1 : -1
        let step = Float.pi / 8

        var tank = state.position
        var speed = state.speed
        var angle = state.angle
        var rate = state.turnRate * sign > 0 ? state.turnRate : 0
        for i in 0...steps {
            let t = Float(i) * dt
            for (index, shell) in shells.enumerated() {
                let p = Vec2f(x: shell.position.x + shell.velocity.x * t, y: shell.position.y + shell.velocity.y * t)
                let d = distance(p, tank)
                if d < shellClosest[index] {
                    shellClosest[index] = d
                    shellClosestStep[index] = i
                }
            }
            if i < ticks {
                rate = sign * min(abs(rate) + Self.angularAcceleration * dt, Self.maxTurnRate)
            } else {
                rate = 0
            }
            angle += rate * dt
            let direction = (angle / step).rounded() * step
            let limit = speedLimit(tank)
            switch change {
            case .brake:
                speed = max(speed - speedStep, 0)
            case .keep:
                if speed > limit { speed = max(speed - speedStep, limit) }
            case .accelerate:
                speed = speed < limit ? min(speed + speedStep, limit) : max(speed - speedStep, limit)
            }
            tank.x += cosf(direction) * speed * dt
            tank.y -= sinf(direction) * speed * dt
            if firstUnclearStep == Int.max && !isClear(tank) { firstUnclearStep = i }
        }
        var holdTicks = ticks
        for (index, d) in shellClosest.enumerated() where d < Self.passedShellDistance {
            holdTicks = max(holdTicks, shellClosestStep[index] + Self.passMargin)
        }
        if firstUnclearStep <= holdTicks + kTicksPerSec / 4 { return nil }
        return (shellClosest.min() ?? .infinity, holdTicks)
    }

    /// The distance in tiles from the tank within which a shell must pass
    /// before a turning dodge ends.
    static let passedShellDistance: Float = 1.5
    /// The number of ticks that a turning dodge holds its plan after the
    /// closest approach of the last near shell.
    static let passMargin = 3

    /// The distance in tiles between a shell and the centre of the tank
    /// below which a dodge turns: the tank radius, with a small margin. A
    /// turn takes the tank off its path, so the dodger turns only for a shell
    /// that hits for sure.
    static let turnHitDistance: Float = 0.45

    /// The distance that a turning dodge needs before the goal, as a multiple
    /// of the distance that the tank drives in the dodge: the dodge itself
    /// and the same distance back to the path.
    static let returnFactor: Float = 2
    /// The distance in tiles before the goal in which the tank needs its
    /// course, after it comes back to the path.
    static let arrivalRoom: Float = 1

    /// The highest movement cost of a tile that a dodge turns onto: road and
    /// grass, where the tank keeps its speed.
    static let clearTileCost: Float = 1.4

    /// The angular acceleration of a turning tank, in radians per second
    /// squared.
    static let angularAcceleration: Float = 12.5663706
    /// The highest turn rate of a tank on road or grass, in radians per
    /// second.
    static let maxTurnRate: Float = 2.5

    /// Returns true when a tile stops a shell at `start` with `velocity` within
    /// the next `tiles` tiles. The tile that the shell flies over now does not
    /// count: a pillbox does not stop its own shell.
    private func isStopped(from start: Vec2f, velocity: Vec2f, tiles: Float) -> Bool {
        let own = tilePosFromVec2f(start)
        var step = Self.coverStep
        while step <= tiles {
            let point = Vec2f(x: start.x + velocity.x / kShellVelocity * step, y: start.y + velocity.y / kShellVelocity * step)
            if tilePosFromVec2f(point) != own, stopsShell(point) { return true }
            step += Self.coverStep
        }
        return false
    }

    /// Returns the shells whose distance to the tank decreases, as their
    /// position and velocity in tiles per second. Shells that `stopsShell`
    /// tiles stop first are left out.
    private func approachingShells<Shells: Collection>(_ shells: Shells, tank: Vec2f) -> [(position: Vec2f, velocity: Vec2f)]
        where Shells.Element == Shell {
        var result: [(position: Vec2f, velocity: Vec2f)] = []
        for shell in shells {
            let velocity = Vec2f(x: cosf(shell.direction) * kShellVelocity, y: -sinf(shell.direction) * kShellVelocity)
            let toTank = Vec2f(x: tank.x - shell.position.x, y: tank.y - shell.position.y)
            let closing = toTank.x * velocity.x + toTank.y * velocity.y
            let reach = kShellVelocity * horizon + hitDistance
            if closing > 0 && distanceSquared(tank, shell.position) < reach * reach
                && !isStopped(from: shell.position, velocity: velocity, tiles: closing / kShellVelocity - hitDistance) {
                result.append((shell.position, velocity))
            }
        }
        return result
    }

    /// Returns the smallest distance between the tank and the shells over the
    /// horizon, when the tank makes `change` for the whole time.
    private func closestApproach(_ shells: [(position: Vec2f, velocity: Vec2f)], state: TankMotion,
                                 change: SpeedChange) -> Float {
        let dt = 1.0 / Float(kTicksPerSec)
        let steps = Int(horizon / dt)
        let angle = headingToRadians(Int(state.heading))
        let direction = Vec2f(x: cosf(angle), y: -sinf(angle))
        let acceleration: Float
        switch change {
        case .brake: acceleration = -kTankAcceleration
        case .keep: acceleration = 0
        case .accelerate: acceleration = kTankAcceleration
        }
        let maxSpeed = max(state.speed, kRoadMaxSpeed)

        var tank = state.position
        var speed = state.speed
        var closest = Float.infinity
        for step in 0...steps {
            let t = Float(step) * dt
            for shell in shells {
                let p = Vec2f(x: shell.position.x + shell.velocity.x * t, y: shell.position.y + shell.velocity.y * t)
                closest = min(closest, distance(p, tank))
            }
            speed = min(max(speed + acceleration * dt, 0), maxSpeed)
            tank.x += direction.x * speed * dt
            tank.y += direction.y * speed * dt
        }
        return closest
    }
}
