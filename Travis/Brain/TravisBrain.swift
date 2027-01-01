//
//  TravisBrain.swift
//  Travis
//
//  The state of the brain, and the order of the work in one step.
//

import Foundation
import BoloKit

// MARK: - Brain State Machine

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
    /// The dodger without the cover on the map. Use `dodger`.
    private let openDodger = ShellDodger(keepsSpeed: Parameters.driving.dodgeKeepsSpeed)
    /// The dodger for the present map: it leaves out shells that a wall, forest
    /// or a pillbox stops.
    var dodger: ShellDodger {
        guard Parameters.driving.dodgeUsesCover else { return openDodger }
        var dodger = openDodger
        let world = self.world
        dodger.stopsShell = { point in
            let pos = tilePosFromVec2f(point)
            return world.stopsLandShell(world.tile(at: pos))
        }
        return dodger
    }
    /// The classical fight controller. It also aims and fires outside a fight.
    let classicalFighter = ClassicalFightController()
    /// The controller of the tank in the state `fightingTank`. It also dodges
    /// shells in that state.
    var fightController: FightController = NeuralFightController.fromEnvironment() ?? ClassicalFightController()

    /// What the tank does now, with the data of that work.
    var state: BrainState = .scanning {
        didSet {
            guard state.kind != oldValue.kind else { return }
            NSLog("[Brain] %@ → %@ (step %d)", "\(oldValue.kind)", "\(state.kind)", tickCount)
            // An attempt to drive onto a base ends with the attack.
            baseAttack.captureTry = nil
            hiding.spot = nil
            noteInterrupted(oldValue)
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
    /// The changes of the goal that the interruptions made.
    var interruptionLog = InterruptionLog()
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
    /// A turning dodge that the tank holds, and the tick at which it started.
    var heldDodge: (dodge: ShellDodger.Dodge, start: Int32)?
    /// The estimated fire interval of each pillbox.
    var pillHeat = PillHeatTracker()
    var pillRepairs = PillRepairWatch()
    /// The recent changes of owner of the bases.
    var baseContests = BaseContestWatch()
    /// The stocks of the tank on this step.
    var stocks = TankStocks()
    /// The state of the game on this step. Its pointers are valid only while the
    /// step runs.
    var gameState = GSRobotGameState()
    /// The tile of the tank on this step. While the tank is dead, this is the
    /// tile of its last step.
    var tankTile = TilePos(x: -1, y: -1)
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
    /// The shots at enemy builders.
    var builderHunt = BuilderHunt()
    /// The players whose builder is dead.
    var builderDeaths = BuilderDeaths()
    /// The boat that the brain builds or needs.
    var boat = BoatWork()
    /// The last choice of a goal, for the log.
    var goalLog = GoalLog()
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
    /// Where the player last saw each enemy tank.
    var enemySightings = EnemySightings()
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

    public func stepXBoloRobot(with newState: GSRobotGameState) -> GSRobotCommandState {
        gameState = newState
        let cmd = GSRobotCommandState()
        tickCount += 1
        acceptAllianceRequests(cmd: cmd)

        // A tank with 0 armour is still alive: the next hit kills it. So the
        // check is `tankalive`, not the armour.
        guard gameState.tankalive else {
            noteDeath()
            return cmd
        }
        stocks = TankStocks(shells: gameState.tankshells, trees: gameState.tanktrees, pills: gameState.tankpillcount,
                            armour: gameState.tankarmor, mines: gameState.tankmines)
        noteSpawnAndBuilder()

        let stateBefore = state
        tankTile = tilePosFromVec2f(gameState.tankposition)
        observeGame()
        noteBoatChange()
        observeSurroundings()
        observeBuilderDeaths()
        abandonGoalWhenLost()
        lastTankTile = tankTile
        updateRefuelsByDeath()

        // The goal of the last step goes on, unless something more urgent
        // happened.
        considerInterruptions()
        noteSlowGroundOffPath()

        runState(cmd: cmd)
        completeCommands(cmd: cmd)
        world.notePlannedMine(cmd.buildercommand == .BUILDERMINE ? TilePos(x: Int(cmd.builderx), y: Int(cmd.buildery)) : nil,
                              isBuilderOut: gameState.builder == .outside)

        startTreesBeforePillAttack(from: stateBefore)
        applyForcedGoal()
        recordDecision(from: stateBefore)
        return cmd
    }

    // MARK: - State Reset

    /// Remembers the work of the state that the brain left, for the goals that
    /// come back to it or that give it up later.
    private func noteInterrupted(_ left: BrainState) {
        switch left {
        case .navigatingToBase(let base), .attackingBase(let base):
            baseAttack.lastTarget = base
        case .landingWork(let work):
            landings.interrupted = work
        default:
            break
        }
    }

    /// Forgets the current goal and the work for it. The brain keeps what it
    /// learned about the map and the other players.
    func resetBrainState() {
        state = .scanning
        shelterWork.plan = nil
        shelterWork.getsTrees = false
        baseAttack.lastTarget = nil
        route.reset()
        progress.reset()
        baseAttack.captureTry = nil
        hiding.spot = nil
        boat.neededUntil = 0
        exploration.failCount = 0
        // The exploration memory stays: a place that the tank could not reach
        // stays so after a respawn.
    }
}
