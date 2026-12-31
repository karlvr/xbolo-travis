//
//  TravisBrain+BuilderShots.swift
//  Travis
//
//  Shoots enemy builders that are out of their tanks.
//

import Foundation
import BoloKit

/// The enemy builder that the tank shoots in the state `shootingBuilder`.
struct BuilderShot {
    /// The number of the player who owns the builder.
    let player: Int
    /// The step count at which the tank started to shoot.
    let startTick: Int
    /// The step count of the last shell at the builder, or the start.
    var lastFireTick: Int
    /// The state that the brain goes back to when the shot ends. `refueling`,
    /// `defending`, `gettingTrees` and `buildingBoat` go on where they were.
    /// Other goals start again from `scanning`.
    let resumeState: BrainState
    /// The last position at which the tank saw the builder.
    var lastSeen: Vec2f?
}

/// The shots at enemy builders.
struct BuilderHunt {
    /// The enemy builder that the tank shoots in the state `shootingBuilder`.
    var shot: BuilderShot?
    /// For each player, the step count until which the tank does not shoot
    /// the builder of that player again, after a shot that failed.
    var pausedUntil: [Int: Int] = [:]
}

extension TravisBrain {

    /// The least distance in tiles at which the tank shoots an enemy builder.
    /// The gun range is at least 1 tile.
    var builderShotMinDistance: Float { 1.5 }
    /// The most distance in tiles at which the tank starts to aim at an enemy
    /// builder. It is past the gun range, so that the tank has turned to the
    /// builder when the builder comes into range.
    var builderShotMaxDistance: Float { 8.0 }
    /// The most distance in tiles at which the tank fires at a builder. The
    /// gun range is at most 7 tiles.
    var builderShotFireDistance: Float { 6.9 }
    /// The most distance in tiles at which the tank fires at a builder that
    /// walks to a job on grass or road.
    var builderShotJobWalkDistance: Float { 4.0 }
    /// The most distance in tiles that a builder that walks to a job may cover
    /// while the shell flies, for a shot past `builderShotJobWalkDistance`. If
    /// it stops on the way, the explosion is still near it.
    var builderShotJobWalkSlip: Float { 0.6 }
    /// The distance in tiles past which the tank gives up a builder.
    var builderShotGiveUpDistance: Float { 9.0 }
    /// The distance in tiles between the point where a shell explodes and a
    /// builder, within which the tank fires.
    var builderShotTolerance: Float { 0.3 }
    /// The steps for which the tank shoots one builder before it gives up:
    /// more when it may drive to the builder first.
    var builderShotTicks: Int { TakeParameters.active.huntBuilders > 0 ? 750 : 400 }
    /// The steps without a shell at the builder after which the tank gives it
    /// up. A builder that walks back to its tank from far away is out of the
    /// reach of a shell.
    var builderShotIdleTicks: Int { 150 }
    /// The steps after a shot that ran out of time for which the tank does
    /// not shoot the builder of the same player.
    var builderShotPauseTicks: Int { 500 }
    /// The steps after a builder walked out of reach for which the tank does
    /// not shoot the builder of the same player.
    var builderShotShortPauseTicks: Int { 250 }
    /// The steps after a shell within which a builder that dies counts as
    /// killed by it.
    var builderKillTicks: Int { 100 }
    /// The least distance in tiles from its tank at which a builder that goes
    /// out of sight counts as killed.
    var builderKillTankDistance: Float { 1.5 }
    /// The least shells with which the tank shoots a builder.
    var builderShotMinShells: Int32 { 8 }
    /// The least distance in tiles between the point where a shell explodes
    /// and the own builder, or the tile that it goes to. A shell of the tank
    /// kills its own builder too.
    var builderShotOwnBuilderMargin: Float { 1.5 }

