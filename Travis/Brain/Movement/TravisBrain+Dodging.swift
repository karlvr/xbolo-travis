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
            let tile = tilePosFromVec2f(point)
            guard let cost = world.movementCost(at: tile) else { return false }
            // Forest is slow, but it stops the shell and hides the tank.
            return cost <= ShellDodger.clearTileCost || world.isForestTile(at: tile)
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
            // A turn goes over clear ground only. A change of speed can take
            // the tank onto ground that costs more than the hit.
            if chosen.turn == currentTurn {
                guard let speed = worthwhileDodge(preferred: chosen.speed, current: current) else {
                    heldDodge = nil
                    return
                }
                if speed != chosen.speed { dodge = ShellDodger.Dodge(speed: speed, turn: currentTurn) }
            }
            turn = dodge.turn
            heldDodge = dodge.holdTicks > 1 ? (dodge, gameState.tick) : nil
        } else {
            heldDodge = nil
            return
        }
        cmd.accelerate = dodge.speed == .accelerate
        cmd.decelerate = dodge.speed == .brake
        cmd.left = turn == .left
        cmd.right = turn == .right
    }

    /// Returns the change of speed that makes the shells miss and takes the tank
    /// onto the best ground, or nil when the ground of each one costs as much as
    /// the hit that it avoids, or more. Of equal ones, `preferred` comes first.
    private func worthwhileDodge(preferred: ShellDodger.SpeedChange,
                                 current: ShellDodger.SpeedChange) -> ShellDodger.SpeedChange? {
        let kept = groundCost(of: current)
        func extraCost(_ change: ShellDodger.SpeedChange) -> Float { groundCost(of: change) - kept }
        if extraCost(preferred) <= 0 { return preferred }
        let changes: [ShellDodger.SpeedChange] = [.brake, .keep, .accelerate]
        let others = zip(changes, dodger.closestApproaches(gameState: gameState))
            .filter { $0.0 != preferred && $0.0 != current && $0.1 >= dodger.hitDistance }.map { $0.0 }
        let best = ([preferred] + others).min { extraCost($0) < extraCost($1) } ?? preferred
        return extraCost(best) < 1 ? best : nil
    }

    /// Returns the cost, in hits, of the ground onto which the tank comes with
    /// `change`. On slow ground and in water the tank cannot dodge the next
    /// shells, so the ground costs more than a hit where a pillbox or an enemy
    /// tank can fire at the tank. In water it also loses stocks. Forest hides
    /// the tank and stops shells.
    private func groundCost(of change: ShellDodger.SpeedChange) -> Float {
        let reach: Float
        switch change {
        case .brake: reach = min(stoppingDistance(speed: gameState.tankspeed), dodgeLookAhead)
        case .keep: reach = min(gameState.tankspeed * dodger.horizon, dodgeLookAhead)
        case .accelerate: reach = dodgeLookAhead
        }
        let tile = tilePosFromVec2f(pointAhead(tiles: reach))
        let isWater = world.isWaterTile(at: tile)
        if isWater, gameState.tankhasboat != 0 { return 0 }
        guard isWater || (world.tankSpeed(on: tile) < kGrassMaxSpeed && !world.isForestTile(at: tile)) else { return 0 }
        // The ground counts where the tank gets to: it can be out of the fire.
        let isUnderFire = fightOrFlight.threat != nil || !world.pillsThreatening(tile).isEmpty
        return (isUnderFire ? slowDodgeCostUnderFire : slowDodgeCost) + (isWater ? waterStockCost : 0)
    }

    /// The cost in hits of the stocks that the tank loses in water: less with
    /// fewer shells, and nothing while it carries pillboxes, which are worth
    /// more than its shells.
    private var waterStockCost: Float {
        guard stocks.pills == 0 else { return 0 }
        return fullWaterStockCost * Float(stocks.shells) / Float(kMaxShells)
    }

    /// The cost in hits of the stocks that a tank with all its shells loses in
    /// water.
    private var fullWaterStockCost: Float { 2 }
    /// The cost in hits of a dodge onto slow ground, in the fire of a pillbox or
    /// near an enemy tank, and elsewhere.
    private var slowDodgeCostUnderFire: Float { 1.5 }
    private var slowDodgeCost: Float { 0.3 }

    /// The farthest point in tiles ahead at which a dodge looks at the ground.
    var dodgeLookAhead: Float { 1.5 }

    /// Returns the point `tiles` tiles ahead of the tank.
    func pointAhead(tiles: Float) -> Vec2f {
        Vec2f(x: gameState.tankposition.x + cosf(gameState.tankangle) * tiles,
              y: gameState.tankposition.y - sinf(gameState.tankangle) * tiles)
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
