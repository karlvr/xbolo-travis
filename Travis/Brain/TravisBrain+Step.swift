//
//  TravisBrain+Step.swift
//  Travis
//
//  The phases of one step of the brain.
//

import Foundation
import BoloKit

extension TravisBrain {

    /// The steps for which a hostile base that stopped the tank stays closed
    /// to paths (a minute).
    var blockedBaseDuration: Int { 3000 }
    /// The steps for which the tile of an enemy tank that stopped the tank
    /// stays closed to paths (10 seconds). A tank moves, so its tile opens
    /// sooner than a base.
    var blockedTankDuration: Int { 500 }
    /// The greatest distance in tiles between the centres of two tanks that
    /// touch, with a margin.
    var touchingTankDistance: Float { 1.0 }

    /// Prepares the brain for a new tank, on the first step after a death. The
    /// state machine must not run for a dead tank: its armour and its position
    /// are not valid.
    func noteDeath(gameState: GSRobotGameState) {
        if wasAlive {
            NSLog("[Brain] Tank died — resetting state")
            NSLog("[Brain] Tank died carrying %d pillboxes and %d trees, builder state %d", stocks.pills, stocks.trees, builderWatch.lastState)
            NSLog("[Brain] Chase so far: %@ (hits on the tank: %d by tanks, %d by pillboxes, %d unknown)", chaseWatch.summary,
                  chaseWatch.hitCounts.tanks, chaseWatch.hitCounts.pillboxes, chaseWatch.hitCounts.unknown)
            DangerLog.shared?.recordDeath(tick: gameState.tick, armourBefore: lastArmour)
            FlightLog.shared?.recordDeath(tick: gameState.tick, player: Int(gameState.playernumber))
            flightOverride = nil
            world.deathSpots = Array((world.deathSpots + [lastTankTile]).suffix(maxDeathSpots))
            noteDeathNearBase(at: lastTankTile)
            resetBrainState()
        }
        wasAlive = false
    }

    /// Notes a new tank and the loss of the builder. Call this on each step of a
    /// live tank, before the other observations.
    func noteSpawnAndBuilder(gameState: GSRobotGameState) {
        if !wasAlive {
            // The tank spawned here, at the start or after a death. Its
            // stocks now are those of a new tank.
            deathRefuel.respawn.noteSpawn(at: tilePosFromVec2f(gameState.tankposition), shells: gameState.tankshells)
            lastSpawnTick = tickCount
            if deathRefuel.respawn.lastSpawnShells != nil && deathRefuel.logged != deathRefuel.respawn.deathRefuels {
                deathRefuel.logged = deathRefuel.respawn.deathRefuels
                NSLog("[Brain] A new tank has %d shells, so a death %@ the tank", gameState.tankshells,
                      deathRefuel.respawn.deathRefuels ? "refuels" : "does not refuel")
            }
        }
        if builderWatch.lastState != 0 && gameState.builderstate == 0 && wasAlive {
            NSLog("[Brain] Builder lost")
            noteOwnBuilderDeath(gameState: gameState)
        }
        builderWatch.lastState = gameState.builderstate
        wasAlive = true
    }