    /// Returns the visible enemy builder that the tank can shoot from where it
    /// is: on the ground, between `builderShotMinDistance` and
    /// `builderShotMaxDistance` tiles away, with a clear shell path to its
    /// tile, and not paused after a failed shot. The nearest comes first.
    func builderTarget(gameState: GSRobotGameState) -> EnemyBuilder? {
        let tank = gameState.tankposition
        // The tank hunts only from travel: a refuelling tank or a defender
        // stays where it is.
        let hunt = [.scanning, .navigatingToBase, .exploring].contains(state) ? TakeParameters.active.huntBuilders : 0
        return world.enemyBuilders
            .filter { builder in
                let dist = distance(tank, builder.position)
                guard !builder.isParachute, dist >= builderShotMinDistance,
                      tickCount >= builderHunt.pausedUntil[builder.player, default: 0] else { return false }
                // With `huntBuilders`, the tank drives to a builder farther
                // away, out of the range of hostile pillboxes.
                if hunt > 0, dist <= hunt, world.pillsThreatening(tilePosFromVec2f(builder.position)).isEmpty {
                    return true
                }
                return dist <= builderShotMaxDistance
                    && world.shellPathIsClear(from: tank, to: tilePosFromVec2f(builder.position))
            }
            .min { builderShotScore($0, from: tank) < builderShotScore($1, from: tank) }
    }

    /// Returns the cost of a shot at `builder` from `tank`: its distance in
    /// tiles, less for a builder that stands at work, and less again for one
    /// near a friendly pillbox, where it builds walls or a pillbox to attack
    /// it. The lowest cost comes first.
    func builderShotScore(_ builder: EnemyBuilder, from tank: Vec2f) -> Float {
        var score = distance(tank, builder.position)
        if (builder.stillTicks ?? 0) >= 5 { score -= 3 }
        if world.pills.contains(where: { $0.ownership == .friendly && $0.armorLevel > 0
            && distance($0.pos.vec2f, builder.position) <= 4 }) {
            score -= 4
        }
        return score
    }

    /// Starts to shoot an enemy builder (`builderTarget`) when the tank is
    /// free for it. The tank drives to a goal, refuels on its base, stands on
    /// the tile of a defence, or waits while its own builder gets trees or
    /// builds a boat. It has the shells and the armour, it is not in a boat,
    /// no hostile pillbox has it in range, and no enemy tank near it has a
    /// clear shot at it. The own builder may be out: the shot keeps its shells
    /// away from it.
    func considerShootingBuilder(gameState: GSRobotGameState, tankTile: TilePos) {
        switch state {
        case .scanning, .navigatingToBase, .exploring:
            break
        case .refueling:
            guard tankTile == refuel.base?.pos else { return }
        case .defending:
            guard tankTile == defence?.stand else { return }
        case .gettingTrees, .buildingBoat:
            guard !isMovingState else { return }
        case .attackingBase, .retreatingToRefuel, .escaping, .attackingPill, .fightingTank, .angeringPill,
             .fetchingBuilder, .repairingPill, .spiking, .landingWork, .shootingBuilder:
            return
        }
        guard gameState.tankhasboat == 0, gameState.tankshells >= builderShotMinShells, gameState.tankarmor >= defendMinArmour,
              world.pillsThreatening(tankTile).isEmpty,
              !world.enemyTanks.contains(where: {
                  distance($0.position, gameState.tankposition) <= fightEngageDistance
                      && hasClearShot(at: $0, gameState: gameState)
              }),
              let target = builderTarget(gameState: gameState) else { return }
        NSLog("[Brain] Shooting the builder of player %d, %.1f tiles away", target.player,
              distance(target.position, gameState.tankposition))
        let resume: BrainState
        switch state {
        case .refueling, .defending, .gettingTrees, .buildingBoat:
            resume = state
        default:
            resume = .scanning
        }
        builderHunt.shot = BuilderShot(player: target.player, startTick: tickCount, lastFireTick: tickCount,
                                  resumeState: resume)
        state = .shootingBuilder
    }

