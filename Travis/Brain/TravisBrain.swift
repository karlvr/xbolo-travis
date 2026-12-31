//
//  TravisBrain.swift
//  Travis
//
//  The state machine of the brain and its goals: bases, refuelling and
//  safety. The files TravisBrain+*.swift add exploration, pillbox
//  attacks, tank fights, the builder and walls.
//

import Foundation
import BoloKit

// MARK: - Exploration Chunk

/// A coarse grid position, for the places that the tank could not reach.
struct ChunkPos: Hashable {
    let cx: Int
    let cy: Int
}

// MARK: - Brain State Machine

/// The goal that the brain works on now.
enum BrainState {
    case scanning              // Looking for a target base
    case navigatingToBase      // Driving toward a target base
    case attackingBase         // Shooting at a hostile base
    case retreatingToRefuel   // Heading back to a friendly base
    case refueling            // Sitting on a friendly base restocking
    case exploring             // No known targets — exploring unexplored map areas
    case escaping              // Nothing to do — leaving the range of hostile pillboxes
    case attackingPill         // Shooting a pillbox to armour 0, then picking it up
    case fightingTank          // Shooting an enemy tank that is near
    case buildingBoat          // Building a boat on a river, to reach other islands
    case angeringPill          // Shooting a friendly pillbox so that it fires fast at an enemy tank
    case fetchingBuilder       // Driving to the builder, which cannot walk back to the tank
    case landingWork           // Opening a way to the landing tile of the own builder, or walling in that of an enemy builder
    case repairingPill         // Driving near a badly damaged friendly pillbox, so that the builder repairs it
    case spiking               // Driving near a spike tile, so that the builder puts a pillbox there
    case gettingTrees          // Driving to forest and sending the builder for trees that a goal needs
    case defending             // Driving to a defended base or a friendly pillbox that an enemy tank threatens, and fighting from there
    case shootingBuilder       // Standing and shooting an enemy builder that is out of its tank
}

/// The stocks of the tank on this step, for the decisions that do not get the
/// game state.
struct TankStocks {
    var shells: Int32 = 0
    var trees: Int32 = 0
    /// The pillboxes that the tank carries.
    var pills: Int32 = 0
    var armour: Int32 = 0
    var mines: Int32 = 0
}

/// A wall that the tank shoots to rubble, as the place of a pillbox.
struct PillWallWork {
    let tile: TilePos
    /// The step at which the tank started to shoot.
    let startTick: Int
}

// MARK: - Travis Brain

/// A robot brain that captures bases, explores the map, attacks and captures
/// pillboxes, fights enemy tanks and refuels when it runs low. It is a state
/// machine (`BrainState`) on top of the world model, the pathfinder and the
/// steering.
///
/// Use it as the principal class of a robot bundle. Each call of
/// `stepXBoloRobot(with:)` takes one game state and returns the keys and the
/// builder task for it.
public class TravisBrain: NSObject, GSRobotProtocol {

    // Components
    let world = WorldModel()
    var pathfinder: Pathfinder!
    let steering = SteeringController()
    let aiming = AimingController()
    let dodger = ShellDodger(keepsSpeed: TakeParameters.active.dodgeKeepsSpeed > 0)
    /// The classical fight controller. It also aims and fires outside a fight.
    let classicalFighter = ClassicalFightController()
    /// The controller of the tank in the state `fightingTank`. It also dodges
    /// shells in that state.
    var fightController: FightController = NeuralFightController.fromEnvironment() ?? ClassicalFightController()

    // State
    var state: BrainState = .scanning {
        didSet {
            if state != oldValue {
                NSLog("[Brain] %@ → %@", "\(oldValue)", "\(state)")
                // An attempt to drive onto a base ends with the attack.
                baseAttack.captureTry = nil
                hiding.spot = nil
            }
        }
    }
    /// The capture of a base.
    var baseAttack = BaseAttack()
    /// The path to the goal.
    var route = Route()
    /// The refuel of the tank.
    var refuel = RefuelMemory()
    var tickCount = 0
    /// The game tick of the last game state.
    var gameTick: Int32 = 0
    var lastTankTile = TilePos(x: -1, y: -1)
    var progress = ProgressTracker()
    /// True when the tank was alive on the previous step.
    var wasAlive = false
    /// Where the own builder is, and the waits for it.
    var builderWatch = BuilderWatch()
    var lastHadBoat = false