    /// Updates the world model and every tracker from the game state.
    func observeGame(gameState: GSRobotGameState) {
        route.stepsSincePlan += 1
        let armourBefore = lastArmour
        if gameState.tankarmor < lastArmour {
            lastHitTick = gameState.tick
        }
        lastArmour = gameState.tankarmor
        stocks = TankStocks(shells: gameState.tankshells, trees: gameState.tanktrees, pills: gameState.tankpillcount,
                            armour: gameState.tankarmor, mines: gameState.tankmines)
        builderWatch.position = gameState.builderposition
        lastTankPosition = gameState.tankposition
        world.openBlockedTiles(at: tickCount)

        // Update world model
        world.urgentCrossing = isUrgentCrossing(gameState: gameState)
        world.update(from: gameState)
        gameTick = gameState.tick
        exploration.memory.noteView(from: tilePosFromVec2f(gameState.tankposition), at: tickCount)
        friendlyStocks.update(from: gameState)
        let passedBefore = hostileArmour.passedShells
        hostileArmour.update(from: gameState, firedAt: baseAttack.firedAt)
        if hostileArmour.passedShells != passedBefore {
            NSLog("[Brain] A shell flew on past a hostile base at tick %d — it has less than 5 armour", gameState.tick)
        }
        baseAttack.firedAt = nil
        updateChaseWatch(gameState: gameState)
        for player in enemyWatch.update(gameState: gameState, enemies: world.enemyTanks) {
            NSLog("[Brain] Hit the tank of player %d: about %.0f armour left", player,
                  enemyWatch.armour(of: player, at: gameState.tick))
        }
        threatWatch.update(world: world, tank: gameState.tankposition, step: tickCount)
        posture = Posture.choose(hasOpponents: world.hasOpponents, threats: threatWatch,
                                 carriedPills: Int(gameState.tankpillcount), at: tickCount,
                                 alwaysAttrition: PlayStyle.current.alwaysBuildsForts)
        world.risk = posture.risk
        pillHeat.update(pills: world.pills, tick: gameState.tick)
        pillRepairs.update(pills: world.pills, tick: gameState.tick)
        baseContests.update(bases: world.bases, tick: gameState.tick)
        world.hotPills = pillHeat.pills(firingFasterThan: hotPillInterval)
        world.inHurry = isInHurry
        if TakeParameters.active.hitCostPaths > 0 {
            world.pillIntervals = pillHeat.roundedIntervals()
            world.attackedPill = state == .attackingPill ? pillAttack?.pill : nil
        }
        MotionLog.shared?.record(tick: gameState.tick, gameState: gameState, world: world, fighting: fight.player)
        if let log = DangerLog.shared, tickCount - lastSpawnTick > 1 {
            log.record(tick: gameState.tick, gameState: gameState, armourBefore: armourBefore, world: world,
                       heat: pillHeat, attacked: state == .attackingPill ? pillAttack?.pill : nil)
        }
    }

    /// Searches for a new path when the tank got or lost a boat, because the cost
    /// of water changes.
    func noteBoatChange(gameState: GSRobotGameState) {
        let currentHasBoat = gameState.tankhasboat != 0
        if currentHasBoat != lastHadBoat {
            NSLog("[Brain] Boat status changed: %@", currentHasBoat ? "got boat" : "lost boat")
            if currentHasBoat && tickCount - lastSpawnTick > 5 {
                // A boat reaches places that the tank could not reach before.
                exploration.memory.forgetFailures()
                exploration.reachableMapSeen = false
            }
            route.restart()
        }
        lastHadBoat = currentHasBoat
    }

    /// Notes the drives of the tanks, the forest that enemies cut, and the dangers
    /// to the builder.
    func observeSurroundings(gameState: GSRobotGameState, tankTile: TilePos) {
        traffic.record(tankTile, onFoot: gameState.tankhasboat == 0)
        if tickCount % 10 == 0 { attackWatch.update(world: world, tick: tickCount) }
        for enemy in world.enemyTanks {
            enemyTraffic[enemy.player, default: TileTraffic()].record(tilePosFromVec2f(enemy.position), onFoot: true)
        }
        noteEnemyHarvests()
        hazards.update(gameState: gameState, opponents: world.hasOpponents)
        if let shots = groundWork.wallShots, world.tile(at: shots.wall) == .rubbleTile {
            hazards.noteCleared(shots.wall)
        }
    }

