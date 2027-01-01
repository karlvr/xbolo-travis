//
//  TravisBrain+BaseCapture.swift
//  Travis
//
//  The drive to a base, the shots at it and its capture.
//

import Foundation
import BoloKit

/// An attempt to drive onto a hostile base. A base with 10 armour or more
/// stops the tank, so the attempt ends when the base obstructs the tank for
/// `captureObstructedLimit` ticks or the time limit passes.
struct CaptureTry {
    let base: Int
    let startTick: Int32
    /// The tick at which the base started to obstruct the tank, or nil.
    var obstructedSince: Int32?
}

/// The capture of a base: the shots and drives at it.
struct BaseAttack {
    /// The base of the last drive or attack, while the tank does something
    /// else.
    var lastTarget: BaseInfo?
    /// The attempt to drive onto the hostile base that the brain attacks, or
    /// nil while the tank shoots it.
    var captureTry: CaptureTry?
    /// The number of the hostile base that the brain aimed to fire at on the
    /// last step, or nil.
    var firedAt: Int?
    /// The neutral base that the tank passed last, for the log.
    var lastPassed: TilePos?
    /// The tiles of the neutral bases near the way of the tank to which no path
    /// led.
    var failedDetours = Cooldowns<TilePos>()
    /// The number of the last enemy base that a raid went for, so that the
    /// log shows each raid once.
    var lastRaid: Int?
}

extension TravisBrain {

    /// The hits on a hostile base after which the tank tries to drive onto
    /// it, also when the estimate is 10 armour or more, because the estimate
    /// can be too high.
    var speculativeCaptureHits: Int { 6 }
    /// The distance in tiles from the centre of a base within which a tank
    /// that drives onto it can be stopped by the base.
    var captureStopDistance: Float { 1.6 }
    /// The ticks of obstruction after which a tank has failed to drive onto a
    /// base (0.4 seconds).
    var captureObstructedLimit: Int32 { 20 }
    /// The ticks after which an attempt to drive onto a base has failed (5
    /// seconds).
    var captureTimeLimit: Int32 { 250 }

    func handleNavigating(cmd: GSRobotCommandState) {
        guard let target = state.targetBase else { return }

        // Check if target base ownership changed (someone else captured it)
        if world.base(at: target.pos)?.ownership == .friendly {
            // Already ours! Pick a new target.
            state = .scanning
            return
        }
        if handleHiding(cmd: cmd) {
            return
        }

        // A tank that carries pillboxes does not attack a base.
        if target.ownership == .hostile && !posture.attacksBases {
            NSLog("[Brain] Carrying %d pillboxes — not going to the hostile base at (%d, %d)", stocks.pills, target.pos.x, target.pos.y)
            route.path = nil
            state = .scanning
            return
        }

        if dropsCoveredBase(target) { return }

        // Check if we've arrived at the target.
        // Use tile adjacency (Manhattan distance) not Euclidean distance,
        // because Euclidean < 2.0 can mean "close but with a wall between us".
        let tileAdjacent = tankTile.distance(to: target.pos) <= 1

        if tileAdjacent {
            // Check if the base has been captured (turned friendly)
            if world.base(at: target.pos)?.ownership == .friendly {
                state = .scanning
                return
            }

            if target.ownership == .hostile {
                state = .attackingBase(target)
                return
            } else {
                // Neutral base — drive directly onto it to capture.
                // Stay here until it turns friendly.
                let steer = steering.steerToward(target: target.pos.vec2f, gameState: gameState, stopAtTarget: true)
                applySteeringToCmd(steer, cmd: cmd)
                return
            }
        }

        // Replan periodically and re-evaluate whether this is still the best target.
        // Only replan on the timer — do NOT replan every tick when currentPath is nil,
        // as that runs expensive A* pathfinding 50 times per second.
        if route.planIsOld {
            // Re-evaluate: `pickTargetBase` goes by the straight distance, so
            // near water or walls its answer can change with each tile. The
            // tank switches only when the drive to the other base is shorter.
            if let better = pickTargetBase(), better.pos != target.pos,
               isBetterDrive(to: better, than: target, from: tankTile) {
                state = .navigatingToBase(better)
                planPathToTarget(from: tankTile, to: better.pos, breakWalls: true)
                return
            }

            if !planPathToTarget(from: tankTile, to: target.pos, breakWalls: true) {
                route.failCount += 1
            }
        }

        // Follow the path
        if let path = route.path, !path.isEmpty {
            followPathBreakingWalls(path, cmd: cmd, tolerance: SteeringController.travelTolerance)
        } else {
            // No path found — stop and wait for the next scheduled replan.
            cmd.decelerate = true
            if route.failCount >= Route.maxFailures {
                // Can't reach this target — blacklist it temporarily and pick a new one
                NSLog("[Brain] Blacklisting unreachable base at (%d, %d)", target.pos.x, target.pos.y)
                route.unreachable.pause(target.pos, for: Route.unreachableCooldown, at: tickCount)
                route.failCount = 0
                state = .scanning
            }
        }
    }