    // Exploration state
    /// The exploration of the map.
    var exploration = Exploration()
    /// The step count of the last spawn of the tank.
    var lastSpawnTick = 0
    /// The tile that the brain drives to while it escapes pillbox range.
    var escapeTarget: TilePos?
    /// A turning dodge that the tank holds, and the tick at which it started.
    var heldDodge: (dodge: ShellDodger.Dodge, start: Int32)?
    /// The pillbox attack in progress, if any.
    var pillAttack: PillAttack?
    /// The estimated fire interval of each pillbox.
    var pillHeat = PillHeatTracker()
    var pillRepairs = PillRepairWatch()
    /// The recent changes of owner of the bases.
    var baseContests = BaseContestWatch()
    /// The stocks of the tank on this step.
    var stocks = TankStocks()
    /// The work on the forts of the player.
    var fortWork = FortWork()
    /// The spikes and forward pillboxes.
    var spikes = SpikeMemory()
    /// The step count from which the tank waits for its builder, or nil
    /// while it does not wait. The end of each wait goes to the log, with the
    /// last job of the builder.
    var builderWaitSince: Int? {
        didSet {
            guard let since = oldValue, builderWaitSince == nil else { return }
            NSLog("[Brain] Waited %d steps for the builder after %@", tickCount - since, lastBuilderJobName)
        }
    }
    /// The kind of the last job that the brain gave the builder, for the log.
    var lastBuilderJobName = "none"
    /// What the tank defends in the state `defending`.
    var defence: Defence?
    /// The shots at enemy builders.
    var builderHunt = BuilderHunt()
    /// The boat that the brain builds or needs.
    var boat = BoatWork()
    /// The decision records that wait for `debugInfo`, and the forced goal of
    /// a test.
    var decisions = DecisionRecorder()
    /// The position of the tank on this step.
    var lastTankPosition = Vec2f(x: 0, y: 0)
    /// The steps for which a hostile base that stopped the tank stays closed
    /// to paths (a minute).
    let blockedBaseDuration = 3000
    /// The steps for which the tile of an enemy tank that stopped the tank
    /// stays closed to paths (10 seconds). A tank moves, so its tile opens
    /// sooner than a base.
    let blockedTankDuration = 500
    /// The greatest distance in tiles between the centres of two tanks that
    /// touch, with a margin.
    let touchingTankDistance: Float = 1.0
    /// The stocks of each friendly base when the player last saw them, with an
    /// estimate for now. The status panel shows the stocks of only the nearest
    /// friendly base. A base refills slowly, so an empty base stays nearly
    /// empty for a long time.
    var friendlyStocks = FriendlyBaseStocks()
    /// The estimated armour of each hostile base, from the owner changes, the
    /// refill and the hits that the player sees.
    var hostileArmour = BaseArmourEstimates()
    /// The hits on a hostile base after which the tank tries to drive onto
    /// it, also when the estimate is 10 armour or more, because the estimate
    /// can be too high.
    let speculativeCaptureHits = 6
    /// The distance in tiles from the centre of a base within which a tank
    /// that drives onto it can be stopped by the base.
    let captureStopDistance: Float = 1.6
    /// The ticks of obstruction after which a tank has failed to drive onto a
    /// base (0.4 seconds).
    let captureObstructedLimit: Int32 = 20
    /// The ticks after which an attempt to drive onto a base has failed (5
    /// seconds).
    let captureTimeLimit: Int32 = 250
    /// The armour below which a base counts as empty. A base refills slowly,
    /// 1 armour each 1000/n ticks for n connected players, so 1 each 500
    /// ticks with 2 players. A base with less than this gives a
    /// damaged tank its armour too slowly.
    let emptyBaseArmour: Int32 = 20

    let chunkSize = 16  // The size of the chunks of the exploration memory, in tiles
    let maxExploreFailures = 3  // Give up on an explore target after this many failures

