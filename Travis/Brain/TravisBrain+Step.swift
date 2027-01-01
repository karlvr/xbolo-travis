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
    func noteDeath() {
        if wasAlive {
            NSLog("[Brain] Tank died — resetting state")
            NSLog("[Brain] Tank died carrying %d pillboxes and %d trees, builder state %d", stocks.pills, stocks.trees, builderWatch.lastState.rawValue)
            NSLog("[Brain] Chase so far: %@ (hits on the tank: %d by tanks, %d by pillboxes, %d unknown)", chaseWatch.summary,
                  chaseWatch.hitCounts.tanks, chaseWatch.hitCounts.pillboxes, chaseWatch.hitCounts.unknown)
            DangerLog.shared?.recordDeath(tick: gameState.tick, armourBefore: lastArmour)
            FlightLog.shared?.recordDeath(tick: gameState.tick, player: Int(gameState.playernumber))
            flightOverride = nil
            world.deathSpots = Array((world.deathSpots + [lastTankTile]).suffix(maxDeathSpots))
            noteDeathNearBase(at: lastTankTile)
            noteDeathNearPills(at: lastTankTile)
            resetBrainState()
        }
        wasAlive = false
    }

    /// Notes a new tank and the loss of the builder. Call this on each step of a
    /// live tank, before the other observations.
    func noteSpawnAndBuilder() {
        if !wasAlive {
            // The tank spawned here, at the start or after a death. Its
            // stocks now are those of a new tank.
            deathRefuel.respawn.noteSpawn(at: tilePosFromVec2f(gameState.tankposition), shells: stocks.shells)
            lastSpawnTick = tickCount
            if deathRefuel.respawn.lastSpawnShells != nil && deathRefuel.logged != deathRefuel.respawn.deathRefuels {
                deathRefuel.logged = deathRefuel.respawn.deathRefuels
                NSLog("[Brain] A new tank has %d shells, so a death %@ the tank", stocks.shells,
                      deathRefuel.respawn.deathRefuels ? "refuels" : "does not refuel")
            }
        }
        if builderWatch.lastState != .dead && gameState.builder == .dead && wasAlive {
            NSLog("[Brain] Builder lost")
            noteOwnBuilderDeath()
        }
        builderWatch.lastState = gameState.builder
        wasAlive = true
    }

    /// Updates the world model and every tracker from the game state.
    func observeGame() {
        route.stepsSincePlan += 1
        let armourBefore = lastArmour
        if stocks.armour < lastArmour {
            lastHitTick = gameState.tick
        }
        lastArmour = stocks.armour
        builderWatch.position = gameState.builderposition
        lastTankPosition = gameState.tankposition
        world.openBlockedTiles(at: tickCount)

        // Update world model
        world.urgentCrossing = isUrgentCrossing()
        world.shellsArePlentiful = hasPlentifulShells()
        world.wading = wadingForEscape()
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
        updateChaseWatch()
        for player in enemyWatch.update(gameState: gameState, enemies: world.enemyTanks) {
            NSLog("[Brain] Hit the tank of player %d: about %.0f armour left", player,
                  enemyWatch.armour(of: player, at: gameState.tick))
        }
        threatWatch.update(world: world, tank: gameState.tankposition, step: tickCount)
        enemySightings.update(enemies: world.enemyTanks, step: tickCount)
        posture = Posture.choose(hasOpponents: world.hasOpponents, threats: threatWatch,
                                 carriedPills: Int(stocks.pills), at: tickCount,
                                 alwaysAttrition: PlayStyle.current.alwaysBuildsForts)
        world.risk = posture.risk
        pillHeat.update(pills: world.pills, tick: gameState.tick)
        pillRepairs.update(pills: world.pills, tick: gameState.tick)
        baseContests.update(bases: world.bases, tick: gameState.tick)
        world.hotPills = pillHeat.pills(firingFasterThan: hotPillInterval)
        world.inHurry = isInHurry
        if Parameters.paths.hitCostPaths {
            world.pillIntervals = pillHeat.roundedIntervals()
            world.attackedPill = state.pillAttack?.pill
        }
        MotionLog.shared?.record(tick: gameState.tick, gameState: gameState, world: world, fighting: state.opponent)
        if let log = DangerLog.shared, tickCount - lastSpawnTick > 1 {
            log.record(tick: gameState.tick, gameState: gameState, armourBefore: armourBefore, world: world,
                       heat: pillHeat, attacked: state.pillAttack?.pill)
        }
    }

    /// Searches for a new path when the tank got or lost a boat, because the cost
    /// of water changes.
    func noteBoatChange() {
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
    func observeSurroundings() {
        traffic.record(tankTile, onFoot: gameState.tankhasboat == 0)
        watchBuilder()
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
    func abandonGoalWhenLost() {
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
                                    angle: gameState.tankangle,
                                    tryingToMove: isMovingState && tickCount - groundWork.wallPressTick > 1,
                                    obstructed: gameState.tankobstructed)
        if stuck && state.kind != .scanning {
            NSLog("[Brain] Stuck at (%d, %d)%@ — abandoning current goal: %@",
                  tankTile.x, tankTile.y, gameState.tankobstructed ? " against terrain" : "", "\(state.kind)")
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
            giveUpGoal()
            progress.reset()
            route.path = nil
            state = .scanning
        }
    }

    /// Leaves what the tank could not reach alone for a while. The same drive
    /// would fail again at once.
    private func giveUpGoal() {
        func leaveAlone(_ goal: TilePos) {
            route.unreachable.pause(goal, for: Route.unreachableCooldown, at: tickCount)
        }
        switch state {
        case .navigatingToBase(let base), .attackingBase(let base), .refueling(let base):
            leaveAlone(base.pos)
        case .retreatingToRefuel(let base):
            if let base { leaveAlone(base.pos) }
        case .attackingPill(let attack):
            if let pill = world.pill(number: attack.pill) { leaveAlone(pill.pos) }
        case .exploring(let place):
            if let place { exploration.memory.noteFailure(of: chunkFor(place.tile), at: tickCount) }
        case .defending(let defence):
            leaveAlone(defence.anchor)
        case .repairingPill(let number, _):
            repairs.paused.pause(number, for: repairTripPause, at: tickCount)
        case .gettingTrees(let trip):
            noteFailedTrees(at: trip.forest)
            treeSupply.tripPause.start(at: tankTile, for: treeTripRetrySteps, now: tickCount)
        case .spiking(let plan):
            spikes.failedSpots.pause(plan.spot, for: spikeRetrySteps, at: tickCount)
        case .fetchingBuilder:
            pauseBuilderFetch()
        case .landingWork(let work):
            // The next wall can lie past the same obstacle.
            if case .cover = work.kind { landings.coverPausedUntil = tickCount + Route.unreachableCooldown }
            endLandingWork()
        case .scanning, .escaping, .fightingTank, .buildingBoat, .angeringPill, .shootingBuilder:
            break
        }
    }

    /// Weighs a retreat against the current goal, and starts a retreat or a pickup
    /// before it. Under the fire of a pillbox, the attack ends the fight itself: a
    /// turn away costs more armour.
    func considerSupplies() {
        // A boat that leaves the fire goes on until it is out: a retreat would
        // end the escape, and the fire would start it again.
        // The same holds for a tank that leaves the fire of a hot pillbox.
        let underPillFire = state.isUnderPillFire
            || (state.kind == .escaping && (gameState.tankhasboat != 0 || hotPillThatFires != nil))
        fightOrFlight = makeFightOrFlight()
        if let log = FlightLog.shared {
            log.explore(&fightOrFlight, override: &flightOverride, tick: gameState.tick, player: Int(gameState.playernumber))
            log.record(fightOrFlight, tick: gameState.tick, player: Int(gameState.playernumber), state: "\(state.kind)")
        }
        if let pill = pickupBeforeRefuel() {
            if state.pillAttack?.pill != pill.number {
                NSLog("[Brain] Picking up the dead pillbox %d before the refuel, with %d armour", pill.number, stocks.armour)
                noteRule("pickupBeforeRefuel")
                startPillAttack(pill)
            }
        } else if retreatComesFirst && state.kind != .retreatingToRefuel && state.kind != .refueling && !underPillFire
            && !finishesWeakPill && !isOnShelterTrip && !refuelsOnBaseNearWay && !isCommittedToFight {
            transitionToRetreat()
        }
    }

    /// True when the tank needs to refuel and does better to retreat than to
    /// fight. A goal that a retreat would end at once must not start then.
    var retreatComesFirst: Bool {
        return shouldRetreat() && fightOrFlight.advice != .fight
    }

    /// Leaves the range of a hot pillbox when the tank is in a boat. One hit sinks
    /// the boat, and the tank drowns. A calm pillbox fires so seldom that a boat
    /// can pass it.
    func considerLeavingFireInBoat() {
        let hotPillFires = world.pillsThreatening(tankTile).contains {
            pillHeat.fireInterval(of: $0.number) < PillHeatTracker.calmInterval
        }
        if gameState.tankhasboat != 0 && state.kind != .escaping && hotPillFires,
           let safe = world.nearestSafeTile(from: tankTile) {
            NSLog("[Brain] In a boat in the range of a hot pillbox — escaping")
            planPathToTarget(from: tankTile, to: safe)
            state = .escaping(to: safe)
        }
    }

    /// The hot hostile pillbox that fires at the tank on its tile, or nil. With
    /// `Parameters.fights.leavesHotFire` off, it is always nil.
    var hotPillThatFires: PillInfo? {
        guard Parameters.fights.leavesHotFire else { return nil }
        // A fight with a tank is worse under the fire of any pillbox, hot or not.
        let anyFire = Parameters.fights.leavesPillsToFight && state.kind == .fightingTank
        return world.pillsThreatening(tankTile).first {
            (anyFire || world.hotPills.contains($0.number)) && !enemyDrawsFire(of: $0)
        }
    }

    /// Leaves the range of a hot pillbox that the tank does not attack. Such a
    /// pillbox takes all the armour of a tank in a few seconds, so the tank goes at
    /// once, not when its armour is low. It leaves the base that it went for alone
    /// for a while. A tank that attacks a pillbox or drives to a base to refuel
    /// weighs the fire itself.
    func considerLeavingHotFire() {
        switch state {
        case .attackingPill, .escaping, .retreatingToRefuel, .refueling:
            return
        case .scanning:
            // The next goal can be an attack on this same pillbox.
            return
        default:
            break
        }
        guard let pill = hotPillThatFires, let safe = world.nearestSafeTile(from: tankTile) else { return }
        NSLog("[Brain] Pillbox %d is hot and fires at the tank in the state %@ — leaving its range, with %d armour",
              pill.number, "\(state.kind)", stocks.armour)
        switch state {
        case .navigatingToBase(let base), .attackingBase(let base):
            route.unreachable.pause(base.pos, for: Route.unreachableCooldown, at: tickCount)
        case .fightingTank:
            fight.cooldownUntil = gameState.tick + fightCooldownTicks
        default:
            break
        }
        planPathToTarget(from: tankTile, to: safe)
        state = .escaping(to: safe)
    }

    /// Runs the handler of the current state.
    func runState(cmd: GSRobotCommandState) {
        switch state {
        case .scanning:
            handleScanning(cmd: cmd)
        case .navigatingToBase:
            handleNavigating(cmd: cmd)
        case .attackingBase:
            handleAttacking(cmd: cmd)
        case .retreatingToRefuel:
            handleRetreating(cmd: cmd)
        case .refueling:
            handleRefueling(cmd: cmd)
        case .exploring:
            handleExploring(cmd: cmd)
        case .escaping:
            handleEscaping(cmd: cmd)
        case .attackingPill:
            handleAttackingPill(cmd: cmd)
        case .fightingTank:
            handleFightingTank(cmd: cmd)
        case .buildingBoat:
            handleBuildingBoat(cmd: cmd)
        case .angeringPill:
            handleAngeringPill(cmd: cmd)
        case .fetchingBuilder:
            handleFetchingBuilder(cmd: cmd)
        case .repairingPill:
            handleRepairingPill(cmd: cmd)
        case .spiking:
            handleSpiking(cmd: cmd)
        case .landingWork:
            handleLandingWork(cmd: cmd)
        case .gettingTrees:
            handleGettingTrees(cmd: cmd)
        case .defending:
            handleDefending(cmd: cmd)
        case .shootingBuilder:
            handleShootingBuilder(cmd: cmd)
        }
    }

    /// Adds the commands that do not depend on the state: the shots at enemy tanks
    /// in the line of fire, the work of the builder and the dodge of shells.
    func completeCommands(cmd: GSRobotCommandState) {
        // Fire at an enemy tank in the line of fire, in any state. The fight
        // controller fires in a fight, and a shot at a builder needs its own
        // gun range.
        if state.kind != .fightingTank && state.kind != .shootingBuilder {
            fireAtEnemyInLine(cmd: cmd)
        }

        waitForBuilder(cmd: cmd)
        useBuilder(cmd: cmd)
        holdForTrees(cmd: cmd)
        leaveWater(cmd: cmd)

        // With no goal, stop: the tank keeps its speed until it brakes, and
        // it can coast into the sea.
        if goalTile == nil && !cmd.accelerate && !cmd.decelerate {
            cmd.decelerate = true
        }

        // Change speed when a shell will hit the tank. Under a pillbox's fire
        // the tank faces the pillbox, and a change of speed does not help. The
        // fight controller dodges in a fight.
        if state.kind != .fightingTank && !state.isUnderPillFire && !standsForRefuel {
            applyShellDodging(cmd: cmd)
        }
        brakeBeforeDeepWater(cmd: cmd)

        // A shell can kill the tank's own builder.
        if cmd.fire && hazards.shotEndangersBuilder(gameState: gameState, world: world) {
            cmd.fire = false
        }
        if cmd.buildercommand != .BUILDERNILL {
            attackWatch.noteOwnWork(at: TilePos(x: Int(cmd.builderx), y: Int(cmd.buildery)), tick: tickCount)
        }
    }
}