    /// Goes back to scanning when the tank is at another place than its goal
    /// assumes, or when it drives but does not move.
    func abandonGoalWhenLost(gameState: GSRobotGameState, tankTile: TilePos) {
        // Detect respawn: tank teleported far away (spawned at a new location).
        let teleported = lastTankTile.x >= 0
            && (abs(tankTile.x - lastTankTile.x) > 5 || abs(tankTile.y - lastTankTile.y) > 5)
        if teleported {
            NSLog("[Brain] Respawn detected at (%d, %d)", tankTile.x, tankTile.y)
            resetBrainState()
        }
        // Detect being stuck: if the tank drives but makes no progress,
        // abandon the current target.
        let stuck = progress.update(position: gameState.tankposition,
                                    tick: gameState.tick,
                                    tryingToMove: isMovingState && tickCount - groundWork.wallPressTick > 1,
                                    obstructed: gameState.tankobstructed)
        if stuck && state != .scanning {
            NSLog("[Brain] Stuck at (%d, %d)%@ — abandoning current goal",
                  tankTile.x, tankTile.y, gameState.tankobstructed ? " against terrain" : "")
            // A hostile base with 10 armour or more stops the tank. Paths go
            // through hostile bases, because a tank captures one with 9 armour
            // or less on its way, so close this one to paths for a while.
            if let next = route.path?.nextWaypoint(from: tankTile), world.tile(at: next) == .hostileBaseTile {
                NSLog("[Brain] A hostile base at (%d, %d) blocks the way", next.x, next.y)
                world.block(next, until: tickCount + blockedBaseDuration)
            }
            // An enemy tank also stops the tank, for example on a road
            // between walls or in front of a base. Close its tile to paths
            // for a short time, so that the path goes around it.
            for enemy in world.enemyTanks where distance(enemy.position, gameState.tankposition) < touchingTankDistance {
                let tile = tilePosFromVec2f(enemy.position)
                if tile != tankTile {
                    NSLog("[Brain] An enemy tank at (%d, %d) blocks the way", tile.x, tile.y)
                    world.block(tile, until: tickCount + blockedTankDuration)
                }
            }
            if state == .fetchingBuilder {
                // The same drive would fail again at once.
                pauseBuilderFetch()
            }
            if state == .spiking, let plan = spikes.plan {
                spikes.failedSpots[plan.spot] = tickCount + spikeRetrySteps
                spikes.plan = nil
            }
            if state == .attackingPill {
                if let attack = pillAttack, let pill = world.pill(number: attack.pill) {
                    route.unreachable[pill.pos] = tickCount
                }
                pillAttack = nil
            } else if let target = baseAttack.target {
                route.unreachable[target.pos] = tickCount
            }
            if let target = exploration.target {
                exploration.memory.noteFailure(of: chunkFor(target), at: tickCount)
                exploration.target = nil
            }
            progress.reset()
            route.path = nil
            state = .scanning
        }
    }

    /// Weighs a retreat against the current goal, and starts a retreat or a pickup
    /// before it. Under the fire of a pillbox, the attack ends the fight itself: a
    /// turn away costs more armour.
    func considerSupplies(gameState: GSRobotGameState, tankTile: TilePos) {
        let underPillFire = state == .attackingPill && (pillAttack?.underFire ?? false)
        fightOrFlight = makeFightOrFlight(gameState: gameState, tankTile: tankTile)
        if let log = FlightLog.shared {
            log.explore(&fightOrFlight, override: &flightOverride, tick: gameState.tick, player: Int(gameState.playernumber))
            log.record(fightOrFlight, tick: gameState.tick, player: Int(gameState.playernumber), state: "\(state)")
        }
        if let pill = pickupBeforeRefuel(gameState: gameState, tankTile: tankTile) {
            if state != .attackingPill || pillAttack?.pill != pill.number {
                NSLog("[Brain] Picking up the dead pillbox %d before the refuel, with %d armour", pill.number, gameState.tankarmor)
                noteRule("pickupBeforeRefuel")
                startPillAttack(pill)
            }
        } else if shouldRetreat(gameState: gameState) && state != .retreatingToRefuel && state != .refueling && !underPillFire
            && fightOrFlight.advice != .fight && !finishesWeakPill && !isOnShelterTrip {
            transitionToRetreat(tankTile: tankTile)
        }
    }

    /// Leaves the range of a hot pillbox when the tank is in a boat. One hit sinks
    /// the boat, and the tank drowns. A calm pillbox fires so seldom that a boat
    /// can pass it.
    func considerLeavingFireInBoat(gameState: GSRobotGameState, tankTile: TilePos) {
        let hotPillFires = world.pillsThreatening(tankTile).contains {
            pillHeat.fireInterval(of: $0.number) < PillHeatTracker.calmInterval
        }
        if gameState.tankhasboat != 0 && state != .escaping && hotPillFires,
           let safe = world.nearestSafeTile(from: tankTile) {
            NSLog("[Brain] In a boat in the range of a hot pillbox — escaping")
            escapeTarget = safe
            planPathToTarget(from: tankTile, to: safe)
            state = .escaping
        }
    }