    func handleAttacking(cmd: GSRobotCommandState) {
        guard let target = state.targetBase else { return }

        // A tank that carries pillboxes does not attack a base.
        if !posture.attacksBases && world.base(at: target.pos)?.ownership == .hostile {
            NSLog("[Brain] Carrying %d pillboxes — leaving the hostile base at (%d, %d)", stocks.pills, target.pos.x, target.pos.y)
            route.path = nil
            state = .scanning
            return
        }

        // Check if base is now captured
        let ownership = world.base(at: target.pos)?.ownership
        if ownership == .friendly || ownership == .neutral {
            // Base is no longer hostile - drive onto it to claim
            if ownership == .neutral {
                let steer = steering.steerToward(target: target.pos.vec2f, gameState: gameState, stopAtTarget: true)
                applySteeringToCmd(steer, cmd: cmd)
            } else {
                state = .scanning
            }
            return
        }

        if dropsCoveredBase(target) { return }

        let distToTarget = distance(gameState.tankposition, target.pos.vec2f)

        // A base with less than 10 armour does not stop the tank: drive onto
        // it to capture it. The estimate can be wrong, so the tank also tries
        // after some hits, and shoots again when the base stops it.
        let estimate = hostileArmour.armour(of: target.number, at: gameState.tick) ?? BaseArmourEstimates.maxArmour
        let weakened = estimate < BaseArmourEstimates.blockingArmour
        let driveOn = weakened || hostileArmour.hitsSinceTry(of: target.number) >= speculativeCaptureHits
            || baseAttack.captureTry?.base == target.number
        if driveOn && driveOntoBase(target, cmd: cmd) {
            // The tank drives onto the base and shoots it on the way.
        } else if distToTarget > 4.0 + 1.5 {
            // Stop within firing range. A tank cannot drive backwards, so a
            // tank nearer than that stays and fires: a hostile base stops
            // the shell even when the tank is next to it.
            let steer = steering.steerToward(target: target.pos.vec2f, gameState: gameState)
            applySteeringToCmd(steer, cmd: cmd)
        } else {
            // Good range - turn the gun to the target and hold position.
            // Turn to within half the hit tolerance, so that a small overshoot
            // still lets the aiming controller fire.
            let desiredAngle = angleTo(from: gameState.tankposition, to: target.pos.vec2f)
            let diff = normalizeAngle(desiredAngle - gameState.tankangle)

            let turnThreshold = aiming.hitTolerance(distance: distToTarget) / 2
            if diff > turnThreshold {
                cmd.left = true
            } else if diff < -turnThreshold {
                cmd.right = true
            }

            // Slight brake to hold position
            cmd.decelerate = true
        }

        // Aim and fire at the base. A hostile base with 5 armour or more
        // stops shells, and a shell goes through a base with less. So the tank
        // does not fire while it drives onto a base that the estimate puts
        // below 5.
        let aimResult = aiming.aimAtSolid(tile: target.pos, gameState: gameState)
        let current = hostileArmour.armour(of: target.number, at: gameState.tick) ?? BaseArmourEstimates.maxArmour
        let shellsPass = driveOn && current < BaseArmourEstimates.hitDamage
        cmd.gunup = aimResult.gunup
        cmd.gundown = aimResult.gundown
        cmd.fire = aimResult.fire && !shellsPass
        if cmd.fire {
            baseAttack.firedAt = target.number
        }

        // Retreat for shells, unless the shells that are left can bring the
        // base below 10 armour: a capture needs no shells.
        let shells = stocks.shells
        if shells <= Int32(kLowShellsThreshold)
            && estimate - BaseArmourEstimates.hitDamage * Float(shells) >= BaseArmourEstimates.blockingArmour {
            NSLog("[Brain] Out of shells at a base with about %.0f armour — refuelling", estimate)
            transitionToRetreat()
        }
    }

