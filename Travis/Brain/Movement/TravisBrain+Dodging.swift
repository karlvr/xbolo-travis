//
//  TravisBrain+Dodging.swift
//  Travis
//
//  The dodge of shells, and the escape from the range of pillboxes.
//

import Foundation
import BoloKit

extension TravisBrain {

    /// Changes the speed when a shell will hit the tank, and keeps the turn
    /// commands of the steering.
    func applyShellDodging(cmd: GSRobotCommandState) {
        let current: ShellDodger.SpeedChange
        if cmd.accelerate && !cmd.decelerate {
            current = .accelerate
        } else if cmd.decelerate && !cmd.accelerate {
            current = .brake
        } else {
            current = .keep
        }
        guard Parameters.driving.dodgeTurns else {
            guard let change = dodger.dodge(gameState: gameState, current: current) else { return }
            cmd.accelerate = change == .accelerate
            cmd.decelerate = change == .brake
            return
        }
        let currentTurn: ShellDodger.Turn = cmd.left == cmd.right ? .none : (cmd.left ? .left : .right)
        let world = self.world
        let isClear = { (point: Vec2f) -> Bool in
            guard let cost = world.movementCost(at: tilePosFromVec2f(point)) else { return false }
            return cost <= ShellDodger.clearTileCost
        }
        let speedLimit = { (point: Vec2f) -> Float in world.tankSpeed(on: tilePosFromVec2f(point)) }
        let room = goalTile.map { goal in
            hypotf(Float(goal.x) + 0.5 - gameState.tankposition.x, Float(goal.y) + 0.5 - gameState.tankposition.y)
        } ?? .infinity
        var dodge: ShellDodger.Dodge
        var turn: ShellDodger.Turn
        if let held = heldDodge, gameState.tick < held.start + Int32(held.dodge.holdTicks),
           dodger.planStillClears(gameState: gameState, speed: held.dodge.speed, turn: held.dodge.turn,
                                  turnTicks: max(0, Int(held.start) + held.dodge.ticks - Int(gameState.tick)),
                                  isClear: isClear, speedLimit: speedLimit) {
            dodge = held.dodge
            turn = gameState.tick < held.start + Int32(dodge.ticks) ? dodge.turn : .none
        } else if let chosen = dodger.dodge(gameState: gameState, current: current, currentTurn: currentTurn,
                                            isClear: isClear, speedLimit: speedLimit, room: room) {
            dodge = chosen
            turn = chosen.turn
            heldDodge = chosen.holdTicks > 1 ? (chosen, gameState.tick) : nil
        } else {
            heldDodge = nil
            return
        }
        cmd.accelerate = dodge.speed == .accelerate
        cmd.decelerate = dodge.speed == .brake
        cmd.left = turn == .left
        cmd.right = turn == .right
    }

    /// Drives off the range of hostile pillboxes, or off a line of fire, and
    /// then lets the brain choose its goal again.
    func handleEscaping(cmd: GSRobotCommandState) {
        guard case .escaping(let target) = state,
              !world.pillsThreatening(tankTile).isEmpty || world.isOnFireLine(gameState.tankposition) else {
            state = .scanning
            cmd.decelerate = true
            return
        }
        // A fire line moves with the enemy tank, so the tile can lose its
        // clearance.
        if world.isOnFireLine(target.vec2f, margin: WorldModel.fireLineClearance),
           let next = world.nearestSafeTile(from: tankTile), next != target {
            state = .escaping(to: next)
            route.planSoon()
            return handleEscaping(cmd: cmd)
        }
        if route.planIsOld {
            planPathToTarget(from: tankTile, to: target)
        }
        if let path = route.path, !path.isEmpty {
            applySteeringToCmd(steering.followPath(path, gameState: gameState, tolerance: SteeringController.exactPath), cmd: cmd)
        } else {
            cmd.decelerate = true
        }
    }
}
