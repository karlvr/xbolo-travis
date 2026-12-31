//
//  TravisBrain.swift
//  Travis
//
//  The state of the brain, and the order of the work in one step.
//

import Foundation
import BoloKit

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
    /// The stocks of each friendly base when the player last saw them, with an
    /// estimate for now. The status panel shows the stocks of only the nearest
    /// friendly base. A base refills slowly, so an empty base stays nearly
    /// empty for a long time.
    var friendlyStocks = FriendlyBaseStocks()
    /// The estimated armour of each hostile base, from the owner changes, the
    /// refill and the hits that the player sees.
    var hostileArmour = BaseArmourEstimates()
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

        // A tank with 0 armour is still alive: the next hit kills it. So the
        // check is `tankalive`, not the armour.
        guard gameState.tankalive else {
            noteDeath(gameState: gameState)
            return cmd
        }
        noteSpawnAndBuilder(gameState: gameState)

        let stateBefore = state
        let tankTile = tilePosFromVec2f(gameState.tankposition)
        observeGame(gameState: gameState)
        noteBoatChange(gameState: gameState)
        observeSurroundings(gameState: gameState, tankTile: tankTile)
        abandonGoalWhenLost(gameState: gameState, tankTile: tankTile)
        lastTankTile = tankTile
        updateRefuelsByDeath(tankTile: tankTile)

        // The goal of the last step goes on, unless something more urgent
        // happened.
        considerSupplies(gameState: gameState, tankTile: tankTile)
        considerLeavingFireInBoat(gameState: gameState, tankTile: tankTile)
        considerFight(gameState: gameState)
        considerAngeringPill(gameState: gameState)
        considerLeavingFireLine(gameState: gameState, tankTile: tankTile)
        considerDefending(gameState: gameState, tankTile: tankTile)
        considerFetchingBuilder(gameState: gameState, tankTile: tankTile)
        considerShootingBuilder(gameState: gameState, tankTile: tankTile)
        considerLandingWork(gameState: gameState, tankTile: tankTile)
        considerBaseOnTheWay(tankTile: tankTile)
        noteSlowGroundOffPath(gameState: gameState, tankTile: tankTile)

        runState(cmd: cmd, gameState: gameState, tankTile: tankTile)
        completeCommands(cmd: cmd, gameState: gameState, tankTile: tankTile)

        startTreesBeforePillAttack(from: stateBefore, gameState: gameState, tankTile: tankTile)
        applyForcedGoal(tankTile: tankTile, gameState: gameState)
        recordDecision(from: stateBefore, gameState: gameState, tankTile: tankTile)
        return cmd
    }

    // MARK: - State Reset

    /// Forgets the current goal and the work for it. The brain keeps what it
    /// learned about the map and the other players.
    func resetBrainState() {
        state = .scanning
        shelterWork.plan = nil
        shelterWork.getsTrees = false
        baseAttack.target = nil
        route.reset()
        refuel.base = nil
        progress.reset()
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
}