    /// Ends the drive to the hostile base `target` when a live hostile pillbox
    /// covers it, and returns true. The player sees a pillbox that an enemy moved
    /// only from near, so the tank can find one on its way. Each hit on a base
    /// makes the pillboxes of its owner near it fire faster, and they then kill the
    /// tank in a few seconds.
    private func dropsCoveredBase(_ target: BaseInfo) -> Bool {
        guard Parameters.bases.dropsCoveredBases, world.base(at: target.pos)?.ownership == .hostile,
              let pill = world.pillsInRange(target.pos).first else { return false }
        NSLog("[Brain] Pillbox %d covers the enemy base at (%d, %d) — leaving the base, with %d armour, %.1f tiles from the pillbox",
              pill.number, target.pos.x, target.pos.y, stocks.armour, distance(gameState.tankposition, pill.pos.vec2f))
        route.unreachable.pause(target.pos, for: Route.unreachableCooldown, at: tickCount)
        route.path = nil
        state = .scanning
        return true
    }

    /// Steers the tank onto the hostile base `target` and returns true. When
    /// the base stops the tank or the attempt takes too long, it records that
    /// the base has at least 10 armour and returns false.
    func driveOntoBase(_ target: BaseInfo, cmd: GSRobotCommandState) -> Bool {
        if baseAttack.captureTry?.base != target.number {
            baseAttack.captureTry = nil
        }
        var attempt = baseAttack.captureTry ?? CaptureTry(base: target.number, startTick: gameState.tick)
        if baseAttack.captureTry == nil {
            NSLog("[Brain] Driving onto the base at (%d, %d) at tick %d, about %.0f armour",
                  target.pos.x, target.pos.y, gameState.tick, hostileArmour.armour(of: target.number, at: gameState.tick) ?? -1)
        }
        let near = distance(gameState.tankposition, target.pos.vec2f) < captureStopDistance
        if near && gameState.tankobstructed {
            attempt.obstructedSince = attempt.obstructedSince ?? gameState.tick
        } else {
            attempt.obstructedSince = nil
        }
        let stopped = attempt.obstructedSince.map { gameState.tick &- $0 >= captureObstructedLimit } ?? false
        if stopped || gameState.tick &- attempt.startTick >= captureTimeLimit {
            NSLog("[Brain] The base at (%d, %d) stops the tank at tick %d — it has 10 armour or more", target.pos.x, target.pos.y, gameState.tick)
            hostileArmour.noteBlocked(target.number, at: gameState.tick)
            baseAttack.captureTry = nil
            return false
        }
        baseAttack.captureTry = attempt
        let steer = steering.steerToward(target: target.pos.vec2f, gameState: gameState)
        applySteeringToCmd(steer, cmd: cmd)
        return true
    }
}