    /// Runs the handler of the current state.
    func runState(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        switch state {
        case .scanning:
            handleScanning(cmd: cmd, gameState: gameState, tankTile: tankTile)
        case .navigatingToBase:
            handleNavigating(cmd: cmd, gameState: gameState, tankTile: tankTile)
        case .attackingBase:
            handleAttacking(cmd: cmd, gameState: gameState, tankTile: tankTile)
        case .retreatingToRefuel:
            handleRetreating(cmd: cmd, gameState: gameState, tankTile: tankTile)
        case .refueling:
            handleRefueling(cmd: cmd, gameState: gameState, tankTile: tankTile)
        case .exploring:
            handleExploring(cmd: cmd, gameState: gameState, tankTile: tankTile)
        case .escaping:
            handleEscaping(cmd: cmd, gameState: gameState, tankTile: tankTile)
        case .attackingPill:
            handleAttackingPill(cmd: cmd, gameState: gameState, tankTile: tankTile)
        case .fightingTank:
            handleFightingTank(cmd: cmd, gameState: gameState, tankTile: tankTile)
        case .buildingBoat:
            handleBuildingBoat(cmd: cmd, gameState: gameState, tankTile: tankTile)
        case .angeringPill:
            handleAngeringPill(cmd: cmd, gameState: gameState, tankTile: tankTile)
        case .fetchingBuilder:
            handleFetchingBuilder(cmd: cmd, gameState: gameState, tankTile: tankTile)
        case .repairingPill:
            handleRepairingPill(cmd: cmd, gameState: gameState, tankTile: tankTile)
        case .spiking:
            handleSpiking(cmd: cmd, gameState: gameState, tankTile: tankTile)
        case .landingWork:
            handleLandingWork(cmd: cmd, gameState: gameState, tankTile: tankTile)
        case .gettingTrees:
            handleGettingTrees(cmd: cmd, gameState: gameState, tankTile: tankTile)
        case .defending:
            handleDefending(cmd: cmd, gameState: gameState, tankTile: tankTile)
        case .shootingBuilder:
            handleShootingBuilder(cmd: cmd, gameState: gameState, tankTile: tankTile)
        }
    }

    /// Adds the commands that do not depend on the state: the shots at enemy tanks
    /// in the line of fire, the work of the builder and the dodge of shells.
    func completeCommands(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        // Fire at an enemy tank in the line of fire, in any state. The fight
        // controller fires in a fight, and a shot at a builder needs its own
        // gun range.
        if state != .fightingTank && state != .shootingBuilder {
            fireAtEnemyInLine(cmd: cmd, gameState: gameState)
        }

        waitForBuilder(cmd: cmd, gameState: gameState, tankTile: tankTile)
        useBuilder(cmd: cmd, gameState: gameState, tankTile: tankTile)

        // With no goal, stop: the tank keeps its speed until it brakes, and
        // it can coast into the sea.
        if goalTile == nil && !cmd.accelerate && !cmd.decelerate {
            cmd.decelerate = true
        }

        // Change speed when a shell will hit the tank. Under a pillbox's fire
        // the tank faces the pillbox, and a change of speed does not help. The
        // fight controller dodges in a fight.
        if state != .fightingTank && !(state == .attackingPill && (pillAttack?.underFire ?? false)) && !standsForRefuel {
            applyShellDodging(cmd: cmd, gameState: gameState)
        }

        // A shell can kill the tank's own builder.
        if cmd.fire && hazards.shotEndangersBuilder(gameState: gameState, world: world) {
            cmd.fire = false
        }
        if cmd.buildercommand != .BUILDERNILL {
            attackWatch.noteOwnWork(at: TilePos(x: Int(cmd.builderx), y: Int(cmd.buildery)), tick: tickCount)
        }
    }
}