    public override required init() {
        super.init()
        pathfinder = Pathfinder(world: world)
        steering.world = world
    }

    public static var minimumRobotInterfaceVersionRequired: Int32 {
        return GS_ROBOT_CURRENT_INTERFACE_VERSION
    }

    public func stepXBoloRobot(with gameState: GSRobotGameState) -> GSRobotCommandState {
        let cmd = GSRobotCommandState()
        tickCount += 1
        acceptAllianceRequests(gameState: gameState, cmd: cmd)

        // Skip brain execution while the tank is dead. Running the state
        // machine during death corrupts state (shouldRetreat fires because
        // armor is 0, pathfinding fails from invalid position, etc.).
        // Reset state so we start clean on respawn.
        // A tank with 0 armour is still alive: the next hit kills it. So use
        // tankalive, not the armour.
        if !gameState.tankalive {
            if wasAlive {
                // Just died — reset everything for respawn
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
            return cmd
        }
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
        let stateBefore = state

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

        // Boat status changed — water costs flip, so force a replan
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

        let tankTile = tilePosFromVec2f(gameState.tankposition)
        traffic.record(tankTile, onFoot: !currentHasBoat)
        if tickCount % 10 == 0 { attackWatch.update(world: world, tick: tickCount) }
        for enemy in world.enemyTanks {
            enemyTraffic[enemy.player, default: TileTraffic()].record(tilePosFromVec2f(enemy.position), onFoot: true)
        }
        noteEnemyHarvests()
        hazards.update(gameState: gameState, opponents: world.hasOpponents)
        if let shots = groundWork.wallShots, world.tile(at: shots.wall) == .rubbleTile {
            hazards.noteCleared(shots.wall)
        }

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

        lastTankTile = tankTile
        updateRefuelsByDeath(tankTile: tankTile)

        // Check for critical situations that override current state. Under a
        // pillbox's fire, the attack ends the fight itself: a turn away costs
        // more armour.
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

        // In a boat, one hit sinks the boat and the tank drowns. A calm
        // pillbox fires once in 2 seconds, so a boat can pass it. A hot
        // pillbox fires many times a second, so a tank in a boat in its range
        // leaves the range first.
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

        considerFight(gameState: gameState)
        considerAngeringPill(gameState: gameState)
        considerLeavingFireLine(gameState: gameState, tankTile: tankTile)
        considerDefending(gameState: gameState, tankTile: tankTile)
        considerFetchingBuilder(gameState: gameState, tankTile: tankTile)
        considerShootingBuilder(gameState: gameState, tankTile: tankTile)
        considerLandingWork(gameState: gameState, tankTile: tankTile)
        considerBaseOnTheWay(tankTile: tankTile)
        noteSlowGroundOffPath(gameState: gameState, tankTile: tankTile)

        // Run state machine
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

        startTreesBeforePillAttack(from: stateBefore, gameState: gameState, tankTile: tankTile)
        applyForcedGoal(tankTile: tankTile, gameState: gameState)
        recordDecision(from: stateBefore, gameState: gameState, tankTile: tankTile)

//        NSLog("[Cmd] accel=%d decel=%d left=%d right=%d",
//              cmd.accelerate ? 1 : 0, cmd.decelerate ? 1 : 0,
//              cmd.left ? 1 : 0, cmd.right ? 1 : 0)

        return cmd
    }

    /// The fight with an enemy tank.
    var fight = FightMemory()
    /// The work that the builder went out for last, or nil when the builder
    /// went out for nothing that the brain checks.
    var builderJob: BuilderJob? {
        didSet { builderJobProgress = builderJob.map { _ in BuilderJobProgress(sentTick: tickCount) } }
    }
    /// When the brain sent the builder out for `builderJob`, and whether the
    /// builder has left the tank since.
    var builderJobProgress: BuilderJobProgress?
    /// The last slow tile off the path that the brain logged.
    var lastSlowTile: TilePos?
    /// What the brain learned about each pillbox.
    var pillMemory = PillMemory()
    /// The walls and roads on the way of the tank.
    var groundWork = GroundWork()
    /// The mines that the brain laid and shot at.
    var mineWork = MineWork()
    /// The landing tiles of builders, and the cover to clear.
    var landings = LandingMemory()

    /// The players whose alliance requests the brain accepted, so that it
    /// asks the game once for each request.
    var acceptedAllianceRequests: Set<Int> = []

    /// The most friendly bases at one time in this game.
    var peakBases = 0
    /// The work at a landing tile in the state `landingWork`.
    var landingWork: LandingWork?
    /// The trips for trees, and the forest near the paths.
    var treeSupply = TreeSupply()
    /// How often the tank drove onto each tile on foot in this game.
    var traffic = TileTraffic()
    /// How often each enemy tank drives onto each tile while the tank sees
    /// it, by player.
    var enemyTraffic: [Int: TileTraffic] = [:]
    /// The forest that the brain contests with enemies.
    var forestWar = ForestWar()
    /// The walls and roads that enemies build near friendly pillboxes.
    var attackWatch = AttackWatch()
    /// The step of the last drive home to each friendly pillbox for signs
    /// of an attack, by number.
    var signVisits: [Int: Int] = [:]
    /// The shells and mines that can kill the builder.
    var hazards = BuilderHazards()
    /// The times of the last threats from other players.
    var threatWatch = ThreatWatch()
    /// The estimated armour of each enemy tank.
    var enemyWatch = EnemyWatch()
    /// The hits for each second of chase that each enemy tank lands.
    var chaseWatch = ChaseWatch()
    /// The sum of the hits for each second of chase that the enemy tanks that
    /// hunt the tank land, on the last step. Several hunters hit more often
    /// than one.
    var huntersRate: Float = 0
    /// The sum of the hits for each second of chase that all the opponents land,
    /// on the last step.
    var opponentsRate: Float = 0
    /// The hiding in forest during a retreat.
    var hiding = Hiding()
    /// The game tick of the last fall of the tank's armour, and the armour on
    /// the last step. A tank on a base gains armour, so a fall is a hit.
    var lastHitTick: Int32 = -10000
    var lastArmour: Int32 = 0
    /// The weighing of a retreat against a fight, made on each step.
    var fightOrFlight = FightOrFlight(armour: Float(kMaxArmor), shells: 0, threat: nil, baseTiles: nil, profileRetreatArmour: 0)
    /// The advice that replaces the advice of the rules in a tuning build that
    /// tests the other choice (`FlightLog`), and the tick until which it holds.
    var flightOverride: FlightLog.Override?
    /// The stance that the brain chose at the last step.
    var posture = Posture.alone
    /// The recent work on the entries of the agenda.
    var agendaMemory = AgendaMemory()
    /// The home bases and the phase of the game.
    var phasePlan = PhasePlan()
    /// The refuel behind walls.
    var shelterWork = ShelterWork()

    /// The comparison of a death with a drive to refuel.
    var deathRefuel = DeathRefuel()
    /// The tiles where the tank spawned. The game spawns the tank at the
    /// starts of the map, in a boat.
    var spawnPoints: Set<TilePos> { deathRefuel.respawn.points }

    /// The drives to repair friendly pillboxes.
    var repairs = RepairTrips()

    // MARK: - State Reset

    func resetBrainState() {
        state = .scanning
        shelterWork.plan = nil
        shelterWork.getsTrees = false
        baseAttack.target = nil
        route.path = nil
        refuel.base = nil
        route.stepsSincePlan = 0
        route.failCount = 0
        progress.reset()
        route.unreachable.removeAll()
        exploration.target = nil
        escapeTarget = nil
        pillAttack = nil
        baseAttack.captureTry = nil
        fight.player = nil
        hiding.spot = nil
        fortWork.angryPill = nil
        treeSupply.trip = nil
        boat.neededUntil = 0
        exploration.failCount = 0
        // Keep the exploration memory: a place that the tank could not reach
        // stays so after a respawn.
        exploration.isRevisit = false
    }

    /// The number of the last enemy base that a raid went for, so that the
    /// log shows each raid once.
    var lastRaidLog: Int?
}