    /// Shoots the builder of `builderHunt.shot`. The tank stands, turns to the
    /// point where a shell meets the builder, and sets the gun range to that
    /// point. A shell kills a builder within half a tile of the point where it
    /// explodes. A shell that hits the tile of a builder at work on forest or
    /// a wall also kills it, so then the gun range only needs to reach that
    /// tile. The shot ends when the builder is dead, back in its tank or out
    /// of sight, when it is out of reach, after `builderShotIdleTicks` steps
    /// without a shell, or after `builderShotTicks` steps.
    func handleShootingBuilder(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        guard let shot = builderHunt.shot else {
            endBuilderShot(pause: 0)
            return
        }
        guard let builder = world.enemyBuilders.first(where: { $0.player == shot.player }), !builder.isParachute else {
            NSLog("[Brain] The builder of player %d is gone", shot.player)
            // A builder that goes back into its tank goes out of sight at the
            // tank. One that goes out of sight away from the tank, soon after a
            // shell, died, and comes back by parachute.
            if tickCount - shot.lastFireTick <= builderKillTicks, let seen = shot.lastSeen,
               let tank = world.enemyTanks.first(where: { $0.player == shot.player }),
               distance(seen, tank.position) > builderKillTankDistance {
                noteEnemyBuilderKill(player: shot.player)
            }
            endBuilderShot(pause: 0)
            return
        }
        builderHunt.shot?.lastSeen = builder.position
        let tank = OwnTank(gameState: gameState)
        let builderTile = tilePosFromVec2f(builder.position)
        let dist = distance(tank.position, builder.position)
        guard tickCount - shot.startTick < builderShotTicks, tickCount - shot.lastFireTick < builderShotIdleTicks else {
            NSLog("[Brain] No hit on the builder of player %d in time — giving it up", shot.player)
            endBuilderShot(pause: builderShotPauseTicks)
            return
        }
        // With `huntBuilders`, the tank drives toward a builder that is too
        // far or behind cover, out of the range of hostile pillboxes.
        let hunt = shot.resumeState == .scanning ? TakeParameters.active.huntBuilders : 0
        if hunt > 0, dist <= hunt + 2, world.pillsThreatening(builderTile).isEmpty,
           dist > builderShotFireDistance - 1 || !world.shellPathIsClear(from: tank.position, to: builderTile) {
            if !world.pillsThreatening(tankTile).isEmpty {
                NSLog("[Brain] The way to the builder of player %d is under fire", shot.player)
                endBuilderShot(pause: builderShotPauseTicks)
                return
            }
            if route.path == nil || route.replanCounter >= replanInterval || route.path?.waypoints.last != builderTile {
                guard planPathToTarget(from: tankTile, to: builderTile, breakWalls: false) else {
                    endBuilderShot(pause: builderShotShortPauseTicks)
                    return
                }
            }
            if let path = route.path, !path.isEmpty {
                followPathBreakingWalls(path, cmd: cmd, gameState: gameState, tolerance: SteeringController.exactPath)
                builderHunt.shot?.lastFireTick = tickCount
                return
            }
        }
        guard dist >= 1.0, dist <= builderShotGiveUpDistance,
              world.shellPathIsClear(from: tank.position, to: builderTile) else {
            NSLog("[Brain] The builder of player %d is out of reach", shot.player)
            endBuilderShot(pause: builderShotShortPauseTicks)
            return
        }
        cmd.decelerate = true

        // Aim where the shell meets the builder on its forecast path. Turn
        // to the builder itself while no shell can meet it.
        let forecast = BuilderForecast(position: builder.position, velocity: builder.velocity,
                                       stillTicks: builder.stillTicks,
                                       home: world.enemyTanks.first { $0.player == builder.player }?.position,
                                       speed: { [world] in world.builderSpeed(on: tilePosFromVec2f($0)) })
        let solution = forecast.shot(from: tank.position)
        let angle = solution?.angle ?? angleTo(from: tank.position, to: builder.position)
        let meet = solution?.distance ?? dist
        let meetTile = tilePosFromVec2f(Vec2f(x: tank.position.x + cosf(angle) * meet,
                                              y: tank.position.y - sinf(angle) * meet))
        // On a solid tile the shell explodes where it enters the tile, and
        // the explosion kills a builder anywhere on that tile, so the gun range
        // only needs to reach past it.
        let onSolidTile = world.stopsLandShell(world.tile(at: meetTile))
        let wantedRange = min(kMaxRange, onSolidTile ? meet + 1 : meet)
        if tank.gunRange < wantedRange - 0.15 {
            cmd.gunup = true
        } else if tank.gunRange > wantedRange + 0.15 {
            cmd.gundown = true
        }
        let tolerance = atanf(builderShotTolerance / max(meet, 1))
        let diff = normalizeAngle(angle - tank.angle)
        if diff > tolerance / 2 {
            cmd.left = true
        } else if diff < -tolerance / 2 {
            cmd.right = true
        }
        // A builder that walks to a job stops at a tile that the player does
        // not see, so only a short shot, or a shot at a builder that walks
        // slowly, is likely to meet it.
        var fireDistance = builderShotFireDistance
        if forecast.walksToJob, let solution {
            let flight = (solution.distance - 0.5) / kShellVelocity
            let walkSpeed = sqrtf(builder.velocity.x * builder.velocity.x + builder.velocity.y * builder.velocity.y)
            if walkSpeed * flight > builderShotJobWalkSlip {
                fireDistance = builderShotJobWalkDistance
            }
        }
        let rangeIsRight = onSolidTile ? tank.gunRange >= meet - 0.3 : abs(tank.gunRange - meet) < builderShotTolerance
        if let solution, tank.gunReady, solution.distance <= fireDistance, abs(diff) < tolerance, rangeIsRight,
           world.shellPathIsClear(from: tank.position, to: meetTile),
           ownBuilderIsSafe(from: meetTile, explosion: Vec2f(x: tank.position.x + cosf(angle) * tank.gunRange,
                                                             y: tank.position.y - sinf(angle) * tank.gunRange),
                            gameState: gameState) {
            cmd.fire = true
            builderHunt.shot?.lastFireTick = tickCount
        }
    }

