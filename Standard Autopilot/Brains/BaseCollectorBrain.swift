//
//  BaseCollectorBrain.swift
//  Standard Autopilot
//
//  The state machine of the brain and its goals: bases, refuelling and
//  safety. The files BaseCollectorBrain+*.swift add exploration, pillbox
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

/// An attempt to drive onto a hostile base. A base with 10 armour or more
/// stops the tank, so the attempt ends when the base obstructs the tank for
/// `captureObstructedLimit` ticks or the time limit passes.
struct CaptureTry {
    let base: Int
    let startTick: Int32
    /// The tick at which the base started to obstruct the tank, or nil.
    var obstructedSince: Int32?
}

// MARK: - Base Collector Brain

/// A robot brain that captures bases, explores the map, attacks and captures
/// pillboxes, fights enemy tanks and refuels when it runs low. It is a state
/// machine (`BrainState`) on top of the world model, the pathfinder and the
/// steering.
///
/// Use it as the principal class of a robot bundle. Each call of
/// `stepXBoloRobot(with:)` takes one game state and returns the keys and the
/// builder task for it.
public class BaseCollectorBrain: NSObject, GSRobotProtocol {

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
                captureTry = nil
                hidingSpot = nil
            }
        }
    }
    var targetBase: BaseInfo?
    var currentPath: PathResult? {
        didSet { pathVersion += 1 }
    }
    /// The number of the current path. It changes each time the path changes.
    var pathVersion = 0
    /// The waypoints of the current path for `debugInfo`, made once per path.
    var debugPath: (version: Int, waypoints: [[Int]])?
    var refuelBase: BaseInfo?
    var tickCount = 0
    /// The game tick of the last game state.
    var gameTick: Int32 = 0
    var replanCounter = 0
    var pathFailCount = 0
    var lastTankTile = TilePos(x: -1, y: -1)
    var progress = ProgressTracker()
    /// True when the tank was alive on the previous step.
    var wasAlive = false
    /// The state of the builder on the previous step: 0 dead, 1 in the tank,
    /// 2 out of the tank.
    var lastBuilderState: Int32 = 1
    var lastHadBoat = false
    var unreachableTargets: [TilePos: Int] = [:]  // pos -> tick when it was blacklisted

    // Exploration state
    /// When the tank saw each part of the map, and the chunks where it could
    /// not reach a place to explore.
    var explorationMemory = ExplorationMemory()
    var exploreTarget: TilePos?
    /// True when the explore target is a place that the tank has not seen for
    /// a long time, and not a place with unknown tiles.
    var exploreIsRevisit = false
    var exploreFailCount = 0
    /// True when a round of exploration with a boat found no place left to
    /// reach. Then the brain stops its search for the unseen bases and
    /// pillboxes, until the tank can reach more of the map.
    var reachableMapSeen = false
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
    /// The friendly pillbox that the brain shoots to make it fire fast, and
    /// the step count at which it started.
    var angryPill: (pill: Int, startTick: Int)?
    /// The spike that the tank sets out to place, or nil.
    var spike: SpikePlan?
    /// The tiles of the spikes that the tank placed. The tank makes these
    /// pillboxes angry when an enemy tank is in their range.
    var spikeSpots: Set<TilePos> = []
    /// The tick before which the tank does not try a spike tile again, by tile.
    var failedSpikes: [TilePos: Int] = [:]
    /// The step count at which the builder last left the tank, or nil while
    /// it is in the tank or dead.
    var builderOutSince: Int?
    /// The builder state in the last step of the builder fetch check.
    var fetchBuilderState: Int32 = 1
    /// True when a new builder landed by parachute and is not back in the
    /// tank yet.
    var builderLanded = false
    /// The step count at which the tank gives up the current fetch of the
    /// builder.
    var fetchDeadline = 0
    /// The step count from which the builder, out of the tank, cannot walk
    /// to the tank, or nil while it can.
    var builderBlockedSince: Int?
    /// The step count until which the tank does not wait for its builder,
    /// after a failed fetch.
    var builderWaitPausedUntil = 0
    /// The position of the builder when it last moved, and the step count
    /// of that move.
    var builderStill = (position: Vec2f(x: 0, y: 0), tick: 0)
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
    /// The enemy builder that the tank shoots in the state `shootingBuilder`.
    var builderShot: BuilderShot?
    /// For each player, the step count until which the tank does not shoot
    /// the builder of that player again, after a shot that failed.
    var builderShotPausedUntil: [Int: Int] = [:]
    /// The position of the builder on this step, when it is out of the tank.
    var lastBuilderPosition = Vec2f(x: 0, y: 0)
    /// The river tile on which the builder builds a boat, and the land tile
    /// where the tank waits, while the brain builds a boat.
    var boatSite: (river: TilePos, stand: TilePos)?
    /// The step count until which the budget of trees counts a boat: the brain
    /// needed one at a goal that it could not reach on foot.
    var boatNeededUntil = 0
    /// The step count at which the brain started to build the boat.
    var boatBuildStartTick = 0
    /// The river tiles where the brain could not build a boat.
    var failedBoatSites: Set<TilePos> = []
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
    /// The attempt to drive onto the hostile base that the brain attacks, or
    /// nil while the tank shoots it.
    var captureTry: CaptureTry?
    /// The number of the hostile base that the brain aimed to fire at on the
    /// last step, or nil.
    var firedAtBase: Int?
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


    // How often to recalculate path (ticks)
    let replanInterval = 50  // Once per second
    let maxPathFailures = 3  // Give up on target after this many failures
    let unreachableCooldown = 500  // Re-try unreachable targets after ~10 seconds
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
                NSLog("[Brain] Tank died carrying %d pillboxes and %d trees, builder state %d", stocks.pills, stocks.trees, lastBuilderState)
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
            respawn.noteSpawn(at: tilePosFromVec2f(gameState.tankposition), shells: gameState.tankshells)
            lastSpawnTick = tickCount
            if respawn.lastSpawnShells != nil && respawnLogged != respawn.deathRefuels {
                respawnLogged = respawn.deathRefuels
                NSLog("[Brain] A new tank has %d shells, so a death %@ the tank", gameState.tankshells,
                      respawn.deathRefuels ? "refuels" : "does not refuel")
            }
        }
        if lastBuilderState != 0 && gameState.builderstate == 0 && wasAlive {
            NSLog("[Brain] Builder lost")
            noteOwnBuilderDeath(gameState: gameState)
        }
        lastBuilderState = gameState.builderstate
        wasAlive = true
        let stateBefore = state

        replanCounter += 1
        let armourBefore = lastArmour
        if gameState.tankarmor < lastArmour {
            lastHitTick = gameState.tick
        }
        lastArmour = gameState.tankarmor
        stocks = TankStocks(shells: gameState.tankshells, trees: gameState.tanktrees, pills: gameState.tankpillcount,
                            armour: gameState.tankarmor, mines: gameState.tankmines)
        lastBuilderPosition = gameState.builderposition
        lastTankPosition = gameState.tankposition
        world.openBlockedTiles(at: tickCount)

        // Update world model
        world.urgentCrossing = isUrgentCrossing(gameState: gameState)
        world.update(from: gameState)
        gameTick = gameState.tick
        explorationMemory.noteView(from: tilePosFromVec2f(gameState.tankposition), at: tickCount)
        friendlyStocks.update(from: gameState)
        let passedBefore = hostileArmour.passedShells
        hostileArmour.update(from: gameState, firedAt: firedAtBase)
        if hostileArmour.passedShells != passedBefore {
            NSLog("[Brain] A shell flew on past a hostile base at tick %d — it has less than 5 armour", gameState.tick)
        }
        firedAtBase = nil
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
        MotionLog.shared?.record(tick: gameState.tick, gameState: gameState, world: world, fighting: fightPlayer)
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
                explorationMemory.forgetFailures()
                reachableMapSeen = false
            }
            currentPath = nil
            replanCounter = replanInterval  // Force immediate replan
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
        if let shots = wallShots, world.tile(at: shots.wall) == .rubbleTile {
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
                                    tryingToMove: isMovingState && tickCount - wallPressTick > 1,
                                    obstructed: gameState.tankobstructed)
        if stuck && state != .scanning {
            NSLog("[Brain] Stuck at (%d, %d)%@ — abandoning current goal",
                  tankTile.x, tankTile.y, gameState.tankobstructed ? " against terrain" : "")
            // A hostile base with 10 armour or more stops the tank. Paths go
            // through hostile bases, because a tank captures one with 9 armour
            // or less on its way, so close this one to paths for a while.
            if let next = currentPath?.nextWaypoint(from: tankTile), world.tile(at: next) == .hostileBaseTile {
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
            if state == .spiking, let plan = spike {
                failedSpikes[plan.spot] = tickCount + spikeRetrySteps
                spike = nil
            }
            if state == .attackingPill {
                if let attack = pillAttack, let pill = world.pill(number: attack.pill) {
                    unreachableTargets[pill.pos] = tickCount
                }
                pillAttack = nil
            } else if let target = targetBase {
                unreachableTargets[target.pos] = tickCount
            }
            if let target = exploreTarget {
                explorationMemory.noteFailure(of: chunkFor(target), at: tickCount)
                exploreTarget = nil
            }
            progress.reset()
            currentPath = nil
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

    // MARK: - State of attacks, fights and the builder

    /// True when exploration may take a boat: after a round of exploration
    /// on foot found nothing more to explore, for other islands. Without
    /// this, a tank that boards a boat explores the open sea along the coast.
    var exploreByBoat = false
    /// The number of the player whose tank the brain fights.
    var fightPlayer: Int?
    /// The last tick at which the brain had a clear shot at its fight
    /// target.
    var fightClearTick: Int32 = 0
    /// The tick before which the brain does not start a new fight.
    var fightCooldownUntil: Int32 = 0
    /// The last sighting of the fight target, for the shots into forest
    /// after the target goes out of sight.
    var fightSighting: FightSighting?
    /// The work that the builder went out for last, or nil when the builder
    /// went out for nothing that the brain checks.
    var builderJob: BuilderJob? {
        didSet { builderJobProgress = builderJob.map { _ in BuilderJobProgress(sentTick: tickCount) } }
    }
    /// When the brain sent the builder out for `builderJob`, and whether the
    /// builder has left the tank since.
    var builderJobProgress: BuilderJobProgress?
    /// The step at which the tank began to wait at the edge of a pillbox
    /// range for its builder, or nil.
    var builderHoldSince: Int?
    /// The step at which the tank left the base where it refuels, or nil.
    var offBaseSince: Int?
    /// The last slow tile off the path that the brain logged.
    var lastSlowTile: TilePos?
    /// The orders that the builder had for each lane road of a pillbox
    /// attack.
    var laneRoadTries: [TilePos: Int] = [:]
    /// The live pillbox that the tank attacked last, or nil.
    var lastAttackedPill: Int?
    /// The neutral base that the tank passed last, for the log.
    var lastPassedBase: TilePos?
    /// The river tile on which the brain last did not lay a road, for the
    /// log.
    var lastSkippedRoad: TilePos?
    /// The shells that the tank sent at the wall that it shoots now.
    var wallShots: WallShots?
    /// The step at which the tank last pressed against a wall on its path
    /// that it shoots.
    var wallPressTick = Int.min / 2
    /// The tiles where the builder could not put a pillbox down.
    var failedPlacements: Set<TilePos> = []
    /// The wall that the tank shoots to rubble so that the builder can put a
    /// pillbox there, or nil.
    var pillWallWork: PillWallWork?
    /// The moat work round fort bases: the mined tiles that the tank shoots
    /// to craters, and the number of tiles dug.
    var moat = MoatWork()
    /// The last firing spot of an attack on each pillbox, by number.
    var lastFiringSpots: [Int: TilePos] = [:]
    /// The last mine on a path that the tank shot at, for the log.
    var lastShotMine: TilePos?
    /// The tile where the own builder lands after its death, while it is in
    /// the air.
    var ownLanding: TilePos?
    /// The tiles where the builders that the tank shot land, by player.
    var enemyLandings: [Int: EnemyLanding] = [:]
    /// The step at which the tank began to wait for a hot pillbox on its way
    /// to calm down, or nil while it does not wait.
    var calmCrossingTick: Int?
    /// The most steps that a tank waits for a pillbox to calm down: 40
    /// seconds.
    var calmCrossingSteps: Int { 2000 }

    /// Returns true when the tank waits before it drives on to its base: one
    /// more hit kills it, it is out of the range of every pillbox, and the
    /// next tiles of its path lie in the range of a hot pillbox. Walls do not
    /// count as cover: shells break them. The tank waits at
    /// most `calmCrossingSteps`.
    func waitsForCalmCrossing(gameState: GSRobotGameState, tankTile: TilePos) -> Bool {
        guard TakeParameters.active.calmCrossing > 0, gameState.tankarmor < 5,
              world.pillsInRange(tankTile).isEmpty, let path = currentPath else { return false }
        if let start = calmCrossingTick, tickCount - start > calmCrossingSteps { return false }
        let ahead = path.waypoints.prefix(10)
        guard let hot = ahead.lazy.flatMap({ self.world.pillsInRange($0) })
            .first(where: { self.pillHeat.fireInterval(of: $0.number) < PillHeatTracker.calmInterval }) else { return false }
        if calmCrossingTick == nil {
            NSLog("[Brain] Waiting for pillbox %d to calm down before the way to the base", hot.number)
            calmCrossingTick = tickCount
        }
        return true
    }

    /// The rubble of walls that were cover against friendly pillboxes, for the
    /// builder to mine.
    var coverMines: Set<TilePos> = []
    /// The players whose alliance requests the brain accepted, so that it
    /// asks the game once for each request.
    var acceptedAllianceRequests: Set<Int> = []

    /// Accepts every alliance request: asks to ally with each player who has
    /// asked to ally with this player. Call this on every step, also while
    /// the tank is dead.
    func acceptAllianceRequests(gameState: GSRobotGameState, cmd: GSRobotCommandState) {
        let requests = Int(gameState.alliancerequests)
        // A player whose request is gone (an ally now, or one who took it
        // back) may ask again later.
        acceptedAllianceRequests = acceptedAllianceRequests.filter { requests & (1 << $0) != 0 }
        let names = gameState.playernames
        var accept: [String] = []
        for player in 0..<min(16, names.count) where requests & (1 << player) != 0 && !acceptedAllianceRequests.contains(player) {
            guard !names[player].isEmpty else { continue }
            NSLog("[Brain] Accepting the alliance request of player %d (%@)", player, names[player])
            acceptedAllianceRequests.insert(player)
            accept.append(names[player])
        }
        // With `TakeParameters.askAlliances`, a test robot asks every other
        // player once, at the start.
        if TakeParameters.active.askAlliances > 0, tickCount == 100 {
            accept += names.enumerated().filter { $0.offset != Int(gameState.playernumber) && !$0.element.isEmpty }.map { $0.element }
        }
        if !accept.isEmpty { cmd.playersToAllyWith = accept }
    }

    /// The most friendly bases at one time in this game.
    var peakBases = 0
    /// The step of the last refuel for a pillbox before another base.
    var lastRatioRefuel = -Int.max / 2
    /// The steps after a refuel for a pillbox before another base during
    /// which the tank does not start another: 60 seconds. A drained base
    /// sends the tank on at once, and the tank would come back.
    var ratioRefuelPause: Int { 3000 }
    /// The carried pillboxes that the builder put down as blockers in an
    /// attack, by tile, with the number of the pillbox under attack.
    var blockers: [TilePos: Int] = [:]
    /// The blockers that the tank shot down to pick up, with the step of
    /// the last shot.
    var retrievedBlockers: [Int: Int] = [:]
    /// The work at a landing tile in the state `landingWork`.
    var landingWork: LandingWork?
    /// The trip for trees in progress, if any.
    var treeTrip: TreeTrip?
    /// The step count before which the brain does not start a trip for trees.
    var treeTripBlockedUntil = 0
    /// The step before which no stock trip for trees starts (see `startTreeStockTrip`).
    var treeStockBlockedUntil = 0
    /// The tiles within `treeDetourRadius` of forest, and the step count at
    /// which the brain made the map. Nil before the first map.
    var nearForest: [Bool]?
    var nearForestTick = 0
    /// The tiles where the builder could not build a road or get trees.
    var failedRoads: Set<TilePos> = []
    /// The step of the last tree shortage of each job (see `hasTrees`).
    var treeShortageTicks: [TreeJob: Int] = [:]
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
    /// The tiles that the builder mined on the routes of enemy tanks.
    var routeMinesLaid: Set<TilePos> = []
    /// The tiles next to each enemy base, by its number, where the builder
    /// laid a mine (`TakeParameters.mineEnemyBases`).
    var enemyBaseMines: [Int: Set<TilePos>] = [:]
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
    /// The forest tile where the tank hides during a retreat, or nil.
    var hidingSpot: HidingSpot?
    /// The step count before which the tank does not hide.
    var hidingBlockedUntil = 0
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
    /// The tiles of pillboxes that the brain could not attack, and the step
    /// count before which it does not try again.
    var pillRetryAfter: [TilePos: Int] = [:]
    /// The recent starts of agenda entries, by pillbox number.
    var agendaStarts: [Int: AgendaStarts] = [:]
    /// The home bases and the phase of the game.
    var phasePlan = PhasePlan()
    /// The enemy base that a forward pillbox covers, with the step at which
    /// the pillbox stood. The tank takes this base next.
    var forwardBase: (pos: TilePos, step: Int)?
    /// The covered bases near which the tank died, by number, with the step
    /// until which it does not refuel there.
    var deadlyBases: [Int: Int] = [:]
    /// The refuel behind walls that the tank prepares now, or nil.
    var shelter: ShelterPlan?
    /// True while the tank gets the trees for a shelter.
    var shelterTrip = false
    /// The step of the last order for a wall of `shelter`.
    var lastShelterOrder: Int?
    /// The place of the last revisit that the brain logged.
    var lastRevisitTarget: TilePos?
    /// The tick before which the agenda skips a pillbox, by number.
    var agendaPausedUntil: [Int: Int] = [:]
    /// The way to get a firing spot for each pillbox, and the step count at
    /// which the brain found it. Nil means that the brain found no way.
    var attackWays: [Int: (tick: Int, way: PillAttackWay?)] = [:]
    /// For each dead pillbox, whether the tank could go for it at the step
    /// count `tick` with `armour` armour (`canPickUp`).
    var pickupChecks: [Int: (tick: Int, armour: Int32, canPickUp: Bool)] = [:]
    /// The numbers of the pillboxes that the tank may shoot through heavy
    /// cover (`pillHeavyCoverShellsLimit`), because it had nothing else to do.
    var heavyCoverPills: Set<Int> = []

    /// What the tank learned about its respawns: where it spawned, and
    /// whether a new tank has the stocks to attack.
    var respawn = RespawnModel()
    /// The last value of `respawn.deathRefuels` that the brain wrote to the
    /// log.
    var respawnLogged = false
    /// True when a death refuels the tank for less than a trip to a base, and
    /// the tank carries no pillbox. Then the tank acts at low stocks
    /// instead of a long drive to a base. The brain updates it on each step.
    var refuelsByDeath = false
    /// True when the last check found a death cheaper than a trip to a base,
    /// without the rule for carried pillboxes.
    var deathIsCheaper = false
    /// The tiles where the tank spawned. The game spawns the tank at the
    /// starts of the map, in a boat.
    var spawnPoints: Set<TilePos> { respawn.points }

    // MARK: - Debug Info

    /// Returns the state, the goal tile and the planned path of the brain,
    /// and with `XBDECISIONS` the decision records since the last call
    /// under "decisions".
    public func debugInfo() -> [String: Any]? {
        var info: [String: Any] = ["state": "\(state)", "pathVersion": pathVersion]
        if state == .attackingPill, let attack = pillAttack {
            // The phase name without its values, such as "cooling".
            info["phase"] = String("\(attack.phase)".prefix { $0 != "(" })
        }
        if let goal = goalTile {
            info["target"] = [goal.x, goal.y]
        }
        if let path = currentPath {
            if debugPath?.version != pathVersion {
                debugPath = (pathVersion, path.waypoints.map { [$0.x, $0.y] })
            }
            info["path"] = debugPath?.waypoints
        }
        // The decision records go out once each.
        if DecisionRecorder.isEnabled {
            let records = decisions.take()
            if !records.isEmpty { info["decisions"] = records }
        }
        return info
    }

    /// True when the brain tries to drive somewhere in its current state. It
    /// is false while the tank waits on purpose, for example on a base to
    /// refuel or in range of a base that it attacks.
    var isMovingState: Bool {
        switch state {
        case .retreatingToRefuel:
            // A tank that hides in forest, or that waits for a pillbox to
            // calm down, waits on purpose.
            return hidingSpot?.arrivedTick == nil && calmCrossingTick == nil && (shelter?.orders ?? 0) == 0
        case .navigatingToBase, .exploring, .escaping, .fetchingBuilder, .repairingPill:
            return true
        case .spiking:
            // The tank waits on purpose on the stand tile of a spike.
            return spike.map { tilePosFromVec2f(lastTankPosition).floatDistance(to: $0.stand) > 1 } ?? true
        case .landingWork:
            // The tank waits on purpose while the builder walls in a
            // landing tile.
            return !(landingWork?.waiting ?? false)
        case .gettingTrees:
            // The tank waits next to the forest while the builder works.
            return treeTrip.map { distance($0.forest.vec2f, lastTankPosition) > treeTripStopDistance } ?? false
        case .buildingBoat:
            return boatSite.map { tilePosFromVec2f(lastTankPosition) != $0.stand } ?? false
        case .attackingPill:
            // While the builder builds the walls, the tank waits on purpose
            // at the staging tile.
            if let attack = pillAttack, case .buildingWalls = attack.phase, let take = attack.take,
               tilePosFromVec2f(lastTankPosition).distance(to: take.staging) <= 1 {
                return false
            }
            // Out of range, it waits on purpose for a pillbox to cool.
            if let attack = pillAttack, case .cooling = attack.phase { return false }
            return !(pillAttack?.underFire ?? false)
        case .defending:
            // On its stand tile, the tank waits on purpose.
            return defence.map { tilePosFromVec2f(lastTankPosition) != $0.stand } ?? false
        case .scanning, .attackingBase, .refueling, .fightingTank, .angeringPill, .shootingBuilder:
            return false
        }
    }

    /// The tile that the brain drives to in its current state, if any.
    var goalTile: TilePos? {
        switch state {
        case .navigatingToBase, .attackingBase:
            return targetBase?.pos
        case .retreatingToRefuel, .refueling:
            return refuelBase?.pos
        case .exploring:
            return exploreTarget
        case .escaping:
            return escapeTarget
        case .attackingPill:
            guard let attack = pillAttack, let pill = world.pill(number: attack.pill) else { return nil }
            return pill.armorLevel == 0 || attack.underFire ? pill.pos : attack.spot
        case .fightingTank:
            return fightTarget.map { tilePosFromVec2f($0.position) }
        case .buildingBoat:
            return boatSite?.stand
        case .angeringPill:
            return angryPill.flatMap { world.pill(number: $0.pill)?.pos }
        case .fetchingBuilder:
            return tilePosFromVec2f(lastBuilderPosition)
        case .repairingPill:
            return repairTrip.flatMap { world.pill(number: $0.pill)?.pos }
        case .spiking:
            return spike?.spot
        case .landingWork:
            return landingWork?.tile
        case .gettingTrees:
            return treeTrip?.forest
        case .defending:
            return defence?.stand
        case .scanning, .shootingBuilder:
            return nil
        }
    }

    // MARK: - State Handlers

    func handleScanning(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        // Don't stand still while deciding — if we're in danger, keep moving.
        // If we're on a friendly base, decelerate (refuel while thinking).
        let onFriendlyBase = world.base(at: tankTile)?.ownership == .friendly
        let inDanger = !world.pillsThreatening(tankTile).isEmpty

        if onFriendlyBase {
            cmd.decelerate = true  // Park on base to refuel
            // A tank that waits on its base sets off the moat mines there.
            if let base = world.base(at: tankTile), !inDanger {
                shootMoatMine(near: base, cmd: cmd, gameState: gameState, tankTile: tankTile)
                if moat.shot != nil { return }
            }
        } else if inDanger {
            cmd.accelerate = true  // Keep moving — don't be a sitting duck
        }

        if let weak = PlayStyle.current.stolenPillArmour {
            handleThiefScanning(weak: weak, cmd: cmd, gameState: gameState, tankTile: tankTile)
            return
        }

        // A tank on a friendly base with stocks, such as a base that it just
        // took, fills up before it drives on: the base is under the tank. A
        // tank that stops in the range of a pillbox takes its fire.
        if TakeParameters.active.topUpOnBase > 0, let base = world.base(at: tankTile), base.ownership == .friendly,
           world.pillsInRange(base.pos).isEmpty,
           lastTopUp.map({ $0.base != base.number || tickCount - $0.tick > topUpRepeatSteps }) ?? true {
            let baseStocks = stocksOf(base, at: gameTick)
            let lacksShells = Float(stocks.shells) < topUpBelow && baseStocks.shells >= topUpBaseMinimum
            let lacksArmour = Float(stocks.armour) < topUpBelow && baseStocks.armour >= topUpBaseMinimum
            if lacksShells || lacksArmour {
                NSLog("[Brain] Filling up on the base at (%d, %d): %d armour and %d shells", base.pos.x, base.pos.y,
                      stocks.armour, stocks.shells)
                lastTopUp = (base.number, tickCount)
                noteRule("topUp")
                refuelBase = base
                state = .refueling
                return
            }
        }

        updatePhase(tankTile: tankTile)
        // Dead, weak and damaged pillboxes come before the other goals.
        if startAgendaGoal(tankTile: tankTile, gameState: gameState) { return }

        // Look for the best target base. Neutral bases come first; before a
        // hostile base, the tank takes its carried pillboxes to the fort.
        let target = pickTargetBase(tankTile: tankTile)
        if startEmptyRefuel(before: target, tankTile: tankTile) { return }
        if needsShelter(tankTile: tankTile), startShelterRefuel(gameState: gameState, tankTile: tankTile) { return }
        if startTreeTripForPills(gameState: gameState, tankTile: tankTile)
            || startTreeRefill(gameState: gameState, tankTile: tankTile) {
            noteRule("treesForGoal")
            // The builder needs trees to put the carried pillboxes down.
        } else if startTreeStockTrip(gameState: gameState, tankTile: tankTile) {
            noteRule("treeStock")
        } else if let pill = nearDeadPill(tankTile: tankTile) {
            NSLog("[Brain] Dead pillbox %d near — picking it up", pill.number)
            noteRule("nearDeadPill")
            startPillAttack(pill)
        } else if let pill = wallReturnTarget(tankTile: tankTile, gameState: gameState) {
            // Behind walls the tank takes few hits, so it goes back in with
            // the armour it has, and does not drive far to refuel first.
            NSLog("[Brain] Back to pillbox %d behind walls instead of refuelling: the tank has %d armour and %d shells, the pillbox %d armour",
                  pill.number, gameState.tankarmor, gameState.tankshells, pill.armorLevel)
            wallReturns[pill.number, default: 0] += 1
            noteRule("wallReturn")
            startPillAttack(pill)
            pillAttack?.wantsWalls = true
        } else if let pill = damagedPillTarget(tankTile: tankTile, gameState: gameState) {
            // Another tank can take a damaged pillbox with a few shells once
            // it is cool, so the tank finishes it before anything else.
            NSLog("[Brain] Damaged pillbox %d (armour %d) first", pill.number, pill.armorLevel)
            noteRule("damagedPill")
            startPillAttack(pill)
        } else if let pill = repairTripTarget(tankTile: tankTile, gameState: gameState) {
            // A badly damaged friendly pillbox falls to an enemy tank with a
            // few shells: the tank drives near it, and the builder repairs it.
            NSLog("[Brain] Driving to repair pillbox %d (armour %d)", pill.number, pill.armorLevel)
            lastRepairTrip[pill.number] = tickCount
            noteRule("repairTrip")
            repairTrip = (pill.number, tickCount)
            currentPath = nil
            replanCounter = replanInterval
            state = .repairingPill
        } else if startSecureGoal(before: target, gameState: gameState, tankTile: tankTile) {
            // The home bases get their pillboxes before the player expands.
        } else if let plan = spikePlan(tankTile: tankTile, gameState: gameState) {
            NSLog("[Brain] Spike for pillbox %d of player %d: a pillbox at (%d, %d) shoots through it at the base at (%d, %d)",
                  plan.target ?? -1, plan.target.flatMap { world.pill(number: $0)?.owner } ?? -1, plan.spot.x, plan.spot.y, plan.base.x, plan.base.y)
            noteRule("spike")
            spike = plan
            currentPath = nil
            replanCounter = replanInterval
            state = .spiking
        } else if let pill = besiegedPill(tankTile: tankTile), readyToAttackPills {
            NSLog("[Brain] Back to the siege of pillbox %d of player %d (armour %d)", pill.number, pill.owner, pill.armorLevel)
            noteRule("siege")
            startPillAttack(pill)
        } else if let pill = besiegedPill(tankTile: tankTile), tickCount - lastRatioRefuel > ratioRefuelPause,
                  let base = usefulRefuelBase(near: tankTile) {
            NSLog("[Brain] Refuelling for the siege of pillbox %d: %d armour and %d shells", pill.number,
                  stocks.armour, stocks.shells)
            lastRatioRefuel = tickCount
            noteRule("siegeRefuel")
            refuelBase = base
            replanCounter = replanInterval
            state = tankTile == base.pos ? .refueling : .retreatingToRefuel
        } else if target?.ownership != .neutral || carriesPillsToPlace, let delivery = pillDeliveryBase(tankTile: tankTile) {
            NSLog("[Brain] Taking %d pillboxes to the fort base at (%d, %d)", stocks.pills, delivery.pos.x, delivery.pos.y)
            noteRule("pillDelivery")
            if let fort = fortBase(near: tankTile), !baseGroup(of: fort).contains(where: { $0.number == delivery.number }) {
                NSLog("[Brain] The fort base at (%d, %d) has no free tile — pillboxes go to another base", fort.pos.x, fort.pos.y)
            }
            refuelBase = delivery
            replanCounter = replanInterval
            state = tankTile == delivery.pos ? .refueling : .retreatingToRefuel
        } else if target?.ownership != .neutral, let pill = fortPillTarget(tankTile: tankTile, gameState: gameState) {
            // A pillbox near the fort, for the fort.
            NSLog("[Brain] Pillbox %d for the fort", pill.number)
            noteRule("fortPill")
            startPillAttack(pill)
        } else if let next = target, ratioCovers(next), hasBasesAhead(), next.pos.floatDistance(to: tankTile) > nearBaseTiles,
                  let pill = pickTargetPill(tankTile: tankTile, gameState: gameState, includeLive: true) {
            NSLog("[Brain] Pillbox %d before another base: the player holds %d bases and %d pillboxes", pill.number,
                  world.bases.filter { $0.ownership == .friendly }.count, ownPillCount)
            noteRule("ratioPill")
            startPillAttack(pill)
        } else if let next = target, ratioCovers(next), hasBasesAhead(), next.pos.floatDistance(to: tankTile) > nearBaseTiles, !readyToAttackPills,
                  TakeParameters.active.ratioRefuel > 0, tickCount - lastRatioRefuel > ratioRefuelPause,
                  let base = usefulRefuelBase(near: tankTile) {
            NSLog("[Brain] Refuelling for a pillbox before another base: %d armour and %d shells", stocks.armour, stocks.shells)
            lastRatioRefuel = tickCount
            noteRule("ratioRefuel")
            refuelBase = base
            replanCounter = replanInterval
            state = tankTile == base.pos ? .refueling : .retreatingToRefuel
        } else if let next = target, let pill = focusPill(before: next, tankTile: tankTile, gameState: gameState) {
            NSLog("[Brain] Focus on pillboxes: pillbox %d before the enemy base at (%d, %d)", pill.number,
                  next.pos.x, next.pos.y)
            noteRule("focusPill")
            startPillAttack(pill)
        } else if let next = target, next.ownership == .hostile, let pill = homePill(tankTile: tankTile, gameState: gameState) {
            // A pillbox near a held base protects the base, so it comes
            // before a raid.
            NSLog("[Brain] Pillbox %d near a held base before the enemy base at (%d, %d)", pill.number,
                  next.pos.x, next.pos.y)
            noteRule("homePill")
            startLivePillAttack(pill, gameState: gameState, tankTile: tankTile)
        } else if let next = target, next.ownership == .hostile, pillsFirst,
                  let pill = pickTargetPill(tankTile: tankTile, gameState: gameState, includeLive: true) {
            // With `pillsFirst`, a live pillbox comes before a raid.
            NSLog("[Brain] Pillboxes first: pillbox %d before the enemy base at (%d, %d)", pill.number,
                  next.pos.x, next.pos.y)
            noteRule("pillsFirst")
            startLivePillAttack(pill, gameState: gameState, tankTile: tankTile)
        } else if let next = target, next.ownership == .hostile, pillsFirst, !readyToAttackPills,
                  world.pills.contains(where: { $0.ownership == .hostile && $0.armorLevel > 0 }),
                  let base = givingRefuelBase(near: tankTile) {
            // The shells go to the next pillbox, not to the enemy base.
            NSLog("[Brain] Pillboxes first: refuelling for a pillbox with %d armour and %d shells, not raiding",
                  stocks.armour, stocks.shells)
            noteRule("pillsFirstRefuel")
            refuelBase = base
            replanCounter = replanInterval
            state = tankTile == base.pos ? .refueling : .retreatingToRefuel
        } else if let target = target {
            targetBase = target
            NSLog("[Brain] Target: %@ base at (%d, %d)", "\(target.ownership)", target.pos.x, target.pos.y)
            noteRule("targetBase")
            planPathToTarget(from: tankTile, to: target.pos, breakWalls: true)
            state = .navigatingToBase
        } else if let pill = pickTargetPill(tankTile: tankTile, gameState: gameState, includeLive: false) {
            // A dead pillbox only needs the tank to drive over it.
            noteRule("deadPill")
            startPillAttack(pill)
        } else if world.neutralBases.contains(where: { unreachableTargets[$0.pos] != nil }),
                  needsBoat(gameState: gameState, tankTile: tankTile, ignoringTrees: true),
                  let site = world.boatBuildSite(near: tankTile, excluding: failedBoatSites),
                  startBuildingBoatOrGetTrees(at: site, gameState: gameState, tankTile: tankTile) {
            // A neutral base that the tank cannot reach on foot may be on
            // another island.
            noteRule("boatForBase")
        } else if let pill = siegePillTarget(tankTile: tankTile, gameState: gameState) {
            // Every hostile base has a pillbox in range: take one of those
            // pillboxes, so that a base opens.
            NSLog("[Brain] Pillbox %d guards a hostile base", pill.number)
            noteRule("siegePill")
            startPillAttack(pill)
        } else if needsShellsFirst(tankTile: tankTile) {
            // Without shells, exploration finds targets that the tank cannot
            // attack, so it refuels first.
            noteRule("parkForShells")
            park(cmd: cmd, gameState: gameState, tankTile: tankTile)
        } else if hasUnseenTargetsToFind {
            // Explore the map to find the bases and pillboxes that the player
            // has not seen, before the long fights with live pillboxes. After
            // a round on foot, other islands need a boat.
            noteRule("exploreUnseen")
            if exploreByBoat, needsBoat(gameState: gameState, tankTile: tankTile, ignoringTrees: true),
               let site = world.boatBuildSite(near: tankTile, excluding: failedBoatSites),
               startBuildingBoatOrGetTrees(at: site, gameState: gameState, tankTile: tankTile) {
                // The boat or the trees for it come first.
            } else {
                transitionToExploring(tankTile: tankTile)
            }
        } else if let pill = guardPillTarget(tankTile: tankTile, gameState: gameState),
                  !hasMuchNearerPill(than: pill, tankTile: tankTile, gameState: gameState) {
            // A pillbox that covers a friendly base comes before any other
            // live pillbox that is not much nearer.
            NSLog("[Brain] Pillbox %d covers a friendly base — taking it first", pill.number)
            noteRule("guardPill")
            startPillAttack(pill)
        } else if let pill = pickTargetPill(tankTile: tankTile, gameState: gameState, includeLive: true) {
            noteRule("livePill")
            startLivePillAttack(pill, gameState: gameState, tankTile: tankTile)
        } else if let pill = heavyCoverPillTarget(tankTile: tankTile, gameState: gameState) {
            NSLog("[Brain] Nothing else to do — shooting through the walls at pillbox %d", pill.number)
            noteRule("heavyCoverPill")
            startPillAttack(pill)
        } else if TakeParameters.active.refuelForPills > 0, !readyToAttackPills,
                  world.pills.contains(where: { $0.ownership == .hostile && $0.armorLevel > 0 }),
                  refuelBaseCandidate(near: tankTile) != nil {
            // A live pillbox is left to take, but the tank lacks the armour
            // or the shells for it: it refuels instead of driving around.
            noteRule("refuelForPill")
            park(cmd: cmd, gameState: gameState, tankTile: tankTile)
        } else if mayRevisit(tankTile: tankTile) {
            // Nothing else is useful. Look at a part of the map that the tank
            // has not seen for a long time.
            noteRule("revisit")
            transitionToExploring(tankTile: tankTile)
        } else {
            // Nothing to capture and nothing left to explore: park safely.
            noteRule("park")
            park(cmd: cmd, gameState: gameState, tankTile: tankTile)
        }
    }

    /// True when the tank carries `placeCarriedPills` pillboxes or more:
    /// a death would drop them all, so they go down before the next attack.
    var carriesPillsToPlace: Bool {
        let limit = TakeParameters.active.placeCarriedPills
        return limit > 0 && Float(stocks.pills) >= limit
    }

    /// The friendly pillbox that the tank drives to repair, and the step of
    /// the start of the drive.
    var repairTrip: (pill: Int, tick: Int)?
    /// The step of the last drive to repair each friendly pillbox.
    var lastRepairTrip: [Int: Int] = [:]

    /// Returns the nearest friendly pillbox with `repairTripArmour` armour or
    /// less within `repairTripDistance` tiles and out of the builder's
    /// reach, when the tank has trees and its builder, or nil. Each pillbox
    /// gets one drive a minute at most.
    /// Returns true when the base-to-pillbox ratio (`hasBasesAhead`) puts a
    /// pillbox before `base`: a neutral base, or with `ratioHostile` a
    /// hostile one too. A hostile base costs shells to take, and an enemy
    /// takes it back.
    func ratioCovers(_ base: BaseInfo) -> Bool {
        base.ownership == .neutral || (base.ownership == .hostile && TakeParameters.active.ratioHostile > 0)
    }

    func repairTripTarget(tankTile: TilePos, gameState: GSRobotGameState) -> PillInfo? {
        guard repairTripDistance > 0, gameState.builderstate == 1
        else { return nil }
        let target = world.pills
            .filter { $0.ownership == .friendly && $0.armorLevel <= repairTripArmour && !isRetrieving($0.number)
                && $0.pos.floatDistance(to: tankTile) <= repairTripDistance
                && distance($0.pos.vec2f, gameState.tankposition) > builderReach
                && tickCount - (lastRepairTrip[$0.number] ?? -Int.max / 2) > 3000
                && winsRepairRace(for: $0, gameState: gameState) }
            .min { $0.pos.floatDistance(to: tankTile) < $1.pos.floatDistance(to: tankTile) }
        guard let target, hasTrees(1, for: .repairTrip, gameState: gameState) else { return nil }
        return target
    }

    /// Returns true when the tank can reach `pill` before a visible enemy
    /// tank can reach it and shoot it down, with a margin of 5 seconds, or
    /// when the player sees no enemy tank. The tank drives at about 2 tiles
    /// a second, an enemy tank at grass speed, and each shell takes one
    /// armour off the pillbox, about 3 shells a second.
    func winsRepairRace(for pill: PillInfo, gameState: GSRobotGameState) -> Bool {
        let ours = distance(pill.pos.vec2f, gameState.tankposition) / 2.0
        let theirs = world.enemyTanks
            .map { distance($0.position, pill.pos.vec2f) / kGrassMaxSpeed + Float(pill.armorLevel) / 3 }
            .min()
        guard let theirs, ours > theirs + 5 else { return true }
        NSLog("[Brain] No drive to repair pillbox %d: an enemy tank gets there first (%.0f s against %.0f s)",
              pill.number, ours, theirs)
        // Look again in about 10 seconds.
        lastRepairTrip[pill.number] = tickCount - 2500
        return false
    }

    /// Drives toward the pillbox of `repairTrip` until the builder can reach
    /// it, and sends the builder to repair it. The drive ends when the
    /// pillbox is repaired or lost, or after 30 seconds.
    func handleRepairingPill(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        guard let trip = repairTrip, let pill = world.pill(number: trip.pill), pill.ownership == .friendly,
              pill.armorLevel <= repairTripArmour, tickCount - trip.tick <= repairTripSteps,
              hasTrees(1, for: .repairTripEnd, gameState: gameState) else {
            repairTrip = nil
            state = .scanning
            return
        }
        // A way in under the fire of a hostile pillbox costs the tank more
        // than the repair is worth: the tank tries again later.
        if let threat = world.pillsThreatening(tankTile).first {
            NSLog("[Brain] Pillbox %d fires on the way to repair pillbox %d — trying again later", threat.number, pill.number)
            lastRepairTrip[pill.number] = tickCount + repairUnderFirePause
            repairTrip = nil
            state = .scanning
            return
        }
        if distance(pill.pos.vec2f, gameState.tankposition) <= builderReach - 1, gameState.builderstate == 1,
           builderIsSafe(at: pill.pos), world.builderCanWalk(from: gameState.tankposition, to: pill.pos) {
            NSLog("[Brain] Builder: repair pillbox %d at (%d, %d)", pill.number, pill.pos.x, pill.pos.y)
            cmd.buildercommand = .BUILDERPILL
            cmd.builderx = Int32(pill.pos.x)
            cmd.buildery = Int32(pill.pos.y)
            cmd.decelerate = true
            repairTrip = nil
            state = .scanning
            return
        }
        if replanCounter >= replanInterval || currentPath == nil {
            guard planPathToTarget(from: tankTile, to: pill.pos, breakWalls: false) else {
                repairTrip = nil
                state = .scanning
                return
            }
        }
        if let path = currentPath, !path.isEmpty {
            applySteeringToCmd(steering.followPath(path, gameState: gameState, tolerance: SteeringController.travelTolerance),
                               cmd: cmd)
        }
    }

    /// The steps that a drive to repair a pillbox may take: about a second
    /// for each tile of `repairTripDistance`, and at least 30 seconds.
    var repairTripSteps: Int { max(1500, Int(repairTripDistance * 60)) }
    /// The extra steps before another drive to repair a pillbox, after a
    /// drive that came under the fire of a hostile pillbox: 2 minutes.
    var repairUnderFirePause: Int { 6000 }
    /// The armour at or below which a friendly pillbox gets a repair drive.
    var repairTripArmour: Int32 { 7 }
    /// The tiles from the tank within which it drives to repair a pillbox.
    var repairTripDistance: Float { TakeParameters.active.repairTrips }

    /// The base and step of the last fill-up on a base under the tank.
    var lastTopUp: (base: Int, tick: Int)?
    /// The armour or shells below which a tank on a friendly base fills up.
    var topUpBelow: Float { 30 }
    /// The least stock of a base for a fill-up on it.
    var topUpBaseMinimum: Float { 10 }
    /// The steps before the tank fills up on the same base again: 20 seconds.
    var topUpRepeatSteps: Int { 1000 }

    /// Returns the nearest hostile pillbox with `damagedPillArmour` armour or
    /// less within `damagedPillDistance` tiles that the tank can finish
    /// with its armour and shells, or nil.
    func damagedPillTarget(tankTile: TilePos, gameState: GSRobotGameState) -> PillInfo? {
        // The attack itself refuses a tank with too little armour. The tank
        // needs the shells to finish the pillbox. A pillbox whose attack the
        // tank abandoned waits as for any target.
        guard TakeParameters.active.damagedPillsFirst > 0,
              gameState.tankarmor > Int32(pillAttackMinArmour) - 10 else { return nil }
        return world.pills
            .filter { $0.ownership == .hostile && $0.armorLevel > 0 && $0.armorLevel <= damagedPillArmour
                && $0.pos.floatDistance(to: tankTile) <= damagedPillDistance
                && gameState.tankshells >= Int32($0.armorLevel) + Int32(kLowShellsThreshold) + 2
                && tickCount >= (pillRetryAfter[$0.pos] ?? 0)
                && canFinish($0, interval: PillHeatTracker.calmInterval, gameState: gameState) }
            .min { $0.pos.floatDistance(to: tankTile) < $1.pos.floatDistance(to: tankTile) }
    }

    /// The attacks on each pillbox, by number, that went back in behind walls
    /// since the tank last filled up.
    var wallReturns: [Int: Int] = [:]

    /// Returns the pillbox that the tank last attacked, when the tank can go
    /// straight back in behind walls: the pillbox is near and alive, the tank
    /// has at least 20 armour, the shells to finish it and the trees for the
    /// walls (or forest round the pillbox), and it went back in fewer than
    /// `TakeParameters.wallReturn` times since it last filled up. Returns nil
    /// otherwise.
    func wallReturnTarget(tankTile: TilePos, gameState: GSRobotGameState) -> PillInfo? {
        let limit = Int(TakeParameters.active.wallReturn)
        if gameState.tankarmor >= Int32(kMaxArmor) - 2 { wallReturns.removeAll() }
        guard limit > 0, let number = lastAttackedPill, gameState.builderstate != 0,
              gameState.tankarmor >= 20, (wallReturns[number] ?? 0) < limit,
              let pill = world.pills.first(where: { $0.number == number }),
              pill.ownership == .hostile, pill.armorLevel > 0,
              pill.pos.floatDistance(to: tankTile) <= 15,
              gameState.tankshells >= Int32(pill.armorLevel) + Int32(kLowShellsThreshold) + 2,
              world.pillsThreatening(tankTile).isEmpty else { return nil }
        let forest = (-2...2).flatMap { dy in (-2...2).map { dx in TilePos(x: pill.pos.x + dx, y: pill.pos.y + dy) } }
            .filter { world.isForestTile(at: $0) }.count
        guard gameState.tanktrees >= Int32(2 * wallTakeWalls) || (TakeParameters.active.forestLanes > 0 && forest >= 6)
        else { return nil }
        return pill
    }

    /// The armour at or below which a hostile pillbox counts as damaged.
    var damagedPillArmour: Int32 { 8 }
    /// The tiles from the tank within which it goes back to a damaged
    /// pillbox before other goals.
    var damagedPillDistance: Float { 30 }

    func startPillAttack(_ pill: PillInfo) {
        NSLog("[Brain] Target: pillbox %d at (%d, %d), armour %d, owner %d", pill.number, pill.pos.x, pill.pos.y, pill.armorLevel, pill.owner)
        pillAttack = PillAttack(pill: pill.number)
        if pill.armorLevel > 0 { lastAttackedPill = pill.number }
        currentPath = nil
        replanCounter = replanInterval
        state = .attackingPill
    }

    /// Looks for the next goal of a brain that steals pillboxes: a pillbox with
    /// `weak` armour or less, then a few neutral bases to refuel on. Without
    /// a goal, the tank waits on a base.
    func handleThiefScanning(weak: Int, cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        if let pill = nearDeadPill(tankTile: tankTile)
            ?? pickTargetPill(tankTile: tankTile, gameState: gameState, includeLive: true, relaxed: true,
                              where: { Int($0.armorLevel) <= weak }) {
            NSLog("[Brain] Stealing pillbox %d with %d armour", pill.number, pill.armorLevel)
            startPillAttack(pill)
        } else if world.friendlyBases.count < PlayStyle.current.thiefBases,
                  let target = pickTargetBase(tankTile: tankTile), target.ownership == .neutral {
            targetBase = target
            planPathToTarget(from: tankTile, to: target.pos, breakWalls: true)
            state = .navigatingToBase
        } else if let lurk = lurkingTile(tankTile: tankTile) {
            if lurk == tankTile {
                cmd.decelerate = true
            } else {
                escapeTarget = lurk
                planPathToTarget(from: tankTile, to: lurk)
                state = .escaping
            }
        } else if world.friendlyBases.isEmpty, hasUnseenTargetsToFind {
            transitionToExploring(tankTile: tankTile)
        } else {
            park(cmd: cmd, gameState: gameState, tankTile: tankTile)
        }
    }

    /// Returns the tile out of range on the way to the nearest pillbox that
    /// another tank damaged, where the tank waits for it to get weak, or nil
    /// when no hostile pillbox is damaged. It is `tankTile` when the tank is
    /// there.
    func lurkingTile(tankTile: TilePos) -> TilePos? {
        /// Out of the range of the pillbox, with room for the tank to stop.
        let lurkDistance: Float = 12
        let fullArmour = 15
        let damaged = world.pills.filter { $0.ownership == .hostile && $0.armorLevel < fullArmour }
        guard let pill = damaged.min(by: { $0.pos.floatDistance(to: tankTile) < $1.pos.floatDistance(to: tankTile) }),
              let path = pathfinder.findPath(from: tankTile, to: pill.pos, breakWalls: true) else { return nil }
        return path.waypoints.first { $0.floatDistance(to: pill.pos) <= lurkDistance } ?? tankTile
    }

    /// Waits safely when the brain has nothing to do: it refuels on a friendly
    /// base that no pillbox covers, or leaves pillbox range, or stops.
    func park(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        // A tank with nothing to do gets the trees that its next goals need.
        if startTreeTripForStock(gameState: gameState, tankTile: tankTile) {
            return
        }
        if let base = refuelBaseCandidate(near: tankTile) {
            if tankTile != base.pos && world.isOnFireLine(base.pos.vec2f) {
                // A friendly pillbox fires along this base. Wait until the
                // enemy tank moves.
                cmd.decelerate = true
                return
            }
            refuelBase = base
            if tankTile == base.pos {
                // Already parked on the base, which refuels the tank. Stay in
                // this state, so that the brain sees a new target at once.
                cmd.decelerate = true
            } else {
                state = .retreatingToRefuel
                replanCounter = replanInterval
            }
        } else if stocks.shells <= Int32(kLowShellsThreshold) || coveredBaseNeedsStock,
                  let base = baseUnderCalmFire(near: tankTile) {
            // Without shells the tank can do little, so it refuels under the
            // fire of one calm pillbox. The same holds when a pillbox covers
            // a friendly base and the tank lacks what it needs to take it: the
            // tank refuels there, and then takes the pillbox.
            refuelBase = base
            if tankTile == base.pos {
                cmd.decelerate = true
            } else {
                NSLog("[Brain] No safe base — refuelling under a calm pillbox at (%d, %d)", base.pos.x, base.pos.y)
                state = .retreatingToRefuel
                replanCounter = replanInterval
            }
        } else if !world.pillsThreatening(tankTile).isEmpty, let safe = world.nearestSafeTile(from: tankTile) {
            escapeTarget = safe
            planPathToTarget(from: tankTile, to: safe)
            state = .escaping
        } else {
            cmd.decelerate = true
        }
    }

    /// Returns a live pillbox of an enemy player in range of a hostile base
    /// to attack, or nil when the tank has no hostile base to take or no such
    /// pillbox is ready to attack. The brain attacks a hostile base only when
    /// no live hostile pillbox covers it, so without this a player whose
    /// pillboxes cover all of their bases keeps them. A neutral pillbox that
    /// is ready to attack comes first, and then this returns nil: it has no
    /// pillbox of its own side next to it and no tank of an owner near, so it
    /// is an easier target. The last goal takes it (`pickTargetPill`).
    func siegePillTarget(tankTile: TilePos, gameState: GSRobotGameState) -> PillInfo? {
        let guarded = world.hostileBases.filter { !world.pillsInRange($0.pos).isEmpty }
        guard !guarded.isEmpty else { return nil }
        if pickTargetPill(tankTile: tankTile, gameState: gameState, includeLive: true,
                          where: { $0.owner < 0 && $0.armorLevel > 0 }) != nil {
            return nil
        }
        return pickTargetPill(tankTile: tankTile, gameState: gameState, includeLive: true) { pill in
            pill.armorLevel > 0 && pill.owner >= 0
                && guarded.contains { $0.pos.floatDistance(to: pill.pos) <= WorldModel.pillRange }
        }
    }

    /// Returns true when the tank has too few shells to attack and can get
    /// shells on a friendly base. Then exploration waits: a neutral base needs
    /// no shells, but every other target does. A tank whose bases have no
    /// shells to give goes on without them.
    func needsShellsFirst(tankTile: TilePos) -> Bool {
        return stocks.shells <= Int32(kLowShellsThreshold) && world.neutralBases.isEmpty
            && (shellsAvailable(near: tankTile) >= RefuelPlanner.goOnShells || baseUnderCalmFire(near: tankTile) != nil)
    }

    /// Returns the nearest friendly base, not empty, that only one calm
    /// hostile pillbox can fire at, or nil when there is none. A calm
    /// pillbox takes 5 armour each 100 ticks, and a base gives 5 armour each
    /// 50 ticks, so the tank can refuel there.
    func baseUnderCalmFire(near tankTile: TilePos) -> BaseInfo? {
        let candidates = world.friendlyBases.filter { base in
            let threats = world.pillsThreatening(base.pos)
            return !emptyBases.contains(base.number) && threats.count == 1 && !isDeadly(base)
                && pillHeat.fireInterval(of: threats[0].number) >= PillHeatTracker.calmInterval
        }
        return candidates.min { $0.pos.floatDistance(to: tankTile) < $1.pos.floatDistance(to: tankTile) }
    }

    func handleEscaping(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        guard let target = escapeTarget,
              !world.pillsThreatening(tankTile).isEmpty || world.isOnFireLine(gameState.tankposition) else {
            escapeTarget = nil
            state = .scanning
            cmd.decelerate = true
            return
        }
        // A fire line moves with the enemy tank, so the tile can lose its
        // clearance.
        if world.isOnFireLine(target.vec2f, margin: WorldModel.fireLineClearance),
           let next = world.nearestSafeTile(from: tankTile), next != target {
            escapeTarget = next
            replanCounter = replanInterval
            return handleEscaping(cmd: cmd, gameState: gameState, tankTile: tankTile)
        }
        if replanCounter >= replanInterval {
            planPathToTarget(from: tankTile, to: target)
        }
        if let path = currentPath, !path.isEmpty {
            applySteeringToCmd(steering.followPath(path, gameState: gameState, tolerance: SteeringController.exactPath), cmd: cmd)
        } else {
            cmd.decelerate = true
        }
    }

    func handleNavigating(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        guard let target = targetBase else {
            state = .scanning
            return
        }

        // Check if target base ownership changed (someone else captured it)
        if world.base(at: target.pos)?.ownership == .friendly {
            // Already ours! Pick a new target.
            state = .scanning
            return
        }
        if handleHiding(cmd: cmd, gameState: gameState, tankTile: tankTile) {
            return
        }

        // A tank that carries pillboxes does not attack a base.
        if target.ownership == .hostile && !posture.attacksBases {
            NSLog("[Brain] Carrying %d pillboxes — not going to the hostile base at (%d, %d)", stocks.pills, target.pos.x, target.pos.y)
            currentPath = nil
            state = .scanning
            return
        }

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
                state = .attackingBase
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
        if replanCounter >= replanInterval {
            // Re-evaluate: `pickTargetBase` goes by the straight distance, so
            // near water or walls its answer can change with each tile. The
            // tank switches only when the drive to the other base is shorter.
            if let better = pickTargetBase(tankTile: tankTile), better.pos != target.pos,
               isBetterDrive(to: better, than: target, from: tankTile) {
                targetBase = better
                planPathToTarget(from: tankTile, to: better.pos, breakWalls: true)
                return
            }

            if !planPathToTarget(from: tankTile, to: target.pos, breakWalls: true) {
                pathFailCount += 1
            }
        }

        // Follow the path
        if let path = currentPath, !path.isEmpty {
            followPathBreakingWalls(path, cmd: cmd, gameState: gameState, tolerance: SteeringController.travelTolerance)
        } else {
            // No path found — stop and wait for the next scheduled replan.
            cmd.decelerate = true
            if pathFailCount >= maxPathFailures {
                // Can't reach this target — blacklist it temporarily and pick a new one
                if let target = targetBase {
                    NSLog("[Brain] Blacklisting unreachable base at (%d, %d)", target.pos.x, target.pos.y)
                    unreachableTargets[target.pos] = tickCount
                }
                pathFailCount = 0
                state = .scanning
            }
        }
    }

    func handleAttacking(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        guard let target = targetBase else {
            state = .scanning
            return
        }

        // A tank that carries pillboxes does not attack a base.
        if !posture.attacksBases && world.base(at: target.pos)?.ownership == .hostile {
            NSLog("[Brain] Carrying %d pillboxes — leaving the hostile base at (%d, %d)", stocks.pills, target.pos.x, target.pos.y)
            currentPath = nil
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

        let distToTarget = distance(gameState.tankposition, target.pos.vec2f)

        // A base with less than 10 armour does not stop the tank: drive onto
        // it to capture it. The estimate can be wrong, so the tank also tries
        // after some hits, and shoots again when the base stops it.
        let estimate = hostileArmour.armour(of: target.number, at: gameState.tick) ?? BaseArmourEstimates.maxArmour
        let weakened = estimate < BaseArmourEstimates.blockingArmour
        let driveOn = weakened || hostileArmour.hitsSinceTry(of: target.number) >= speculativeCaptureHits
            || captureTry?.base == target.number
        if driveOn && driveOntoBase(target, cmd: cmd, gameState: gameState) {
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
            firedAtBase = target.number
        }

        // Retreat for shells, unless the shells that are left can bring the
        // base below 10 armour: a capture needs no shells.
        let shells = gameState.tankshells
        if shells <= Int32(kLowShellsThreshold)
            && estimate - BaseArmourEstimates.hitDamage * Float(shells) >= BaseArmourEstimates.blockingArmour {
            NSLog("[Brain] Out of shells at a base with about %.0f armour — refuelling", estimate)
            transitionToRetreat(tankTile: tankTile)
        }
    }

    /// Steers the tank onto the hostile base `target` and returns true. When
    /// the base stops the tank or the attempt takes too long, it records that
    /// the base has at least 10 armour and returns false.
    func driveOntoBase(_ target: BaseInfo, cmd: GSRobotCommandState, gameState: GSRobotGameState) -> Bool {
        if captureTry?.base != target.number {
            captureTry = nil
        }
        var attempt = captureTry ?? CaptureTry(base: target.number, startTick: gameState.tick)
        if captureTry == nil {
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
            captureTry = nil
            return false
        }
        captureTry = attempt
        let steer = steering.steerToward(target: target.pos.vec2f, gameState: gameState)
        applySteeringToCmd(steer, cmd: cmd)
        return true
    }

    func handleRetreating(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        guard let base = refuelBase else {
            // No friendly base known - scan for one
            if let fb = refuelBaseCandidate(near: tankTile) {
                refuelBase = fb
            } else {
                // No friendly base at all - just keep fighting
                state = .scanning
                return
            }
            return
        }

        let distToBase = distance(gameState.tankposition, base.pos.vec2f)

        if handleShelter(cmd: cmd, gameState: gameState, tankTile: tankTile) {
            return
        }
        if handleHiding(cmd: cmd, gameState: gameState, tankTile: tankTile) {
            return
        }

        // Check if we've arrived
        // A base refuels a tank on its tile.
        if tankTile == base.pos && gameState.tankspeed < 1.0 {
            state = .refueling
            return
        }

        // Near the base, brake in time to stop on it: a tank that slides
        // past a base on the coast drowns.
        if distToBase <= stoppingDistance(speed: gameState.tankspeed) + 2.0
            && world.shellPathIsClear(from: gameState.tankposition, to: base.pos)
            && !world.lineCrossesBlockedTile(from: gameState.tankposition, to: base.pos) {
            let steer = steering.steerToward(target: parkingPoint(on: base), gameState: gameState, stopAtTarget: true)
            applySteeringToCmd(steer, cmd: cmd)
            return
        }

        // The stocks of a base that the tank passes can differ from the
        // estimate. Change to a base that serves the tank better.
        if replanCounter >= replanInterval, distToBase > 3,
           pillDeliveryBase(tankTile: tankTile)?.number != base.number,
           let better = betterBase(than: base, near: tankTile) {
            logRefuelChoice("Changing the refuel base to", base: better)
            refuelBase = better
            currentPath = nil
            replanCounter = replanInterval
            return
        }

        // Replan periodically (not every tick — A* is expensive). When no
        // path leads to this base, for example because an enemy tank blocks
        // it, refuel on another one.
        // A base with shells refills the shells that the walls cost.
        let shootsWalls = fightOrFlight.threat == nil && stocksOf(base, at: gameTick).shells >= retreatWallBaseShells
        // A tank that already shoots its way through a wall keeps going
        // while it has shells: the way round costs more time than the shells.
        let isShootingWall = currentPath.flatMap { nextWall(on: $0, gameState: gameState) } != nil
        if replanCounter >= replanInterval
            && !planPathToTarget(from: tankTile, to: base.pos, breakWalls: shootsWalls, avoidingTanks: true,
                                 wallShells: isShootingWall ? 1 : retreatWallShells),
           let other = rankedRefuelBases(near: tankTile, excluding: [base.number]).first?.base {
            NSLog("[Brain] No path to the base at (%d, %d) — refuelling at (%d, %d)",
                  base.pos.x, base.pos.y, other.pos.x, other.pos.y)
            refuelBase = other
            // Plan to the other base now. When no path leads there either, the
            // next try waits for the replan interval, so that two blocked
            // bases do not cost a full search in each step.
            planPathToTarget(from: tankTile, to: other.pos, avoidingTanks: true)
            return
        }

        // A tank that one more hit kills waits out of range until a hot
        // pillbox on its way is calm.
        if waitsForCalmCrossing(gameState: gameState, tankTile: tankTile) {
            cmd.decelerate = true
            return
        }
        calmCrossingTick = nil

        // Follow path to friendly base
        if let path = currentPath, !path.isEmpty {
            followPathBreakingWalls(path, cmd: cmd, gameState: gameState, tolerance: SteeringController.travelTolerance)
        } else {
            // No path to friendly base — stop and wait for the next scheduled replan
            cmd.decelerate = true
        }
    }

    /// Logs the tile when the tank drives on slow ground that its path does
    /// not cross, once for each tile: the steering left the path there.
    func noteSlowGroundOffPath(gameState: GSRobotGameState, tankTile: TilePos) {
        guard tankTile != lastSlowTile, gameState.tankhasboat == 0, world.tankSpeed(on: tankTile) < kGrassMaxSpeed,
              let path = currentPath, !path.waypoints.contains(tankTile) else { return }
        lastSlowTile = tankTile
        let nearest = path.waypoints.min { $0.distance(to: tankTile) < $1.distance(to: tankTile) }
        NSLog("[Brain] Off the path on slow ground at (%d, %d) in the state %@, the nearest waypoint (%d, %d)",
              tankTile.x, tankTile.y, "\(state)", nearest?.x ?? -1, nearest?.y ?? -1)
    }

    /// The distance in tiles within which the tank takes a neutral base on
    /// its way to another goal.
    var baseOnTheWayTiles: Float { 4 }

    /// Turns the tank to a neutral base within `baseOnTheWayTiles` tiles that
    /// no hostile pillbox covers, while it travels, explores, gets trees or
    /// drives to a pillbox that it attacks without walls yet. A base near the
    /// way costs little, and it refuels the tank.
    func considerBaseOnTheWay(tankTile: TilePos) {
        let near = world.neutralBases.first { $0.pos.floatDistance(to: tankTile) <= baseOnTheWayTiles && $0.pos != targetBase?.pos }
        if let near, near.pos != lastPassedBase {
            // A log line for each neutral base that the tank passes, so that
            // a base left behind can be explained.
            lastPassedBase = near.pos
            NSLog("[Brain] Passing the neutral base at (%d, %d) in the state %@, threatened by %d pillboxes",
                  near.pos.x, near.pos.y, "\(state)", world.pillsThreatening(near.pos).count)
        }
        switch state {
        case .exploring, .gettingTrees, .navigatingToBase:
            break
        case .retreatingToRefuel where fightOrFlight.threat == nil:
            break
        case .attackingPill:
            guard let attack = pillAttack, case .approaching = attack.phase, attack.take == nil,
                  world.pillsThreatening(tankTile).isEmpty else { return }
        default:
            return
        }
        guard let base = world.neutralBases.first(where: {
            $0.pos.floatDistance(to: tankTile) <= baseOnTheWayTiles && $0.pos != targetBase?.pos
                && world.pillsThreatening($0.pos).isEmpty
                && unreachableTargets[$0.pos] == nil
        }) else { return }
        NSLog("[Brain] Neutral base at (%d, %d) on the way", base.pos.x, base.pos.y)
        targetBase = base
        guard planPathToTarget(from: tankTile, to: base.pos) else { return }
        state = .navigatingToBase
    }

    /// The shells with which a tank on its way to a base with shells plans
    /// its path through walls: one wall and a shell to spare.
    var retreatWallShells: Int32 { 6 }
    /// The shells that a tank needs to shoot through walls on its way to a
    /// base that refills its shells.
    var refillWallShells: Int32 { 2 }
    /// The shells that a base needs for a tank on its way there to shoot
    /// walls.
    var retreatWallBaseShells: Float { 20 }

    func handleRefueling(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        // Stay on the base - brake
        cmd.decelerate = true
        defendBase(cmd: cmd, gameState: gameState)

        // Make sure we're on the base tile: a base refuels a tank on its
        // tile only.
        if let base = refuelBase {
            if tankTile == base.pos, standsForRefuel { holdParking(on: base, cmd: cmd, gameState: gameState) }
            if tankTile != base.pos {
                if offBaseSince == nil {
                    NSLog("[Brain] Off the base at (%d, %d) on (%d, %d) at %.2f tiles a second", base.pos.x, base.pos.y,
                          tankTile.x, tankTile.y, gameState.tankspeed)
                }
                offBaseSince = offBaseSince ?? tickCount
                // Drifted off the base, steer back
                cmd.decelerate = false
                let steer = steering.steerToward(target: parkingPoint(on: base), gameState: gameState, stopAtTarget: true)
                applySteeringToCmd(steer, cmd: cmd)
                return
            }
            offBaseSince = nil

            // Check if base is still friendly
            if world.base(at: base.pos)?.ownership != .friendly {
                // Base was captured from us!
                state = .scanning
                return
            }

            if leavesFire(at: base) {
                state = .scanning
                return
            }

            // A live pillbox that covers this base fires at the tank each time
            // that it comes. As soon as the tank can fight, it goes to take
            // that pillbox, and does not wait for a full stock under its fire.
            if !world.pillsInRange(base.pos).isEmpty,
               let pill = guardPillTarget(tankTile: tankTile, gameState: gameState) {
                NSLog("[Brain] The base at (%d, %d) is under the pillbox %d — going to take it", base.pos.x, base.pos.y, pill.number)
                state = .scanning
                return
            }

            // When the base has nothing more to give, do not wait for the
            // slow refill: go on when the tank has enough, else refuel on a
            // base that serves it better. While the builder puts carried
            // pillboxes down here, stay.
            let waitsForPill = waitsForHomePill(on: base, tankTile: tankTile)
            if !waitsForPill, !isPlacingPill(on: base, tankTile: tankTile) {
                switch decision(onBase: base, tankTile: tankTile) {
                case .stay:
                    if needsShelter(tankTile: tankTile), startShelterRefuel(gameState: gameState, tankTile: tankTile) { return }
                case .goOn:
                    NSLog("[Brain] Base at (%d, %d) has nothing more to give and the tank has enough — going on", base.pos.x, base.pos.y)
                    state = .scanning
                    return
                case .moveTo(let other):
                    logRefuelChoice("The base at (\(base.pos.x), \(base.pos.y)) has nothing more to give — refuelling at", base: other)
                    refuelBase = other
                    currentPath = nil
                    replanCounter = replanInterval
                    state = .retreatingToRefuel
                    return
                }
            }
        }

        // Shoot the wall that the builder needs for the next pillbox.
        if let base = refuelBase {
            shootPillWall(on: base, cmd: cmd, gameState: gameState, tankTile: tankTile)
            shootMoatMine(near: base, cmd: cmd, gameState: gameState, tankTile: tankTile)
        }

        // Wait until fully restocked — especially armor, since we
        // retreated because we were damaged. Don't leave early.
        let margin: Int32 = TakeParameters.active.fillToMax > 0 && !isInRefuelHurry ? 0 : 2
        let fullyStocked = gameState.tankshells >= Int32(kMaxShells) - margin
            && gameState.tankarmor >= Int32(kMaxArmor) - margin
            && gameState.tankmines >= Int32(kMaxMines / 2)

        // Stay while the builder can put a carried pillbox down here.
        let placing = refuelBase.map { isPlacingPill(on: $0, tankTile: tankTile) } ?? false
            || phasePlan.placementWait != nil
        if fullyStocked && !placing {
            state = .scanning
        }
    }

    func handleExploring(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        if needsShellsFirst(tankTile: tankTile) {
            NSLog("[Brain] Out of shells — refuelling before exploring")
            exploreTarget = nil
            state = .scanning
            return
        }
        // Check if a base target has appeared while exploring
        if let target = pickTargetBase(tankTile: tankTile) {
            targetBase = target
            planPathToTarget(from: tankTile, to: target.pos, breakWalls: true)
            state = .navigatingToBase
            return
        }

        // Check if we can already see the explore target chunk (no need to walk right up to it)
        if let target = exploreTarget {
            if exploreTargetIsDone(target) {
                // We can see it from here — pick a new target
                exploreTarget = nil
                exploreFailCount = 0
            }
        }

        if exploreTarget == nil {
            if hasUnseenTargetsToFind, let target = pickExploreTarget(tankTile: tankTile) {
                exploreTarget = target
                exploreIsRevisit = false
                exploreFailCount = 0
                NSLog("[Brain] Explore target: (%d, %d)", target.x, target.y)
                if !planPathToTarget(from: tankTile, to: target, breakWalls: true, allowBoats: exploreByBoat) {
                    // Can't reach this place — note its chunk and try another
                    explorationMemory.noteFailure(of: chunkFor(target), at: tickCount)
                    exploreTarget = nil
                    return
                }
            } else if hasUnseenTargetsToFind {
                // Every place is explored or unreachable. A round on foot is
                // followed by a round with a boat, which may reach more. After
                // that round, the tank stops looking for unseen targets.
                if exploreByBoat {
                    NSLog("[Brain] The reachable map has been seen — no more exploring for unseen targets")
                    reachableMapSeen = true
                } else {
                    NSLog("[Brain] Nothing more to explore on foot — exploring with a boat")
                    exploreByBoat = true
                    explorationMemory.forgetFailures()
                }
                state = .scanning
                return
            } else if mayRevisit(tankTile: tankTile), let target = pickRevisitTarget(tankTile: tankTile) {
                exploreTarget = target
                exploreIsRevisit = true
                exploreFailCount = 0
                // The brain chooses its goal again each second, so the same
                // revisit starts again and again: it logs only a new place.
                if lastRevisitTarget != target {
                    NSLog("[Brain] Revisiting (%d, %d), not seen for %d seconds", target.x, target.y,
                          (explorationMemory.ticksSinceSeen(target, at: tickCount) ?? 0) / kTicksPerSec)
                    lastRevisitTarget = target
                }
                if !planPathToTarget(from: tankTile, to: target, breakWalls: true, allowBoats: exploreByBoat) {
                    explorationMemory.noteFailure(of: chunkFor(target), at: tickCount)
                    exploreTarget = nil
                    exploreIsRevisit = false
                    return
                }
            } else {
                state = .scanning
                return
            }
        }

        // A visit to a place that the tank has not seen for a long time has
        // the lowest priority: the brain chooses its goal again each second.
        if exploreIsRevisit && replanCounter >= replanInterval {
            exploreTarget = nil
            exploreIsRevisit = false
            state = .scanning
            return
        }

        // Replan periodically
        if replanCounter >= replanInterval, let target = exploreTarget {
            // Also re-check for bases each replan
            if let base = pickTargetBase(tankTile: tankTile) {
                targetBase = base
                planPathToTarget(from: tankTile, to: base.pos, breakWalls: true)
                state = .navigatingToBase
                return
            }
            if !planPathToTarget(from: tankTile, to: target, breakWalls: true, allowBoats: exploreByBoat) {
                exploreFailCount += 1
            }
        }

        // Follow the path
        if let path = currentPath, !path.isEmpty {
            followPathBreakingWalls(path, cmd: cmd, gameState: gameState, tolerance: SteeringController.travelTolerance)
        } else {
            // Can't reach explore target — wait for replan. exploreFailCount
            // is incremented in planPathToTarget when pathfinding fails.
            cmd.decelerate = true
            if exploreFailCount >= maxExploreFailures {
                // Mark this chunk as explored (even though we couldn't reach it)
                // so we don't keep trying
                if let target = exploreTarget {
                    explorationMemory.noteFailure(of: chunkFor(target), at: tickCount)
                }
                exploreTarget = nil
                exploreIsRevisit = false
                exploreFailCount = 0
            }
        }
    }

    // MARK: - State Reset

    func resetBrainState() {
        state = .scanning
        shelter = nil
        shelterTrip = false
        targetBase = nil
        currentPath = nil
        refuelBase = nil
        replanCounter = 0
        pathFailCount = 0
        progress.reset()
        unreachableTargets.removeAll()
        exploreTarget = nil
        escapeTarget = nil
        pillAttack = nil
        captureTry = nil
        fightPlayer = nil
        hidingSpot = nil
        angryPill = nil
        treeTrip = nil
        boatNeededUntil = 0
        exploreFailCount = 0
        // Keep the exploration memory: a place that the tank could not reach
        // stays so after a respawn.
        exploreIsRevisit = false
    }

    // MARK: - Decision Making

    /// Returns true when the tank needs to refuel and a friendly base exists
    /// to refuel on. Without such a base, the brain goes on and avoids danger.
    func shouldRetreat(gameState: GSRobotGameState) -> Bool {
        return (Float(gameState.tankarmor) <= fightOrFlight.retreatArmour || fightOrFlight.advice == .retreat)
            && !refuelsByDeath
            && world.nearestSafeFriendlyBase(to: tilePosFromVec2f(gameState.tankposition)) != nil
    }

    /// Returns the weighing of a retreat against a fight for the enemy tank
    /// that is nearest to the tank, with the distance to the best refuel base.
    func makeFightOrFlight(gameState: GSRobotGameState, tankTile: TilePos) -> FightOrFlight {
        let tank = gameState.tankposition
        var threat: TankThreat?
        var baseTiles: Float?
        if let enemy = world.enemyTanks.min(by: { distance($0.position, tank) < distance($1.position, tank) }) {
            let dist = distance(enemy.position, tank)
            if dist <= FightOrFlight.hunterDistance && dist > 0.01 {
                let approach = approachSpeed(of: enemy, toward: tank)
                threat = TankThreat(player: enemy.player, distance: dist, approach: approach,
                                    armour: enemyWatch.armour(of: enemy.player, at: gameState.tick),
                                    chaseRate: huntersRate,
                                    canShoot: dist <= fightEngageDistance && hasClearShot(at: enemy, gameState: gameState)
                                        && gameState.tankhasboat == 0)
                baseTiles = rankedRefuelBases(near: tankTile).first.map { $0.base.pos.floatDistance(to: tankTile) * 1.25 }
            }
        }
        return FightOrFlight(armour: Float(gameState.tankarmor), shells: Float(gameState.tankshells), threat: threat,
                             baseTiles: baseTiles, profileRetreatArmour: Float(world.risk.retreatArmour))
    }

    /// The numbers of the friendly bases that are nearly out of armour, by the
    /// estimate of their stocks.
    var emptyBases: Set<Int> {
        Set(world.friendlyBases.filter { base in
            friendlyStocks.estimate(of: base.number, at: gameTick).map { $0.armour < Float(emptyBaseArmour) } ?? false
        }.map(\.number))
    }

    /// Returns the safe friendly base to refuel on: the base for the carried
    /// pillboxes when it has armour, else the base with the lowest refuel
    /// cost (see `rankedRefuelBases`).
    func refuelBaseCandidate(near tankTile: TilePos) -> BaseInfo? {
        if let delivery = pillDeliveryBase(tankTile: tankTile), !emptyBases.contains(delivery.number) {
            return delivery
        }
        return rankedRefuelBases(near: tankTile).first?.base
    }

    /// Returns the base to refuel on, as `refuelBaseCandidate` does, but
    /// not the base under the tank when it has nothing to give.
    func usefulRefuelBase(near tankTile: TilePos) -> BaseInfo? {
        guard let base = refuelBaseCandidate(near: tankTile) else { return nil }
        guard base.pos == tankTile,
              stocksOf(base, at: gameTick).given(to: refuelPlanner().needs).isEmpty else { return base }
        return rankedRefuelBases(near: tankTile, excluding: [base.number]).first?.base
    }

    func transitionToRetreat(tankTile: TilePos) {
        noteRule("retreat")
        state = .retreatingToRefuel
        calmCrossingTick = nil
        if let threat = fightOrFlight.threat, fightOrFlight.isHunted {
            NSLog("[Brain] Retreating at %.0f armour from the tank of player %d, %.1f tiles away, with about %.0f armour, "
                  + "which hits %.2f times a second; the retreat armour is %.0f, the profile %.0f",
                  fightOrFlight.armour, threat.player, threat.distance, threat.armour, threat.chaseRate,
                  fightOrFlight.retreatArmour, fightOrFlight.profileRetreatArmour)
        }
        refuelBase = refuelBaseCandidate(near: tankTile)
        if let base = refuelBase {
            logRefuelChoice("Refuelling at", base: base)
        }
        currentPath = nil
        replanCounter = replanInterval // Force immediate replan
    }

    /// Returns true when the tank at `tankTile` does better to go to `base`
    /// than to go on to its target `current`: `base` is neutral and `current`
    /// is not, or the path to `base` is shorter. As in `pickTargetBase`, each
    /// pillbox that covers a base counts as 40 more tiles.
    func isBetterDrive(to base: BaseInfo, than current: BaseInfo, from tankTile: TilePos) -> Bool {
        guard let now = world.base(at: current.pos), now.ownership == base.ownership else { return true }
        func cost(_ target: BaseInfo) -> Float? {
            pathfinder.findPath(from: tankTile, to: target.pos, breakWalls: stocks.shells >= wallBreakMinShells).map {
                $0.totalCost / grassPathCost
                    + TakeParameters.active.baseCoverTiles * world.armourFactor * Float(world.pillsThreatening(target.pos).count)
            }
        }
        guard let currentCost = cost(now) else { return true }
        guard let otherCost = cost(base) else { return false }
        return otherCost + baseSwitchMargin < currentCost
    }

    /// The tiles by which the drive to another base must be shorter before the
    /// tank changes its target.
    var baseSwitchMargin: Float { 2 }

    /// Pick the best target base to go after, skipping recently-unreachable targets.
    /// The friendly bases that at least `TakeParameters.corePills` live
    /// friendly pillboxes cover, within 4 tiles.
    var coreBases: [BaseInfo] {
        world.friendlyBases.filter { base in
            world.pills.filter { $0.ownership == .friendly && $0.armorLevel > 0 && $0.pos.floatDistance(to: base.pos) <= 4 }
                .count >= max(1, Int(TakeParameters.active.corePills))
        }
    }
    /// The tiles from a held base within which the player takes neutral
    /// bases, once it holds enough defended bases.
    var coreReach: Float { 20 }
    /// The tiles from a held base within which the player shoots down enemy
    /// bases, once it holds enough defended bases.
    var raidReach: Float { 30 }
    /// The number of the last enemy base that a raid went for, so that the
    /// log shows each raid once.
    var lastRaidLog: Int?

    func pickTargetBase(tankTile: TilePos) -> BaseInfo? {
        // Expire old blacklist entries
        unreachableTargets = unreachableTargets.filter { tickCount - $0.value < unreachableCooldown }

        func isReachable(_ base: BaseInfo) -> Bool {
            return unreachableTargets[base.pos] == nil && !isContested(base)
        }

        // Prefer neutral bases (easy capture) to hostile bases. Among them,
        // prefer near bases that no pillbox covers: each covering pillbox
        // counts as 40 more tiles, and more when the tank is damaged.
        func cost(_ base: BaseInfo) -> Float {
            return baseTargetCost(base, from: tankTile) + settleCost(of: base)
        }
        // With `holdCore`, a player who holds enough defended bases keeps to
        // the area of those bases: it takes neutral bases near them, and
        // shoots down the enemy bases near them, the nearest first.
        let core = coreBases
        let holdsCore = TakeParameters.active.holdCore > 0 && world.hasOpponents
            && Float(core.count) >= TakeParameters.active.holdCore
        func nearCore(_ base: BaseInfo, within reach: Float) -> Bool {
            core.contains { $0.pos.floatDistance(to: base.pos) <= reach }
        }
        if holdsCore, posture.attacksBases {
            let canShootCore = stocks.shells > Int32(kLowShellsThreshold)
            func raidArmour(_ base: BaseInfo) -> Float {
                hostileArmour.armour(of: base.number, at: gameTick) ?? BaseArmourEstimates.maxArmour
            }
            let neutral = world.neutralBases.filter { isReachable($0) && nearCore($0, within: coreReach) }
                .map { ($0, cost($0)) }
            let raids = world.hostileBases.filter { base in
                isReachable(base) && nearCore(base, within: raidReach) && world.pillsInRange(base.pos).isEmpty
                    && (canShootCore || raidArmour(base) < BaseArmourEstimates.blockingArmour)
            }.map { ($0, cost($0) + TakeParameters.active.baseArmourTiles * raidArmour($0)) }
            if let best = (neutral + raids).min(by: { $0.1 < $1.1 }) {
                if best.0.ownership == .hostile, lastRaidLog != best.0.number {
                    lastRaidLog = best.0.number
                    NSLog("[Brain] Raiding the enemy base at (%d, %d) near the held bases", best.0.pos.x, best.0.pos.y)
                }
                return best.0
            }
            return nil
        }
        // A hit on a base heats the pillboxes of its owner near it, so attack
        // a hostile base only when no live hostile pillbox covers it. Take
        // those pillboxes first.
        // A hostile base takes shells, so without them the brain does other
        // things until it can refuel.
        func armour(_ base: BaseInfo) -> Float {
            return hostileArmour.armour(of: base.number, at: gameTick) ?? BaseArmourEstimates.maxArmour
        }
        func hostileCost(_ base: BaseInfo) -> Float {
            return hostileTargetCost(base, from: tankTile)
        }
        let canShoot = stocks.shells > Int32(kLowShellsThreshold)
        // With `TakeParameters.hostileShellReserve`, a base whose armour
        // would take the shells below that reserve waits while a hostile
        // pillbox is left to attack: the shells go to the pillbox.
        let reserve = TakeParameters.active.hostileShellReserve
        let keepsShells = reserve > 0 && world.pills.contains { $0.ownership == .hostile && $0.armorLevel > 0 }
        func affordable(_ base: BaseInfo) -> Bool {
            !keepsShells || armour(base) < BaseArmourEstimates.blockingArmour
                || Float(stocks.shells)
                    - (armour(base) - BaseArmourEstimates.blockingArmour) / BaseArmourEstimates.hitDamage >= reserve
        }
        // The cheapest hostile base to raid, or nil. A tank that carries
        // pillboxes to put down does not attack a base: the pillboxes that
        // it drops when it dies go to the enemy.
        func bestRaid() -> BaseInfo? {
            guard posture.attacksBases else { return nil }
            return world.hostileBases.filter({ base in
                isReachable(base) && world.pillsInRange(base.pos).isEmpty
                    && (canShoot || armour(base) < BaseArmourEstimates.blockingArmour) && affordable(base)
            }).min(by: { hostileCost($0) < hostileCost($1) })
        }
        if let best = world.neutralBases.filter(isReachable).min(by: { cost($0) < cost($1) }) {
            // With the focus on bases (`playFocus`), a raid that costs less
            // than the neutral base with the focus bonus comes first.
            if playFocus == .bases, let raid = bestRaid(), hostileCost(raid) - focusTiles < cost(best) {
                NSLog("[Brain] Focus on bases: raiding the enemy base at (%d, %d) before the neutral base at (%d, %d)",
                      raid.pos.x, raid.pos.y, best.pos.x, best.pos.y)
                return raid
            }
            return best
        }
        // All known bases are blacklisted or none exist, so the brain falls
        // through to exploration mode.
        return bestRaid()
    }

    /// Returns the cost in tiles of a drive from `tankTile` to take `base`:
    /// its distance, and 40 more tiles for each live hostile pillbox that
    /// covers it, more when the tank is damaged (`WorldModel.armourFactor`).
    func baseTargetCost(_ base: BaseInfo, from tankTile: TilePos) -> Float {
        return base.pos.floatDistance(to: tankTile)
            + TakeParameters.active.baseCoverTiles * world.armourFactor * Float(world.pillsThreatening(base.pos).count)
            + enemyClaimCost(at: base.pos, from: tankTile)
    }

    /// Returns the cost in tiles of a raid from `tankTile` on the hostile
    /// `base`: its `baseTargetCost`, half a tile for each armour point
    /// that the base has by its estimate, and `nearAreaBonus` tiles less
    /// when it lies near the player's area. A weakened base is an
    /// unfinished target, and a base near the player's area is where the
    /// enemy refuels to attack it.
    func hostileTargetCost(_ base: BaseInfo, from tankTile: TilePos) -> Float {
        let armour = hostileArmour.armour(of: base.number, at: gameTick) ?? BaseArmourEstimates.maxArmour
        return baseTargetCost(base, from: tankTile) + TakeParameters.active.baseArmourTiles * armour - (isNearOwnArea(base) ? nearAreaBonus : 0)
    }

    // MARK: - Path Planning

    /// Plans the path to `to`. With `breakWalls`, the path can go through
    /// walls that the tank shoots on the way, when the tank has the shells.
    /// With `allowBoats` false, the path does not board a boat; a tank in a
    /// boat keeps it until it lands. With `avoidingTanks`, the path keeps
    /// away from the enemy tanks in sight.
    @discardableResult
    func planPathToTarget(from: TilePos, to: TilePos, breakWalls: Bool = false, allowBoats: Bool = true,
                          avoidingTanks: Bool = false, wallShells: Int32? = nil) -> Bool {
        replanCounter = 0
        updateTreeDetour()
        pathfinder.tankThreats = avoidingTanks || isDefenceless
            ? world.enemyTanks.map { Pathfinder.TankAvoidance(position: $0.position, weight: avoidanceWeight(of: $0.player)) }
            : []
        defer { pathfinder.tankThreats = [] }
        // A base at the end of the path refills the shells: a neutral one
        // when the tank takes it, a friendly one from its stocks. The tank
        // then spends its last shells on the walls on the way.
        let refills = world.base(at: to).map { base in
            base.ownership == .neutral
                || (base.ownership == .friendly && stocksOf(base, at: gameTick).shells >= retreatWallBaseShells)
        } ?? false
        let minimumShells = wallShells ?? (refills ? refillWallShells : wallBreakMinShells)
        currentPath = pathfinder.findPath(from: from, to: to, breakWalls: breakWalls && stocks.shells >= minimumShells,
                                          allowBoats: allowBoats)
        steering.resetPathProgress()
        if let path = currentPath {
            NSLog("[Brain] Path: (%d,%d)→(%d,%d), %d waypoints, cost %.1f",
                  from.x, from.y, to.x, to.y, path.waypoints.count, path.totalCost)
            return true
        } else {
            NSLog("[Brain] Path FAILED: (%d,%d)→(%d,%d)", from.x, from.y, to.x, to.y)
            return false
        }
    }

    // MARK: - Shell Dodging

    /// Changes the speed when a shell will hit the tank, and keeps the turn
    /// commands of the steering.
    func applyShellDodging(cmd: GSRobotCommandState, gameState: GSRobotGameState) {
        let current: ShellDodger.SpeedChange
        if cmd.accelerate && !cmd.decelerate {
            current = .accelerate
        } else if cmd.decelerate && !cmd.accelerate {
            current = .brake
        } else {
            current = .keep
        }
        guard TakeParameters.active.dodgeTurns > 0 else {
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

    // MARK: - Helpers

    func applySteeringToCmd(_ steer: SteeringOutput, cmd: GSRobotCommandState) {
        if steer.accelerate { cmd.accelerate = true }
        if steer.decelerate { cmd.decelerate = true }
        if steer.left { cmd.left = true }
        if steer.right { cmd.right = true }
    }
}