    /// Returns true when a shell that explodes at `explosion`, or on the
    /// solid tile `meetTile`, cannot kill the own builder: the builder is in
    /// the tank, or it and the tile that it goes to are more than
    /// `builderShotOwnBuilderMargin` tiles from both.
    private func ownBuilderIsSafe(from meetTile: TilePos, explosion: Vec2f, gameState: GSRobotGameState) -> Bool {
        guard gameState.builderstate != 1 else { return true }
        let target = TilePos(x: Int(gameState.buildertargetx), y: Int(gameState.buildertargety))
        for point in [gameState.builderposition, target.vec2f] {
            if distance(point, explosion) < builderShotOwnBuilderMargin
                || distance(point, meetTile.vec2f) < builderShotOwnBuilderMargin {
                return false
            }
        }
        return true
    }

    /// Ends the shot at a builder and goes back to the goal before it. The
    /// tank does not shoot the builder of the same player for `pause` steps.
    private func endBuilderShot(pause: Int) {
        if pause > 0, let shot = builderHunt.shot {
            builderHunt.pausedUntil[shot.player] = tickCount + pause
        }
        let resume = builderHunt.shot?.resumeState ?? .scanning
        builderHunt.shot = nil
        switch resume {
        case .refueling where refuel.base != nil:
            state = .refueling
        case .defending where defence != nil:
            state = .defending
        case .gettingTrees where treeSupply.trip != nil:
            state = .gettingTrees
        case .buildingBoat where boat.site != nil:
            state = .buildingBoat
        default:
            route.path = nil
            state = .scanning
        }
    }
}
