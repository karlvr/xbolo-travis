//
//  TravisBrain+Pillboxes.swift
//  Travis
//
//  Attacks and captures pillboxes.
//

import Foundation
import BoloKit

/// An attack on one pillbox: the pillbox, the tile to shoot it from, and the
/// phase of the attack.
struct PillAttack {
    enum Phase {
        /// The tank waits out of range while the builder builds the walls of
        /// `take`.
        case buildingWalls(startTick: Int)
        /// The tank drives to `spot`.
        case approaching
        /// The tank stands in range and fires.
        case firing
        /// The tank stopped firing and stands still until hits push it out
        /// of the pillbox's range. This costs less armour than a turn away
        /// under fire.
        case ceasing(Cease)
        /// The tank waits out of range after a burst, until the pillbox is
        /// cool enough for the next burst.
        case cooling(startTick: Int)
    }
    /// The progress of the tank out of range after it stopped firing.
    struct Cease {
        /// The tick and the distance from the pillbox when the tank stopped.
        let startTick: Int32
        let startDistance: Float
        /// The tick of the last hit on the tank, and its armour after it.
        var lastHitTick: Int32
        var armour: Int32
        /// The side of the way out: +1 to the left of the line from the
        /// pillbox, -1 to the right, 0 before the brain picks one.
        var side: Float = 0
        /// The angle in degrees between the way out and the line from the
        /// pillbox to the tank.
        var dodgeAngle = TakeParameters.active.dodgeAngle
        /// The heading of the way out in radians, or nil before the brain
        /// picks one. The tank keeps it until something blocks it: a tank
        /// that picks again after each push of a hit turns to and fro, and
        /// stays in the fire.
        var heading: Float?

        init(tick: Int32, distance: Float, armour: Int32) {
            startTick = tick
            startDistance = distance
            lastHitTick = tick
            self.armour = armour
        }
    }
    /// The number of the pillbox.
    let pill: Int
    /// The tile that the tank drives to, to shoot the pillbox.
    var spot: TilePos?
    var phase = Phase.approaching
    /// The walls that stop the pillbox's shells, when the attack uses them.
    var take: WallTake?
    /// True after the brain planned walls for this attack, with or without
    /// a plan. A plan costs time, so it is made once.
    var wallsPlanned = false
    /// The times that the brain planned the walls again after the builder
    /// built none of them in time.
    var wallReplans = 0
    /// The step at which the brain planned the walls.
    var wallsPlanTick = 0
    /// True after the brain planned a wall for the pickup of the dead
    /// pillbox, with or without a plan.
    var shieldPlanned = false
    /// The tank shells that the cover on the line of fire from `spot` may
    /// take. It is 0 for a spot with a clear line.
    var coverLimit = 0
    /// The steps for which the tank has had no clear line of fire while it
    /// fires, in a row.
    var blockedSteps = 0
    /// The game tick at which the tank, in the fire of the pillbox with no
    /// shells left, started to wait for a death that refuels it, or nil.
    var deathWaitSince: Int32?
    /// The armour of the tank when the present sortie started to fire.
    var firingArmour: Int32 = 0
    /// The armour of the pillbox when the present sortie started to fire.
    var firingPillArmour = 0
    /// The shells of the tank when the present sortie started to fire.
    var firingShells: Int32 = 0
    /// True when the last sortie ended after a burst, so that the tank waits
    /// near the pillbox and attacks again.
    var endedWithBurst = false
    /// The number of times that the tank waited and attacked again.
    var returns = 0
    /// True when the tank spends its armour to kill a weak pillbox.
    var finishing = false
    /// True when the attack plans walls even when one sortie without them
    /// could kill the pillbox.
    var wantsWalls = false
    /// The pass that a pass controller drives, or nil (see `runTakePass`).
    var pass: TakePass?
    /// The waiting tile at the outer end of an open lane, or nil.
    var passWait: TilePos?
    /// True while the tank stands in the pillbox's fire.
    var underFire: Bool {
        switch phase {
        case .approaching, .buildingWalls, .cooling: return false
        case .firing, .ceasing: return true
        }
    }
}

/// How the tank gets a tile from which it shoots a pillbox.
enum PillAttackWay: Equatable {
    /// A tile with a clear line of fire, out of the range of other pillboxes.
    case plain
    /// A tile with forest or walls on the line of fire. The shells of the tank
    /// and of the pillbox clear the cover, in `shells` shells.
    case throughCover(shells: Int)
    /// A tile that the builder covers with walls against the pillboxes that
    /// fire at it, and against the pillbox itself, with `trees` trees.
    case behindWalls(trees: Int)

    /// The cost in tiles that the way adds to the cost of the attack.
    var extraCost: Float {
        switch self {
        case .plain: return 0
        case .throughCover(let shells): return 4 + 2 * Float(shells)
        case .behindWalls(let trees):
            // With `bigWallPlans`, a plan that needs more trees costs more.
            return TakeParameters.active.bigWallPlans > 0 ? 20 + Float(trees) : 30
        }
    }
}

/// The drive to a dead pillbox: its length in ticks, and the expected hits of
/// live pillboxes on the way in and on the way out of their range.
struct PickupTrip {
    var ticks: Float = 0
    var hitsIn: Float = 0
    var hitsOut: Float = 0
}

/// What the brain learned about the pillboxes in its attacks. It stays when an
/// attack ends.
struct PillMemory {
    /// The live pillbox that the tank attacked last, or nil.
    var lastAttacked: Int?
    /// The last firing spot of an attack on each pillbox, by number.
    var lastFiringSpots: [Int: TilePos] = [:]
    /// The orders that the builder had for each lane road of a pillbox
    /// attack.
    var laneRoadTries: [TilePos: Int] = [:]
    /// The tiles of pillboxes that the brain could not attack, and the step
    /// count before which it does not try again.
    var retryAfter: [TilePos: Int] = [:]
    /// The way to get a firing spot for each pillbox, and the step count at
    /// which the brain found it. Nil means that the brain found no way.
    var attackWays: [Int: (tick: Int, way: PillAttackWay?)] = [:]
    /// For each dead pillbox, whether the tank could go for it at the step
    /// count `tick` with `armour` armour (`canPickUp`).
    var pickupChecks: [Int: (tick: Int, armour: Int32, canPickUp: Bool)] = [:]
    /// The numbers of the pillboxes that the tank may shoot through heavy
    /// cover (`pillHeavyCoverShellsLimit`), because it had nothing else to do.
    var heavyCover: Set<Int> = []
    /// The attacks on each pillbox, by number, that went back in behind walls
    /// since the tank last filled up.
    var wallReturns: [Int: Int] = [:]
}

extension TravisBrain {

    // MARK: - Bases and pillboxes

    /// The pillboxes that the player holds: its own and the ones that the
    /// tank carries.
    var ownPillCount: Int { world.pills.filter { $0.ownership == .friendly }.count + Int(stocks.pills) }

    /// The distance in tiles within which the tank takes a neutral base also
    /// when the player holds as many bases as its pillboxes allow.
    var nearBaseTiles: Float { 8 }

    /// Returns true when the player holds as many bases as its pillboxes
    /// allow, so that a pillbox comes before the next neutral base. The player
    /// may hold `TakeParameters.basesFirst` bases, and
    /// `TakeParameters.basesPerPill` more for each pillbox. In a game with
    /// opponents this holds only with `TakeParameters.ratioWithOpponents`.
    /// A player that holds every base wins a domination game, so the ratio
    /// also keeps a test game alone going. With `TakeParameters.ratioPeak`
    /// the ratio counts the most bases that the player has held, so bases
    /// that an enemy takes back do not hold back the pillboxes.
    func hasBasesAhead() -> Bool {
        let params = TakeParameters.active
        guard params.basesPerPill >= 0, !world.hasOpponents || params.ratioWithOpponents > 0 else { return false }
        let bases = world.bases.filter { $0.ownership == .friendly }.count
        peakBases = max(peakBases, bases)
        let counted = params.ratioPeak > 0 ? peakBases : bases
        return Float(counted) >= params.basesFirst + params.basesPerPill * Float(ownPillCount)
    }

    // MARK: - Pillbox Attack

    /// The distances from a pillbox of the tiles that the tank drives to, to
    /// shoot it. The tank's gun reaches `kMaxRange` tiles, so the spots lie at
    /// the edge of the gun's reach. There, a few hits push the tank out of the
    /// pillbox's range when the tank stops firing.
    var pillSpotMinDistance: Float { TakeParameters.active.firingDistance - TakeParameters.active.spotDepth }
    var pillSpotMaxDistance: Float { TakeParameters.active.firingDistance }
    /// The distance from a pillbox within which the tank stops and fires,
    /// when its shells reach the pillbox.
    var pillFiringDistance: Float { TakeParameters.active.firingDistance }
    /// The game ticks for which a tank without shells waits in the fire of a
    /// pillbox that does not hit it, before it tries another pillbox: 5
    /// seconds.
    var deathWaitTicks: Int32 { 250 }
    /// The least armour at which the tank stops firing. It stops earlier
    /// when it needs more hits to be pushed out of range, but not earlier
    /// than at `pillCeaseMaxArmour`.
    var pillCeaseArmour: Int { Int(TakeParameters.active.ceaseArmour) }
    var pillCeaseMaxArmour: Int { Int(TakeParameters.active.ceaseMaxArmour) }
    /// The distance that one hit pushes the tank, about. A hit pushes the tank
    /// 8 pixels and one pixel more for each 5 armour that the tank has lost,
    /// at 16 pixels to a tile: 0.5 to 1.0 tiles. The value is for a tank at
    /// the armour where a sortie ends.
    var pillHitPush: Float { 0.7 }
    /// The steps without a clear line of fire after which a tank that fires
    /// ends the sortie: half a second.
    var pillBlockedStepsLimit: Int { 25 }
    /// The farthest distance beyond the reach of the gun from which a tank
    /// that hits pushed out of reach drives back in, in tiles.
    var pillStepBackDistance: Float { 1.4 }
    /// The armour that the tank keeps for the way home, beyond the hits of the
    /// way out of the reach of a pillbox: one hit. A tank that leaves the reach
    /// of the pillbox with nothing left dies on the first hit of the way to its
    /// base. In 24 games of 60 minutes alone, in a tournament game, the tank
    /// died 96 times without this reserve and 79 times with it, and it held
    /// the same 15 pillboxes at 60 minutes. In 30-minute duels, a reserve of
    /// 5 took about 30% fewer pillboxes, so the reserve is 0.
    var pillHomeReserve: Int32 { 0 }
    /// Returns the armour at which the tank stops firing at a pillbox
    /// `distance` tiles away: the armour that covers the hits that push it out
    /// of the reach of the pillbox's shells and `pillHomeReserve`, at least
    /// `pillCeaseArmour` and at most `pillCeaseMaxArmour` and the reserve.
    func pillCeaseArmourLevel(atDistance distance: Float) -> Int32 {
        let exitHits = Int32(max(0, ((pillShellReach - distance) / pillHitPush).rounded(.up)))
        return min(Int32(pillCeaseMaxArmour) + pillHomeReserve, max(Int32(pillCeaseArmour), 5 * exitHits + 5 + pillHomeReserve))
    }
    /// The ticks that a tank needs, on top of its drive, to stop at the firing
    /// distance after it drove back in.
    var pillSettleTicks: Float { 20 }
    /// Returns about how many hits a tank takes while it stands in the fire of
    /// a pillbox for `ticks` ticks, when the pillbox fires once each `interval`
    /// ticks.
    func pillHits(overTicks ticks: Float, interval: Float) -> Int {
        return Int((ticks / max(interval, PillHeatTracker.hottestInterval)).rounded(.up))
    }
    /// Returns about how many hits a tank takes on its way out of the reach of
    /// a pillbox, from `distance` tiles away, when the pillbox fires once each
    /// `interval` ticks. A tank that stands still is pushed out by the hits.
    /// A tank that drives out from a stop takes the hits of the ticks that it
    /// needs for the drive. The tank takes the way with fewer hits.
    func pillExitHits(atDistance distance: Float, interval: Float) -> Int {
        let depth = max(0, pillShellReach - distance)
        let pushes = Int((depth / pillHitPush).rounded(.up))
        let driveTicks = Float(kTicksPerSec) * (2 * depth / kTankAcceleration).squareRoot()
        return min(pushes, pillHits(overTicks: driveTicks, interval: interval))
    }
    /// Returns the armour that a tank needs to drive back in to the firing
    /// distance of a pillbox, from `distance` tiles away, and to leave its
    /// reach again. The tank takes the hits of the drive back in and of the
    /// way out, which depend on the fire interval of the pillbox, and it keeps
    /// the armour of one more hit and `pillHomeReserve`. A hot pillbox gives a
    /// tank that is out of reach no armour to drive back in.
    func pillReapproachArmour(atDistance distance: Float, interval: Float) -> Int32 {
        let driveTicks = Float(kTicksPerSec) * (2 * max(0, distance - pillFiringDistance) / kTankAcceleration).squareRoot()
        let hitsIn = pillHits(overTicks: driveTicks + pillSettleTicks, interval: interval)
        let hitsOut = pillExitHits(atDistance: pillFiringDistance, interval: interval)
        return Int32(5 * (hitsIn + hitsOut) + 5) + pillHomeReserve
    }
    /// The distance from a pillbox that its shells reach, with a margin.
    var pillShellReach: Float { WorldModel.pillRange + 0.1 }
    /// The longest flight of a pillbox shell, in ticks, with a margin of 3
    /// ticks.
    var pillShellFlightTicks: Int32 {
        Int32(((WorldModel.pillRange - kPillShellStart) / kShellVelocity * Float(kTicksPerSec)).rounded(.up)) + 3
    }
    /// The ticks after the tank stops firing within which hits must push the
    /// tank back. After that, the tank drives out of range.
    var pillCeaseStuckTicks: Int32 { 30 }
    /// The deepest distance inside a pillbox's range from which the tank
    /// waits for hits to push it out. The hits push the tank
    /// `pillHitPush` tiles each, so this is about 3 hits.
    var pillCeaseMaxDepth: Float { 2.5 }
    /// The shortest estimated fire interval, in ticks, at which the brain
    /// starts an attack on a live pillbox. A hot pillbox hits the tank many
    /// times before the tank can fire, so the brain waits for it to cool. A
    /// cooler pillbox gives more hits for the armour of one sortie, so with
    /// few bases to refuel on, the brain waits longer.
    var pillAttackMinInterval: Float { 60 }
    /// The shortest interval when the tank can refuel on 2 or more bases.
    var pillAttackMinIntervalManyBases: Float { 30 }
    /// The shortest interval for a sortie that can kill the pillbox.
    var pillFinishMinInterval: Float { 20 }
    /// The fire interval, in ticks, below which a pillbox counts as hot for
    /// the danger of paths.
    var hotPillInterval: Float { 50 }
    /// The armour and shells that the tank needs to start an attack on a live
    /// pillbox. With less, the brain refuels first.
    var pillAttackMinArmour: Int { Int(TakeParameters.active.minArmour) }
    var pillAttackMinShells: Int { 20 }

    /// True when the tank has the armour and the shells to start an attack on
    /// a live pillbox, or when a death refuels it for less than a trip to a
    /// base (`deathRefuel.isActive`).
    var readyToAttackPills: Bool {
        return deathRefuel.isActive
            || (stocks.armour >= Int32(pillAttackMinArmour) && stocks.shells >= Int32(pillAttackMinShells))
    }

    /// True when a live hostile pillbox covers a friendly base and the tank
    /// lacks the armour or the shells to attack it.
    var coveredBaseNeedsStock: Bool {
        return !readyToAttackPills && world.friendlyBases.contains { !world.pillsInRange($0.pos).isEmpty }
    }

    /// Shoots the target pillbox from a firing spot until its armour is 0,
    /// and then drives over it to pick it up. The retreat rule takes the tank
    /// to refuel when its armour is low, and the attack goes on after that.
    func handleAttackingPill(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        guard var attack = pillAttack, let pill = world.pill(number: attack.pill),
              pill.ownership == .hostile || pill.armorLevel == 0 else {
            // The pillbox is ours and alive, or the map no longer shows it.
            pillAttack = nil
            state = .scanning
            return
        }
        defer { pillAttack = attack }

        if pill.armorLevel == 0 {
            // The shells that the pillbox fired before it died still fly.
            // The tank keeps out of their way until they land.
            if TakeParameters.active.dodgeExit > 0,
               distance(gameState.tankposition, pill.pos.vec2f) <= pillShellReach + 0.5,
               pillShellsInFlight(from: pill, gameState: gameState) {
                var cease: PillAttack.Cease
                if case .ceasing(let current) = attack.phase {
                    cease = current
                } else {
                    cease = PillAttack.Cease(tick: gameState.tick, distance: distance(gameState.tankposition, pill.pos.vec2f),
                                             armour: gameState.tankarmor)
                }
                if cease.side == 0 {
                    cease.side = dodgeSide(from: pill, gameState: gameState)
                }
                attack.phase = .ceasing(cease)
                dodgeOut(from: pill, cease: &cease, cmd: cmd, gameState: gameState)
                attack.phase = .ceasing(cease)
                return
            }
            if shieldedPickup(&attack, dead: pill, cmd: cmd, gameState: gameState, tankTile: tankTile) {
                return
            }
            // A dead pillbox: drive over it to pick it up.
            attack.phase = .approaching
            if tankTile.distance(to: pill.pos) <= 1 {
                // Next to slow ground or water, the tank stops on the tile
                // instead of driving on past it.
                let slowAround = (-1...1).contains { dy in (-1...1).contains { dx in
                    let tile = TilePos(x: pill.pos.x + dx, y: pill.pos.y + dy)
                    return world.isWaterTile(at: tile) || world.tankSpeed(on: tile) < kGrassMaxSpeed
                } }
                applySteeringToCmd(steering.steerToward(target: pill.pos.vec2f, gameState: gameState,
                                                        stopAtTarget: slowAround), cmd: cmd)
                return
            }
            if route.replanCounter >= replanInterval || route.path == nil {
                if !planPathToTarget(from: tankTile, to: pill.pos, breakWalls: true) {
                    abandonPillAttack(pill, reason: "no path to the dead pillbox")
                    return
                }
            }
            if let path = route.path, !path.isEmpty {
                followPathBreakingWalls(path, cmd: cmd, gameState: gameState, tolerance: SteeringController.exactPath)
            }
            return
        }

        if case .buildingWalls(let startTick) = attack.phase {
            buildWalls(&attack, pill: pill, startTick: startTick, cmd: cmd, gameState: gameState, tankTile: tankTile)
            if let take = attack.take {
                setGunRange(distance(take.spot.vec2f, pill.pos.vec2f) + 0.5, cmd: cmd, gameState: gameState)
            }
            return
        }

        let dist = distance(gameState.tankposition, pill.pos.vec2f)
        let otherPillFires = !world.pillsThreatening(tankTile).allSatisfy({ $0.number == pill.number })
        let inPillRange = dist <= WorldModel.pillRange + 0.2

        if case .cooling(let startTick) = attack.phase {
            waitForCooling(&attack, pill: pill, startTick: startTick, dist: dist, otherPillFires: otherPillFires,
                           cmd: cmd, gameState: gameState)
            return
        }
        // Another pillbox that covers the way in and is no stronger comes
        // first: it would fire at the tank during the whole attack.
        if case .approaching = attack.phase, attack.take == nil, TakeParameters.active.shooterFirst > 0,
           let other = world.pillsThreatening(tankTile).first(where: {
               $0.number != pill.number && $0.ownership == .hostile && $0.armorLevel > 0 && $0.armorLevel <= pill.armorLevel
           }) {
            NSLog("[Brain] Pillbox %d covers the way to pillbox %d — taking it first", other.number, pill.number)
            startPillAttack(other)
            return
        }

        if runTakePass(&attack, pill: pill, dist: dist, otherPillFires: otherPillFires, cmd: cmd, gameState: gameState) {
            return
        }

        if case .ceasing(var cease) = attack.phase {
            // Stand still and let the hits push the tank out of range. The
            // shells in flight reach `pillShellReach` tiles, so wait until the tank is out
            // of their reach too, or until they had time to land. Then the
            // brain refuels, and attacks again when the pillbox is cool.
            if gameState.tankarmor < cease.armour {
                cease.lastHitTick = gameState.tick
            }
            cease.armour = gameState.tankarmor
            attack.phase = .ceasing(cease)
            let quietTicks = gameState.tick - cease.lastHitTick
            let outOfRange = dist > WorldModel.pillRange
            if dist > pillShellReach || (outOfRange && quietTicks >= pillShellFlightTicks) || otherPillFires {
                if TakeParameters.active.dodgeExit > 0 && gameState.tankspeed > 0.3 && !otherPillFires {
                    // The way out ends at full speed: stop first, so that
                    // the tank does not drive on into water.
                    cmd.decelerate = true
                    return
                }
                NSLog("[Brain] Out of range of pillbox %d (armour %d)", pill.number, pill.armorLevel)
                attack.phase = .approaching
                if attack.endedWithBurst, !otherPillFires, canReturnAfterBurst(gameState: gameState),
                   let partner = coolPartner(of: pill, tankTile: tankTile, gameState: gameState) {
                    // Another pillbox near is cool: the tank attacks it while
                    // this one cools, and comes back to this one after.
                    NSLog("[Brain] Pillbox %d while pillbox %d cools", partner.number, pill.number)
                    startPillAttack(partner)
                    return
                }
                if attack.endedWithBurst, !otherPillFires, canWallWhileCooling(pill: pill, gameState: gameState) {
                    // The builder builds the walls for the next sortie while
                    // the pillbox cools, and the tank goes back in behind them.
                    NSLog("[Brain] Walls for pillbox %d while it cools: the tank has %d armour", pill.number, gameState.tankarmor)
                    attack.returns += 1
                    attack.take = nil
                    attack.spot = nil
                    attack.wallsPlanned = false
                    attack.wantsWalls = true
                    attack.endedWithBurst = false
                    route.path = nil
                    route.replanCounter = replanInterval
                    return
                }
                if attack.endedWithBurst, !otherPillFires, canReturnAfterBurst(gameState: gameState) {
                    NSLog("[Brain] Waiting for pillbox %d to cool: the tank has %d armour", pill.number, gameState.tankarmor)
                    attack.phase = .cooling(startTick: tickCount)
                    return
                }
                if TakeParameters.active.walledRetry > 0, attack.take != nil, !otherPillFires,
                   gameState.tankarmor >= Int32(pillRetryArmour), gameState.tankshells > Int32(kLowShellsThreshold) {
                    // Build the walls again and attack again when the
                    // pillbox is cool enough (see buildWalls).
                    NSLog("[Brain] Walls again for pillbox %d", pill.number)
                    attack.take = nil
                    attack.spot = nil
                    attack.wallsPlanned = false
                    route.path = nil
                    route.replanCounter = replanInterval
                    return
                }
                if !otherPillFires, attack.returns < finishReturnsLimit,
                   canFinish(pill, interval: PillHeatTracker.calmInterval, gameState: gameState) {
                    NSLog("[Brain] Staying to finish pillbox %d: the tank has %d armour, the pillbox %d",
                          pill.number, gameState.tankarmor, pill.armorLevel)
                    attack.phase = .cooling(startTick: tickCount)
                    attack.finishing = true
                    return
                }
                attack.finishing = false
                state = .scanning
                return
            }
            if TakeParameters.active.dodgeExit > 0 {
                if cease.side == 0 {
                    cease.side = dodgeSide(from: pill, gameState: gameState)
                    attack.phase = .ceasing(cease)
                }
                dodgeOut(from: pill, cease: &cease, cmd: cmd, gameState: gameState)
                attack.phase = .ceasing(cease)
                return
            }
            // When something behind the tank stops the hits from pushing it,
            // or the hits stop before the tank is out of range, drive out of
            // range.
            let pushed = dist - cease.startDistance
            let stuck = gameState.tick - cease.startTick >= pillCeaseStuckTicks && pushed < 0.25
            if !outOfRange && (stuck || quietTicks >= 2 * pillShellFlightTicks),
               let safe = world.nearestSafeTile(from: tankTile) {
                NSLog("[Brain] Hits do not push the tank from pillbox %d — escaping", pill.number)
                attack.phase = .approaching
                escapeTarget = safe
                planPathToTarget(from: tankTile, to: safe)
                state = .escaping
                return
            }
            cmd.decelerate = true
            return
        }

        // A shell from a boat explodes on land, so the tank fires from land.
        let onLand = gameState.tankhasboat == 0 && !world.isWaterTile(at: tankTile)
        // Behind walls, the tank aims past them at a part of the pillbox
        // tile, not at its centre.
        // With `forestLanes`, the tank cuts a lane through the forest and
        // keeps the forest of the plan, which stops the pillbox's shells.
        let window = attack.take.flatMap {
            world.aimWindow(at: pill.pos, from: gameState.tankposition,
                            walls: TakeParameters.active.forestLanes > 0 ? Set($0.allWalls) : [],
                            cutForest: TakeParameters.active.forestLanes > 0)
        }
        let reaches = window != nil || aiming.canReach(tile: pill.pos, from: gameState.tankposition)
        let lineIsOpen = window != nil
            || (world.coverShells(from: gameState.tankposition, to: pill.pos).map { $0 <= attack.coverLimit } ?? false)
        let canFire = onLand && !otherPillFires && reaches && lineIsOpen
        let firing: Bool
        if case .firing = attack.phase { firing = true } else { firing = false }
        let minArmour = attack.returns == 0 ? pillAttackMinArmour
            : attack.finishing ? 10
            : Int(TakeParameters.active.burstRetryArmour)
        // In the range of a pillbox that it passes, a tank that turns back
        // stays in the fire longer than one that drives on.
        let passesPill = TakeParameters.active.driveOnPastPills > 0 && otherPillFires
        if !firing && gameState.tankarmor <= Int32(minArmour) - 10 && !deathRefuel.isActive && !passesPill {
            // Hits on the way cost too much armour: refuel first.
            NSLog("[Brain] Armour too low to attack pillbox %d", pill.number)
            attack.phase = .approaching
            state = .scanning
            return
        }
        // Brake in time to stop near the edge of the gun's reach: each tile
        // deeper in the pillbox's range costs more hits on the way out.
        let stopping = stoppingDistance(speed: gameState.tankspeed)
        // In a lane take, the walls cover the whole lane, but the tank's
        // shells pass them only from the spot: the tank stops on it.
        if !firing, let take = attack.take, take.lane {
            let toSpot = distance(gameState.tankposition, take.spot.vec2f)
            if toSpot < 3 && toSpot >= 0.3 {
                let steer = steering.steerToward(target: take.spot.vec2f, gameState: gameState, stopAtTarget: true)
                applySteeringToCmd(steer, cmd: cmd)
                if gameState.tankspeed > sqrtf(2 * kTankAcceleration * max(toSpot - 0.15, 0)) + 0.2 {
                    cmd.accelerate = false
                    cmd.decelerate = true
                }
                return
            }
        }
        let atSpot = attack.take.map { !$0.lane || distance(gameState.tankposition, $0.spot.vec2f) < 0.3 } ?? true
        // On the way to its spot, the tank can get a clear shot from much
        // nearer. There, nearly each shell of the pillbox hits it, so it
        // drives on.
        let tooNear = attack.take == nil && dist - stopping < TakeParameters.active.minFireDistance
        if canFire && atSpot && (firing || (dist - stopping <= pillFiringDistance && !tooNear)) {
            // Stand, turn the gun to the pillbox and fire.
            if !firing {
                attack.firingArmour = gameState.tankarmor
                attack.firingPillArmour = Int(pill.armorLevel)
                attack.firingShells = gameState.tankshells
            }
            attack.phase = .firing
            attack.blockedSteps = 0
            cmd.decelerate = true
            if let window = window {
                if !firing {
                    NSLog("[Brain] Firing at pillbox %d behind walls: %@, window %.3f", pill.number,
                          world.wallsProtect(from: gameState.tankposition, pill: pill.pos) ? "protected" : "open", window.halfWidth)
                }
                aimThrough(window, cmd: cmd, gameState: gameState)
            } else {
                let diff = normalizeAngle(angleTo(from: gameState.tankposition, to: pill.pos.vec2f) - gameState.tankangle)
                let turnThreshold = aiming.hitTolerance(distance: dist) / 2
                if diff > turnThreshold {
                    cmd.left = true
                } else if diff < -turnThreshold {
                    cmd.right = true
                }
                let aim = aiming.aimAtSolid(tile: pill.pos, gameState: gameState)
                cmd.gunup = aim.gunup
                cmd.gundown = aim.gundown
                cmd.fire = aim.fire
            }
            // Stop firing while the armour still covers the hits that push
            // the tank out of the reach of the pillbox's shells.
            // Deeper in the range, the tank drives out (see endPillSortie), so
            // it never keeps more than pillCeaseMaxArmour for the way out.
            // A tank that came back for another burst drives out at once after
            // the burst, so it keeps less.
            let ceaseArmour = attack.finishing ? 0 : attack.returns > 0 ? Int32(pillCeaseArmour) : pillCeaseArmourLevel(atDistance: dist)
            let outOfShells = gameState.tankshells <= Int32(kLowShellsThreshold)
            if deathRefuel.isActive {
                // A tank that a death refuels keeps firing: it has no trip to a
                // base to save its armour for. Without shells it stays in the
                // fire of the pillbox until the pillbox kills it. When the
                // pillbox does not hit it, another pillbox must.
                if outOfShells {
                    let since = attack.deathWaitSince ?? gameState.tick
                    attack.deathWaitSince = since
                    if gameState.tick - max(since, lastHitTick) > deathWaitTicks {
                        abandonPillAttack(pill, reason: "no shells, and it does not hit the tank")
                        attack.deathWaitSince = nil
                    }
                }
            } else if gameState.tankarmor <= ceaseArmour || outOfShells {
                endPillSortie(&attack, pill: pill, dist: dist,
                              reason: gameState.tankarmor <= ceaseArmour ? "armour" : "shells",
                              gameState: gameState, tankTile: tankTile)
            } else if let take = attack.take, wallsAreSpent(take, pill: pill) {
                endPillSortie(&attack, pill: pill, dist: dist, reason: "walls", gameState: gameState, tankTile: tankTile)
            } else if attack.take == nil, !attack.finishing, burstIsOver(attack, pill: pill, dist: dist, gameState: gameState) {
                // Without walls, the hits come faster with each hit on the
                // pillbox. The tank leaves after a burst, while its shells are
                // still in flight.
                endPillSortie(&attack, pill: pill, dist: dist, reason: burstReason, gameState: gameState, tankTile: tankTile)
            }
            return
        }
        if firing && inPillRange && onLand {
            // The tank can lose the clear line for a moment while it brakes
            // and drifts from the firing spot. It drives back to the spot,
            // and does not end the sortie with its armour whole.
            if !otherPillFires && reaches && !lineIsOpen && attack.blockedSteps < pillBlockedStepsLimit,
               let spot = attack.spot {
                attack.blockedSteps += 1
                applySteeringToCmd(steering.steerToward(target: spot.vec2f, gameState: gameState, stopAtTarget: true), cmd: cmd)
                return
            }
            // A hit pushes the tank 0.5 to 1 tile from the pillbox, and a firing
            // spot lies at the edge of the reach of the gun, so one hit can
            // put the tank out of reach with armour to spare. While the tank
            // has that armour, it drives the short way back in and fires on.
            // The armour must also cover the hits of the drive back in, which
            // depend on how fast the pillbox fires.
            // Behind walls the aim window needs the reach of the gun, so a
            // tank that a hit pushed out of reach has no window. The walls
            // still stand between the tank and the pillbox, so the way back
            // in is open.
            let wayBackIsOpen = lineIsOpen || attack.take != nil
            let canStepBack = !otherPillFires && wayBackIsOpen && !reaches && dist <= pillFiringDistance + pillStepBackDistance
            var stepBackArmour = pillReapproachArmour(atDistance: dist, interval: pillHeat.fireInterval(of: pill.number))
            // With `wallReturn`, walls that still stand stop most hits on
            // the way back in.
            if TakeParameters.active.wallReturn > 0, let take = attack.take, !take.allWalls.isEmpty,
               take.allWalls.allSatisfy({ world.isShellBlock(at: $0) }) {
                stepBackArmour = min(stepBackArmour, 10 + pillHomeReserve)
            }
            if canStepBack && (deathRefuel.isActive || attack.finishing || gameState.tankarmor > stepBackArmour) {
                applySteeringToCmd(steering.steerToward(target: pill.pos.vec2f, gameState: gameState), cmd: cmd)
                return
            }
            endPillSortie(&attack, pill: pill, dist: dist,
                          reason: otherPillFires ? "another pillbox fires"
                              : (reaches ? "no clear shot"
                                 : (canStepBack ? "pushed out of the reach of the gun, the way back in needs \(stepBackArmour) armour"
                                    : "pushed out of the reach of the gun")),
                          gameState: gameState, tankTile: tankTile)
            cmd.decelerate = true
            return
        }

        // Plan walls when one sortie without them cannot kill the pillbox.
        // Plan walls too when no tile out of the range of other pillboxes is
        // free to fire from: walls can shut those pillboxes out.
        // When the tank has too few trees for the walls, it gets them first.
        let needsWalls = !attack.wallsPlanned && attack.spot == nil && gameState.builderstate != 0
            && !skipsWallsOnOpenLane(to: pill, gameState: gameState)
            && !opensWithoutWalls(attack, pill: pill)
            && (attack.wantsWalls || wantsWallTake(pill: pill, gameState: gameState, ignoringTrees: true)
                || attackSpot(for: pill, near: tankTile).map { hasSlowWayOut(from: $0.tile, pill: pill) } ?? true)
        let needsWallTrees = needsWalls && requiresWallTrees(for: pill)
        if needsWalls, startTreeTripForTake(toward: pill.pos, goesFar: needsWallTrees, gameState: gameState,
                                            tankTile: tankTile) {
            return
        }
        if needsWallTrees, gameState.tanktrees < Int32(2 * wallTakeWalls), gameState.builderstate == 1 {
            NSLog("[Brain] Pillbox %d waits: %d trees are too few for walls, and its owner defends it", pill.number,
                  gameState.tanktrees)
            pillMemory.retryAfter[pill.pos] = tickCount + treeTripRetrySteps
            pillAttack = nil
            route.path = nil
            state = .scanning
            return
        }
        if needsWalls, hasTrees(Int32(2 * wallTakeWalls), for: .takeWalls, gameState: gameState) {
            attack.wallsPlanned = true
            // A lane take needs a carried pillbox for space #3: with two
            // walls alone it costs more armour than the other wall takes.
            let lane = TakeParameters.active.laneTake > 0 && gameState.tankpillcount > 0
            // A friendly pillbox next to the target, such as a blocker from
            // an earlier pickup, is a wall already: the plan fires from
            // behind it, from any side, and may clear a forest spot.
            let blocker = TakeParameters.active.useBlockers > 0
                ? world.pills.first { $0.ownership == .friendly && $0.pos.floatDistance(to: pill.pos) <= 1.5 } : nil
            let blockerTake = blocker.flatMap {
                world.wallTake(at: pill, near: tankTile, minDistance: pillSpotMinDistance, maxDistance: pillSpotMaxDistance,
                               wallCount: wallCount(for: pill), allRound: true, through: $0.pos)
            }
            if let blocker, blockerTake != nil {
                NSLog("[Brain] Walls for pillbox %d from behind the friendly pillbox at (%d, %d)", pill.number,
                      blocker.pos.x, blocker.pos.y)
            }
            attack.take = blockerTake ?? (lane ? world.laneWallTake(at: pill, near: tankTile) : nil)
                ?? world.wallTake(at: pill, near: tankTile, minDistance: pillSpotMinDistance,
                                  maxDistance: pillSpotMaxDistance, wallCount: wallCount(for: pill))
                // Without a plan on the near side, a spot on any side of the
                // pillbox: the path there goes round its range.
                ?? (TakeParameters.active.wallSpotsFallback > 0
                    ? world.wallTake(at: pill, near: tankTile, minDistance: pillSpotMinDistance,
                                     maxDistance: pillSpotMaxDistance, wallCount: wallCount(for: pill), allRound: true)
                    : nil)
            // A causeway over water costs more trees than the walls alone:
            // the tank gets them first, and plans again.
            // A plan that needs more trees than the tank holds is built in
            // stages: the tank fills up, and gets more when it runs out.
            if let take = attack.take, Int32(min(treesToBuild(take), kMaxTrees)) > gameState.tanktrees,
               startTreeTrip(needed: Int32(min(treesToBuild(take), kMaxTrees)), resumesPillAttack: true, gameState: gameState, tankTile: tankTile) {
                NSLog("[Brain] Trees for a causeway of %d tiles to the walls of pillbox %d", take.causeway.count, pill.number)
                attack.wallsPlanned = false
                attack.take = nil
                return
            }
        }
        if attack.take == nil, attack.spot == nil {
            // The reason for an attack without walls, for studies.
            let reason = gameState.builderstate == 0 ? "the builder is dead"
                : attack.wallsPlanned && needsWalls ? "the planner found no walls"
                : attack.wallsPlanned ? "walls were planned before"
                : !needsWalls ? "walls are not needed"
                : tickCount < treeSupply.tripBlockedUntil ? "too few trees, a trip failed lately"
                : !world.pillsThreatening(tankTile).isEmpty ? "too few trees, in range of a pillbox"
                : gameState.builderstate != 1 ? "too few trees, the builder is out"
                : "too few trees, no forest in reach"
            NSLog("[Brain] No walls for pillbox %d: %@", pill.number, reason)
        }
        if let take = attack.take, attack.spot == nil {
            NSLog("[Brain] Walls for pillbox %d%@: %d, and %d against other pillboxes, firing from (%d, %d)",
                  pill.number, take.lane ? " (lane)" : "", take.walls.count, take.coverWalls.count, take.spot.x, take.spot.y)
            attack.spot = take.spot
            attack.wallsPlanTick = tickCount
            attack.phase = .buildingWalls(startTick: tickCount)
            route.path = nil
            route.replanCounter = replanInterval
            return
        }

        // The walls can fall before the tank fires, when the pillbox is hot.
        if TakeParameters.active.dodgeExit > 0, inPillRange, let take = attack.take, attack.spot != nil,
           wallsAreSpent(take, pill: pill) {
            endPillSortie(&attack, pill: pill, dist: dist, reason: "the walls fell before the tank fired",
                          gameState: gameState, tankTile: tankTile)
            return
        }

        // Drive to a firing spot.
        attack.phase = .approaching
        if let take = attack.take {
            setGunRange(distance(take.spot.vec2f, pill.pos.vec2f) + 0.5, cmd: cmd, gameState: gameState)
        }
        if attack.spot == nil || route.replanCounter >= replanInterval || route.path == nil {
            // Without a new spot, the last spot of an attack on the pillbox
            // that fired at it stays: walls or cover can change the ring.
            let found = attack.take.map { CoveredSpot(tile: $0.spot, coverShells: 0) } ?? attackSpot(for: pill, near: tankTile)
                ?? pillMemory.lastFiringSpots[pill.number].map { CoveredSpot(tile: $0, coverShells: 0) }
            guard let spot = found?.tile else {
                NSLog("[Brain] Pillbox %d: %@", pill.number,
                      world.spotRingReport(at: pill, minDistance: pillSpotMinDistance, maxDistance: pillSpotMaxDistance).description)
                abandonPillAttack(pill, reason: gameState.tanktrees < 2 ? "no firing spot, and no trees for walls" : "no firing spot")
                return
            }
            guard planPathToTarget(from: tankTile, to: spot, breakWalls: true) else {
                abandonPillAttack(pill, reason: "no path to the firing spot at (\(spot.x), \(spot.y))")
                return
            }
            if attack.spot == nil, let found = found {
                NSLog("[Brain] Spot for pillbox %d at (%d, %d): %@", pill.number, spot.x, spot.y,
                      attack.take != nil ? "behind walls" : (found.coverShells == 0 ? "plain" : "through cover of \(found.coverShells) shells"))
            }
            attack.spot = spot
            pillMemory.lastFiringSpots[pill.number] = spot
            // One more shell than the plan gives, for the difference between
            // the tile centre and the place where the tank stands.
            attack.coverLimit = (found?.coverShells ?? 0) > 0 ? found!.coverShells + 1 : 0
        }
        if let spot = attack.spot, paveSpot(spot, pill: pill, cmd: cmd, gameState: gameState, tankTile: tankTile) {
            return
        }
        if let path = route.path, !path.isEmpty {
            followPathBreakingWalls(path, cmd: cmd, gameState: gameState, tolerance: SteeringController.exactPath)
        } else {
            cmd.decelerate = true
        }
    }

    /// Lays road on a firing spot on slow ground before the tank goes in:
    /// on swamp or rubble the tank turns and drives slowly under fire. The
    /// tank waits out of the range of `pill` until the road is down. With
    /// `roadBehind`, the slow and river tiles behind the spot get road too.
    /// Returns
    /// true when the tank waits.
    func paveSpot(_ spot: TilePos, pill: PillInfo, cmd: GSRobotCommandState, gameState: GSRobotGameState,
                  tankTile: TilePos) -> Bool {
        guard TakeParameters.active.paveSpots > 0,
              tankTile.floatDistance(to: pill.pos) > WorldModel.pillRange + 0.5 else { return false }
        // With `roadBehind`, the slow and river tiles behind the spot get
        // road too, so that the tank backs away fast and does not drown.
        let behind = (TakeParameters.active.roadBehind > 0
            ? world.tilesBehindSpot(spot, awayFrom: pill.pos).filter { world.isSlowRoadSite($0) || world.tile(at: $0) == .riverTile }
            : []) + world.retreatTiles(from: spot, awayFrom: pill.pos)
        // With `paveLane`, the slow and river tiles of the path in the range
        // of the pillbox get road too: the tank drives them in and out.
        let lane = TakeParameters.active.paveLane > 0
            ? (route.path?.waypoints ?? []).filter { $0 != spot && $0.floatDistance(to: pill.pos) <= WorldModel.pillRange + 1 }
            : []
        let spotTiles = (Array(Set(behind)) + [spot]).filter { tile in
            let forest = TakeParameters.active.forestSpots > 0 && tile == spot && world.isForestTile(at: tile)
            let river = TakeParameters.active.riverSpots > 0 && world.tile(at: tile) == .riverTile
            return (world.isSlowRoadSite(tile) || forest || river) && tankTile.floatDistance(to: tile) <= builderReach
        }
        let laneTiles = lane.filter { tile in
            (world.isSlowRoadSite(tile) || world.tile(at: tile) == .riverTile) && !spotTiles.contains(tile)
                && tankTile.floatDistance(to: tile) <= laneRoadReach
        }
        let tiles = (spotTiles + laneTiles).filter { !groundWork.failedRoads.contains($0) }
            .sorted { $0.floatDistance(to: tankTile) < $1.floatDistance(to: tankTile) }
        if gameState.builderstate == 2,
           tiles.contains(where: { gameState.buildertargetx == Int32($0.x) && gameState.buildertargety == Int32($0.y) }) {
            cmd.decelerate = true
            return true
        }
        guard gameState.builderstate == 1, cmd.buildercommand == .BUILDERNILL,
              let target = tiles.first(where: { world.builderCanWalk(from: gameState.tankposition, to: $0) }) else { return false }
        let forest = target == spot && world.isForestTile(at: target)
        guard forest || hasTrees(2, for: .laneRoad, gameState: gameState) else { return false }
        NSLog("[Brain] Builder: %@ %@ (%d, %d) for pillbox %d", forest ? "trees" : "road",
              target == spot ? "on the firing spot" : behind.contains(target) ? "behind the firing spot" : "on the way in",
              target.x, target.y, pill.number)
        pillMemory.laneRoadTries[target, default: 0] += 1
        if pillMemory.laneRoadTries[target, default: 0] >= laneRoadMaxTries { groundWork.failedRoads.insert(target) }
        builderJob = .road(tile: target, before: world.tile(at: target))
        cmd.buildercommand = forest ? .BUILDERTREE : .BUILDERROAD
        cmd.builderx = Int32(target.x)
        cmd.buildery = Int32(target.y)
        cmd.decelerate = true
        return true
    }

    /// The distance from the tank within which the builder lays road on the
    /// path into the range of a pillbox, in tiles.
    var laneRoadReach: Float { 14 }

    /// The steps without an enemy tank within sight after which the brain
    /// starts the pillbox work that takes a long time away from the bases:
    /// 2 minutes. A tank that comes back from such a sortie with 10 to 20
    /// armour is easy prey for an enemy tank, and in duels the sorties lost
    /// bases when an enemy tank was near.
    var pillWorkQuietSteps: Int { 6000 }

    /// True when no enemy tank came within sight for the last
    /// `pillWorkQuietSteps` steps, or when the game has no opponents.
    var enemiesAreFar: Bool {
        guard let since = threatWatch.stepsSinceEnemy(at: tickCount) else { return true }
        return since >= pillWorkQuietSteps
    }

    /// The steps for which the brain keeps the way to attack a pillbox.
    var attackWayCacheSteps: Int { 150 }

    /// Returns the cheapest way to get a firing spot for `pill`, or nil when
    /// there is none: a plain spot, a spot behind cover that the shells clear,
    /// or a spot behind walls that the builder builds. The brain keeps the
    /// answer for `attackWayCacheSteps` steps.
    func attackWay(for pill: PillInfo, near tankTile: TilePos, gameState: GSRobotGameState) -> PillAttackWay? {
        if let cached = pillMemory.attackWays[pill.number], tickCount - cached.tick < attackWayCacheSteps {
            return cached.way
        }
        let way: PillAttackWay?
        if let spot = attackSpot(for: pill, near: tankTile) {
            way = spot.coverShells == 0 ? .plain : .throughCover(shells: spot.coverShells)
        } else if enemiesAreFar, gameState.builderstate != 0,
                  let take = world.wallTake(at: pill, near: tankTile, minDistance: pillSpotMinDistance,
                                            maxDistance: pillSpotMaxDistance, wallCount: wallTakeWalls) {
            way = .behindWalls(trees: world.treesLeft(for: take))
        } else {
            way = nil
        }
        pillMemory.attackWays[pill.number] = (tickCount, way)
        return way
    }

    /// Returns the live hostile pillbox to attack first for the safety of the
    /// friendly bases, or nil when none covers a friendly base or the tank is
    /// not ready to fight it. A pillbox of any owner, neutral included, covers
    /// a base when it is within its range. A pillbox that covers a base fires
    /// at the tank each time that it refuels there, and at each tank of the
    /// player that drives to the base. When no way gets a firing spot for it,
    /// the pillboxes that cover its firing tiles come first.
    func guardPillTarget(tankTile: TilePos, gameState: GSRobotGameState) -> PillInfo? {
        var guards: [PillInfo] = []
        for base in world.friendlyBases {
            for pill in world.pillsInRange(base.pos) where !guards.contains(where: { $0.number == pill.number }) {
                guards.append(pill)
            }
        }
        guard !guards.isEmpty else { return nil }
        guard enemiesAreFar else { return nil }
        var wanted = Set(guards.map(\.number))
        for pill in guards {
            if attackWay(for: pill, near: tankTile, gameState: gameState) == nil {
                for other in world.pillsCoveringRing(of: pill, minDistance: pillSpotMinDistance,
                                                     maxDistance: pillSpotMaxDistance) {
                    wanted.insert(other.number)
                }
            }
        }
        return pickTargetPill(tankTile: tankTile, gameState: gameState, includeLive: true, relaxed: true) {
            wanted.contains($0.number)
        }
    }

    /// Returns true when the tank can take another pillbox that is more than
    /// `TakeParameters.guardLead` tiles nearer than `pill`. The drive across
    /// the map to a pillbox costs more than the pillbox next door.
    func hasMuchNearerPill(than pill: PillInfo, tankTile: TilePos, gameState: GSRobotGameState) -> Bool {
        let lead = TakeParameters.active.guardLead
        guard lead >= 0, let other = pickTargetPill(tankTile: tankTile, gameState: gameState, includeLive: true) else { return false }
        return other.pos.floatDistance(to: tankTile) + lead < pill.pos.floatDistance(to: tankTile)
    }

    /// The most tank shells of cover on the line of fire that the brain
    /// accepts at a firing spot.
    var pillCoverShellsLimit: Int { 6 }

    /// The most tank shells of cover on the line of fire when the tank has
    /// nothing else to do. Three walls take 15 shells, and a pillbox 15 more,
    /// so one load of 40 shells is enough. The walls that fell stay down for
    /// the next sortie.
    var pillHeavyCoverShellsLimit: Int { Int(TakeParameters.active.heavyCoverShells) }

    /// Returns the tile from which the tank shoots `pill`: a plain firing
    /// spot, or when there is none, a tile where the forest and the walls on
    /// the line of fire take at most `pillCoverShellsLimit` shells, or
    /// `pillHeavyCoverShellsLimit` for a pillbox of `pillMemory.heavyCover`. The
    /// shells of the tank and of the pillbox clear that cover.
    func attackSpot(for pill: PillInfo, near tankTile: TilePos) -> CoveredSpot? {
        // A spot with a fast way out and a safe retreat comes first, then a
        // spot with a fast way out, then a spot on fast ground.
        if let plain = (TakeParameters.active.safeRetreats > 0
                ? world.firingSpot(at: pill, near: tankTile, minDistance: pillSpotMinDistance, maxDistance: pillSpotMaxDistance,
                                   accepts: { !self.hasSlowWayOut(from: $0, pill: pill) && self.hasSafeRetreat(from: $0, pill: pill) })
                : nil)
            ?? world.firingSpot(at: pill, near: tankTile, minDistance: pillSpotMinDistance,
                                        maxDistance: pillSpotMaxDistance, accepts: { !self.hasSlowWayOut(from: $0, pill: pill) })
            ?? world.firingSpot(at: pill, near: tankTile, minDistance: pillSpotMinDistance, maxDistance: pillSpotMaxDistance,
                                accepts: { self.world.tankSpeed(on: $0) >= kGrassMaxSpeed })
            ?? world.firingSpot(at: pill, near: tankTile, minDistance: pillSpotMinDistance, maxDistance: pillSpotMaxDistance) {
            return CoveredSpot(tile: plain, coverShells: 0)
        }
        guard enemiesAreFar else { return nil }
        return world.coveredFiringSpot(at: pill, near: tankTile, minDistance: pillSpotMinDistance,
                                       maxDistance: pillSpotMaxDistance,
                                       maxCoverShells: pillMemory.heavyCover.contains(pill.number) ? pillHeavyCoverShellsLimit : pillCoverShellsLimit)
    }

    /// Returns a live hostile pillbox to shoot through heavy cover, or nil
    /// when there is none. Use this when the tank has no other goal: it adds
    /// each pillbox that the tank had no way to shoot to `pillMemory.heavyCover`.
    func heavyCoverPillTarget(tankTile: TilePos, gameState: GSRobotGameState) -> PillInfo? {
        guard pillHeavyCoverShellsLimit > pillCoverShellsLimit, enemiesAreFar else { return nil }
        let closed = world.pills.filter {
            $0.ownership == .hostile && $0.armorLevel > 0 && !pillMemory.heavyCover.contains($0.number)
                && attackWay(for: $0, near: tankTile, gameState: gameState) == nil
        }
        guard !closed.isEmpty else { return nil }
        for pill in closed {
            pillMemory.heavyCover.insert(pill.number)
            pillMemory.attackWays[pill.number] = nil
        }
        return pickTargetPill(tankTile: tankTile, gameState: gameState, includeLive: true)
    }

    /// The least armour with which the tank stays near a pillbox for another
    /// sortie behind walls.
    var pillRetryArmour: Int { 20 }
    /// The fire interval at which a sortie behind walls stops waiting for
    /// the pillbox to cool: a cooler pillbox gives few more hits.
    var pillRetryCalmInterval: Float { 50 }
    /// The most steps that the tank waits behind built walls for the
    /// pillbox to cool.
    var pillCoolingTimeout: Int { 3500 }

    /// Returns the hits that one sortie behind `walls` walls in the line of
    /// fire gives on a pillbox that fires once in `interval` ticks, when the
    /// tank leaves as the last wall falls. The walls stop 5 shells each, and
    /// each hit halves the interval, so a hot pillbox gives few hits.
    func walledSortieHits(interval: Float, walls: Int) -> Int {
        // From a model of a sortie: hits for the intervals 6, 12, 25, 50, 100.
        let intervals: [Float] = [6, 12, 25, 50, 100]
        let table: [[Float]] = [[2, 5, 7, 8, 9], [4, 7, 9, 10, 11], [7, 9, 11, 12, 14]]
        let row = table[max(0, min(table.count - 1, walls - 1))]
        let i = intervals.lastIndex { $0 <= interval } ?? 0
        if i >= intervals.count - 1 { return Int(row[row.count - 1]) }
        let f = (interval - intervals[i]) / (intervals[i + 1] - intervals[i])
        return Int(row[i] + f * (row[i + 1] - row[i]))
    }

    /// Returns true when a shell that `pill` fired is in flight: a shell
    /// within the reach of its shells that flies away from the pillbox.
    func pillShellsInFlight(from pill: PillInfo, gameState: GSRobotGameState) -> Bool {
        guard gameState.shellscount > 0 else { return false }
        let shells = gameState.shells
        let centre = pill.pos.vec2f
        for i in 0..<Int(gameState.shellscount) {
            let shell = shells[i]
            let d = distance(shell.position, centre)
            guard d > 0.3, d <= pillShellReach + 0.5 else { continue }
            if abs(normalizeAngle(shell.direction - angleTo(from: centre, to: shell.position))) < 0.3 {
                return true
            }
        }
        return false
    }

    /// Returns true when the walls of `take` stop few enough shells that the
    /// tank leaves now (`TakeParameters.exitAtWalls`), and the pillbox has
    /// more armour than a few more hits take.
    func wallsAreSpent(_ take: WallTake, pill: PillInfo) -> Bool {
        let rule = TakeParameters.active.exitAtWalls
        guard rule > 0, pill.armorLevel > 3 || TakeParameters.active.dodgeExit > 0 else { return false }
        let standing = take.walls.filter { world.isShellBlock(at: $0) }
        if standing.isEmpty { return true }
        return rule < 2 && standing.count == 1 && world.tile(at: standing[0]) != .wallTile
            && !world.pills.contains { $0.pos == standing[0] }
    }

    /// Returns the side of the turn out of the range of `pill`: +1 for a
    /// turn to the left of the line from the pillbox to the tank, -1 for the
    /// right. The tank turns through a half circle, so the brain picks the
    /// side where the tank can drive further across the line.
    func dodgeSide(from pill: PillInfo, gameState: GSRobotGameState) -> Float {
        let away = angleTo(from: pill.pos.vec2f, to: gameState.tankposition)
        func room(_ side: Float) -> Int {
            let heading = away + side * Float.pi / 2
            var tiles = 0
            for step in 1...4 {
                let p = Vec2f(x: gameState.tankposition.x + cosf(heading) * Float(step),
                               y: gameState.tankposition.y - sinf(heading) * Float(step))
                guard world.tankSpeed(on: tilePosFromVec2f(p)) > 0 else { break }
                tiles += 1
            }
            return tiles
        }
        return room(1) >= room(-1) ? 1 : -1
    }

    /// Turns the tank away from `pill` while it accelerates. A pillbox aims
    /// where a tank at its present velocity will be, so the shells miss a
    /// tank that turns and speeds up. A tank that drives straight away at
    /// full speed leaves the reach of the shells before they catch it.
    /// `cease` gives the side and the angle of the way out from the line
    /// from the pillbox to the tank, and keeps the heading that the tank
    /// takes. Set its side first.
    func dodgeOut(from pill: PillInfo, cease: inout PillAttack.Cease,
                  cmd: GSRobotCommandState, gameState: GSRobotGameState) {
        let away = angleTo(from: pill.pos.vec2f, to: gameState.tankposition)
        let side = cease.side
        let base = cease.dodgeAngle
        // The nearest heading to the way out along which the tank can drive
        // 3 tiles on land: deep water or a wall ahead turns the way out.
        // Slow ground, such as swamp, counts only with `fastWayOut` off: a
        // slow tank stays long in the fire.
        let fastOnly = TakeParameters.active.fastWayOut > 0
        func clearance(_ heading: Float) -> Int {
            var steps = 0
            for step in 1...6 {
                let reach = Float(step) * 0.5
                let p = Vec2f(x: gameState.tankposition.x + cosf(heading) * reach,
                              y: gameState.tankposition.y - sinf(heading) * reach)
                let tile = tilePosFromVec2f(p)
                guard world.tankSpeed(on: tile) > 0, !world.isWaterTile(at: tile) else { break }
                if fastOnly, tile != tilePosFromVec2f(gameState.tankposition),
                   world.tankSpeed(on: tile) < kGrassMaxSpeed { break }
                steps += 1
            }
            return steps
        }
        var target = away + side * base * Float.pi / 180
        var bestClearance = -1
        var offsets = [base, -base, base + 20, -base - 20, base + 40, -base - 40, base + 60, base + 80, base + 100]
        // On a lane of road, the tank leaves straight along it.
        if world.tile(at: tilePosFromVec2f(gameState.tankposition)) == .roadTile {
            offsets.insert(0, at: 0)
        }
        if TakeParameters.active.keepWayOut > 0, let held = cease.heading, clearance(held) >= 2 {
            target = held
        } else {
            for offset in offsets {
                let heading = away + side * offset * Float.pi / 180
                let c = clearance(heading)
                if c == 6 { target = heading; break }
                if c > bestClearance { bestClearance = c; target = heading }
            }
            cease.heading = target
        }
        let diff = normalizeAngle(target - gameState.tankangle)
        if diff > 0.05 {
            cmd.left = true
        } else if diff < -0.05 {
            cmd.right = true
        }
        cmd.accelerate = true
    }

    /// The reason of a sortie that ends after a burst.
    var burstReason: String { "burst" }

    /// Ends the fire on `pill`. Near the edge of the pillbox's range, the tank
    /// stands still and a few hits push it out of range. Farther in, the hits
    /// cost too much, so the tank drives out of range.
    func endPillSortie(_ attack: inout PillAttack, pill: PillInfo, dist: Float, reason: String,
                       gameState: GSRobotGameState, tankTile: TilePos) {
        NSLog("[Brain] Sortie on pillbox %d ends (%@): the tank has %d armour and %d shells, the pillbox %d armour at %.1f tiles",
              pill.number, reason, gameState.tankarmor, gameState.tankshells, pill.armorLevel, dist)
        attack.endedWithBurst = reason == burstReason
        if WorldModel.pillRange - dist <= pillCeaseMaxDepth {
            var cease = PillAttack.Cease(tick: gameState.tick, distance: dist, armour: gameState.tankarmor)
            if reason == burstReason {
                // After a burst the tank turns less far: a sharper turn
                // keeps it longer in the fire of the angry pillbox.
                cease.dodgeAngle = TakeParameters.active.burstDodgeAngle
            }
            attack.phase = .ceasing(cease)
        } else if let safe = world.nearestSafeTile(from: tankTile) {
            NSLog("[Brain] Too deep in the range of pillbox %d — escaping", pill.number)
            attack.phase = .approaching
            escapeTarget = safe
            planPathToTarget(from: tankTile, to: safe)
            state = .escaping
        } else {
            attack.phase = .ceasing(PillAttack.Cease(tick: gameState.tick, distance: dist, armour: gameState.tankarmor))
        }
    }

    /// Returns true when a sortie without walls ends after a burst: the
    /// shells in flight can kill the pillbox, or the tank took its hits or is
    /// down to `burstMinArmour`, or a shell will hit it. When a few more shells can kill the pillbox, the
    /// tank stays and fires them (`TakeParameters.burstFinishShells`).
    func burstIsOver(_ attack: PillAttack, pill: PillInfo, dist: Float, gameState: GSRobotGameState) -> Bool {
        let params = TakeParameters.active
        guard params.burstHits > 0, Int(pill.armorLevel) < attack.firingPillArmour,
              WorldModel.pillRange - dist <= pillCeaseMaxDepth else { return false }
        if params.burstFinishShells > 0 {
            let shellsToKill = attack.firingPillArmour - Int(attack.firingShells - gameState.tankshells)
            if shellsToKill <= 0 { return true }
            if shellsToKill <= Int(params.burstFinishShells) { return false }
        }
        return gameState.tankarmor <= attack.firingArmour - Int32(5 * params.burstHits)
            || (params.burstMinArmour > 0 && Float(gameState.tankarmor) <= params.burstMinArmour)
            || (params.burstEarlyExit > 0 && dodger.hitIsComing(gameState: gameState, current: .brake))
    }

    /// The most steps that the tank waits for a pillbox to cool after a
    /// burst.
    var burstCoolingTimeout: Int { 3500 }

    /// Returns true when the tank waits near the pillbox for another burst and
    /// does not refuel: it has the armour and the shells for one.
    /// Returns true when the first sortie on `pill` fires without walls, as
    /// the Hardliner take does: `hardlinerFirst` is on, the pillbox is
    /// undamaged, the attack has not gone back in yet, and no enemy tank is
    /// within `hardlinerEnemyDistance` tiles. The walls come after the first
    /// sortie, while the pillbox cools (see `canWallWhileCooling`).
    func opensWithoutWalls(_ attack: PillAttack, pill: PillInfo) -> Bool {
        guard TakeParameters.active.hardlinerFirst > 0, attack.returns == 0, attack.take == nil,
              pill.armorLevel >= 15, pill.owner < 0 else { return false }
        return !world.enemyTanks.contains {
            tilePosFromVec2f($0.position).floatDistance(to: pill.pos) <= hardlinerEnemyDistance
        }
    }

    /// The distance in tiles from a pillbox within which an enemy tank stops
    /// a first sortie without walls.
    var hardlinerEnemyDistance: Float { 25 }

    /// Returns true when, after a sortie without walls on `pill`, the builder
    /// can build walls for the next sortie while the pillbox cools:
    /// `coolWalls` is on, the tank has a builder, trees for a wall, more
    /// than twice the low shell count, and at least `coolWallArmour` armour,
    /// and the pillbox is still alive.
    func canWallWhileCooling(pill: PillInfo, gameState: GSRobotGameState) -> Bool {
        let params = TakeParameters.active
        return params.coolWalls > 0 && pill.armorLevel > 0 && gameState.builderstate != 0
            && gameState.tanktrees >= 2 && Float(gameState.tankarmor) >= params.coolWallArmour
            && gameState.tankshells > 2 * Int32(kLowShellsThreshold)
    }

    func canReturnAfterBurst(gameState: GSRobotGameState) -> Bool {
        let armour = TakeParameters.active.burstRetryArmour
        return armour > 0 && Float(gameState.tankarmor) >= armour && gameState.tankshells > 2 * Int32(kLowShellsThreshold)
    }

    /// The most times that the tank goes back in to finish a weak pillbox
    /// before it refuels.
    var finishReturnsLimit: Int { 3 }

    /// Returns the hits that the tank takes while it kills a pillbox of
    /// `armour` that fires each `interval` ticks when the tank comes in range.
    /// Each hit on the pillbox halves its interval.
    func hitsToFinish(armour: Int, interval: Float) -> Float {
        var hits = finishAimTicks / interval
        var current = interval
        for _ in 1..<max(armour, 1) {
            current = max(current / 2, PillHeatTracker.hottestInterval)
            hits += finishReloadTicks / current
        }
        return hits
    }
    /// The ticks from the range of a pillbox to the first hit on it: the
    /// tank stops and aims, and the shell flies.
    var finishAimTicks: Float { 80 }
    /// The ticks between two shells of the tank.
    var finishReloadTicks: Float { 13 }

    /// Returns true when the armour of the tank covers the hits of the kill of
    /// `pill`, if the pillbox fires each `interval` ticks at the start.
    /// Another tank can take a weak pillbox with a few shells, so the tank
    /// spends its armour on the kill and refuels afterwards.
    func canFinish(_ pill: PillInfo, interval: Float, gameState: GSRobotGameState) -> Bool {
        let params = TakeParameters.active
        guard params.finishWeakPills > 0, pill.armorLevel > 0,
              Int(gameState.tankshells) > Int(pill.armorLevel) else { return false }
        return 5 * hitsToFinish(armour: Int(pill.armorLevel), interval: interval) + params.finishReserve
            <= Float(gameState.tankarmor)
    }

    /// True when the tank is on an attack that finishes a weak pillbox. It
    /// then does not break off to refuel.
    var finishesWeakPill: Bool {
        guard state == .attackingPill, let attack = pillAttack else { return false }
        return attack.finishing
    }

    /// Stands still out of the range of `pill` until it is cool enough for
    /// the next burst, and then starts the way back in. A tank that lost
    /// more armour, or that another pillbox fires at, ends the attack.
    func waitForCooling(_ attack: inout PillAttack, pill: PillInfo, startTick: Int, dist: Float, otherPillFires: Bool,
                        cmd: GSRobotCommandState, gameState: GSRobotGameState) {
        cmd.decelerate = true
        let finishes = canFinish(pill, interval: PillHeatTracker.calmInterval, gameState: gameState)
        guard !otherPillFires, canReturnAfterBurst(gameState: gameState) || finishes else {
            attack.finishing = false
            attack.phase = .approaching
            state = .scanning
            return
        }
        if dist <= WorldModel.pillRange {
            attack.phase = .ceasing(PillAttack.Cease(tick: gameState.tick, distance: dist, armour: gameState.tankarmor))
            return
        }
        let interval = pillHeat.fireInterval(of: pill.number)
        if canFinish(pill, interval: interval, gameState: gameState) {
            attack.finishing = true
        } else if finishes {
            // The pillbox is weak enough to finish: wait until it is cool
            // enough for the kill.
            attack.finishing = true
            guard interval >= TakeParameters.active.finishCoolInterval || tickCount - startTick > burstCoolingTimeout else { return }
        } else {
            attack.finishing = false
            guard interval >= TakeParameters.active.burstRetryInterval
                    || tickCount - startTick > burstCoolingTimeout else { return }
        }
        // The builder comes back before the tank goes in, for a while: a
        // builder can be stuck, and a dead one takes long to come back.
        if gameState.builderstate == 2, tickCount - startTick <= builderReturnWait { return }
        NSLog("[Brain] Back in for another burst on pillbox %d: the tank has %d armour, the pillbox %d",
              pill.number, gameState.tankarmor, pill.armorLevel)
        attack.returns += 1
        if attack.take != nil || attack.wallsPlanned {
            // The walls of the last sortie are spent, or the builder did not
            // build them: plan the attack again, walls included.
            attack.take = nil
            attack.spot = nil
            attack.wallsPlanned = false
        }
        attack.endedWithBurst = false
        attack.phase = .approaching
        route.path = nil
        route.replanCounter = replanInterval
    }

    // MARK: - Walls

    /// The walls that the builder builds for one attack. Each wall stops 5
    /// shells and costs 2 trees. One wall next to the pillbox is the most
    /// robust, and a second wall costs another trip of the builder: in 24
    /// games of 30 minutes alone, two walls captured 157 pillboxes and one
    /// wall 174.
    var wallTakeWalls: Int { Int(TakeParameters.active.wallCount) }

    /// Returns the walls to build for an attack on `pill`: `wallTakeWalls`,
    /// or for a damaged pillbox the fewest walls with which one sortie kills
    /// it once it cools to `TakeParameters.fewerWallsInterval`. Each wall
    /// costs the builder a trip, and a cooler pillbox gives more hits.
    func wallCount(for pill: PillInfo) -> Int {
        let params = TakeParameters.active
        guard params.fewerWalls > 0, wallTakeWalls > 1 else { return wallTakeWalls }
        for walls in 1..<wallTakeWalls
        where walledSortieHits(interval: params.fewerWallsInterval, walls: walls) >= pill.armorLevel {
            return walls
        }
        return wallTakeWalls
    }
    /// The steps for which the tank may drive to the staging tile of a plan
    /// with walls before the time for the walls starts.
    var wallDriveTimeout: Int { 1500 }
    /// The steps after which the brain gives up building walls.
    var wallBuildTimeout: Int { 1500 }
    /// Returns the trees that the builder still needs for `take`: 2 for each
    /// road tile that it has not laid and each wall that does not stand.
    func treesToBuild(_ take: WallTake) -> Int {
        world.treesLeft(for: take)
    }

    /// The steps that each road tile of a lane adds to `wallBuildTimeout`.
    var laneRoadTimeout: Int { 600 }

    /// Returns true when the attack on `pill` should use walls: one sortie
    /// without them cannot kill it, and the tank has a builder and the trees
    /// for a wall.
    func wantsWallTake(pill: PillInfo, gameState: GSRobotGameState, ignoringTrees: Bool = false) -> Bool {
        return gameState.builderstate != 0 && (ignoringTrees || gameState.tanktrees >= Int32(2 * wallTakeWalls))
            && (TakeParameters.active.alwaysWalls > 0
                || pill.armorLevel > expectedSortieHits(interval: pillHeat.fireInterval(of: pill.number)))
    }

    /// Returns true when each way out of the range of `pill` from the firing
    /// spot `spot` crosses slow ground or water, and
    /// `TakeParameters.slowExitWalls` is on. The tank leaves straight away
    /// from the pillbox or at up to `burstDodgeAngle` degrees to the side, and
    /// a slow tank stays in the fire of the pillbox.
    /// Returns true when a tank that leaves `spot` straight away from `pill`
    /// can drive on to the nearest friendly base without the range of `pill`
    /// or of another hostile pillbox. A damaged tank refuels after the
    /// sortie, and the shells of a pillbox push it away from the pillbox, so
    /// the retreat starts at the edge of the range on that line. The check
    /// follows the straight line to the base. Returns true when the player
    /// has no friendly base.
    func hasSafeRetreat(from spot: TilePos, pill: PillInfo) -> Bool {
        let away = spot.vec2f - pill.pos.vec2f
        let length = max(sqrtf(away.x * away.x + away.y * away.y), 0.001)
        let out = WorldModel.pillRange + 1 - length
        let exit = Vec2f(x: spot.vec2f.x + away.x / length * max(out, 0), y: spot.vec2f.y + away.y / length * max(out, 0))
        guard let base = world.nearestFriendlyBase(to: tilePosFromVec2f(exit)) else { return true }
        let total = distance(exit, base.pos.vec2f)
        var step: Float = 0
        while step <= total {
            let t = total > 0 ? step / total : 0
            let p = Vec2f(x: exit.x + (base.pos.vec2f.x - exit.x) * t, y: exit.y + (base.pos.vec2f.y - exit.y) * t)
            if distance(p, pill.pos.vec2f) < WorldModel.pillRange || !world.pillsThreatening(tilePosFromVec2f(p)).isEmpty {
                return false
            }
            step += 0.5
        }
        return true
    }

    func hasSlowWayOut(from spot: TilePos, pill: PillInfo) -> Bool {
        guard TakeParameters.active.slowExitWalls > 0 else { return false }
        let away = angleTo(from: pill.pos.vec2f, to: spot.vec2f)
        let dodge = TakeParameters.active.burstDodgeAngle
        func isFast(_ heading: Float) -> Bool {
            var step: Float = 0.5
            while step <= WorldModel.pillRange + 1.5 {
                let p = Vec2f(x: spot.vec2f.x + cosf(heading) * step, y: spot.vec2f.y - sinf(heading) * step)
                if distance(p, pill.pos.vec2f) > WorldModel.pillRange + 1 { return true }
                let tile = tilePosFromVec2f(p)
                if world.isWaterTile(at: tile) || world.tankSpeed(on: tile) < kGrassMaxSpeed { return false }
                step += 0.5
            }
            return true
        }
        return ![0, dodge / 2, -dodge / 2, dodge, -dodge].contains { isFast(away + $0 * Float.pi / 180) }
    }

    /// Returns a cool hostile pillbox within `coolPartnerDistance` tiles of
    /// the tank that the tank can attack while `pill` cools, or nil. A
    /// pillbox in the range of `pill` does not
    /// count, because the tank would fight both.
    func coolPartner(of pill: PillInfo, tankTile: TilePos, gameState: GSRobotGameState) -> PillInfo? {
        guard TakeParameters.active.coolPartners > 0 else { return nil }
        return pickTargetPill(tankTile: tankTile, gameState: gameState, includeLive: true) { other in
            other.number != pill.number && other.armorLevel > 0
                && other.pos.floatDistance(to: tankTile) <= self.coolPartnerDistance
                && other.pos.floatDistance(to: pill.pos) > WorldModel.pillRange + 1
        }
    }

    /// The distance from the tank within which a cool pillbox is attacked
    /// while another one cools.
    var coolPartnerDistance: Float { 14 }

    /// The steps after the start of the wait for a pillbox to cool for which
    /// the tank also waits for its builder: 40 seconds.
    var builderReturnWait: Int { 2000 }

    /// The armour at or below which the pillbox that the tank attacked last
    /// comes first.
    var unfinishedPillArmour: Int { 8 }

    /// The orders for one tile of a wall take after which the brain leaves a
    /// road out or ends the attack.
    var laneRoadMaxTries: Int { 3 }

    /// Waits out of the range of `pill` while the builder builds the walls of
    /// the attack, one at a time. When they stand, or when the builder cannot
    /// build more, the tank drives to its firing spot.
    func buildWalls(_ attack: inout PillAttack, pill: PillInfo, startTick: Int, cmd: GSRobotCommandState,
                    gameState: GSRobotGameState, tankTile: TilePos) {
        guard let take = attack.take else {
            attack.phase = .approaching
            return
        }
        let missingWalls = take.allWalls.filter { !world.isShellBlock(at: $0) }
        // A road that the builder did not build once is left out.
        // A forest firing spot is cleared first: the builder takes its trees.
        let forestSpot = world.isForestTile(at: take.spot) && !groundWork.failedRoads.contains(take.spot) ? [take.spot] : []
        // The lane roads and the causeway go out from the staging tile
        // together: a lane road past the water needs the causeway first.
        let roadsLeft = forestSpot + (take.roads.filter {
                (world.isSlowRoadSite($0) || world.tile(at: $0) == .riverTile) && !groundWork.failedRoads.contains($0) }
            + take.causeway.filter { world.tile(at: $0) == .riverTile && !groundWork.failedRoads.contains($0) })
            .sorted { $0.floatDistance(to: take.staging) < $1.floatDistance(to: take.staging) }
        let missing = roadsLeft + missingWalls
        let built = take.allWalls.count - missingWalls.count
        let outOfTrees = gameState.tanktrees < 2 && gameState.builderstate == 1
        // A sortie behind rebuilt walls waits out of range for the pillbox
        // to cool, so that its walls stop shells for more of the hits that
        // it needs.
        let params = TakeParameters.active
        let interval = pillHeat.fireInterval(of: pill.number)
        let cooling = params.walledRetry > 0 && interval < pillRetryCalmInterval
            && walledSortieHits(interval: interval, walls: take.walls.count) < pill.armorLevel
        let buildTimeout = wallBuildTimeout + laneRoadTimeout * (take.roads.count + take.causeway.count)
        // A builder still out on a wall gets twice the time: the walk can
        // be long, and a tank that leaves it behind attacks without the wall.
        let builderOut = TakeParameters.active.waitForWallBuilder > 0 && gameState.builderstate == 2
        let limit = missing.isEmpty && cooling ? pillCoolingTimeout : buildTimeout * (builderOut ? 2 : 1)
        let timedOut = tickCount - startTick > limit
        // With `bigWallPlans`, a tank out of trees gets more and comes back
        // to build the rest: the walls already built stay.
        if outOfTrees, !missing.isEmpty, !timedOut, TakeParameters.active.bigWallPlans > 0,
           startTreeTrip(needed: Int32(min(treesToBuild(take), kMaxTrees)), resumesPillAttack: true,
                         toward: pill.pos, gameState: gameState, tankTile: tankTile) {
            NSLog("[Brain] Trees for the rest of the walls of pillbox %d: %d of %d built", pill.number, built,
                  take.allWalls.count)
            attack.take = nil
            attack.spot = nil
            attack.wallsPlanned = false
            return
        }
        if (missing.isEmpty && !cooling) || timedOut || outOfTrees {
            NSLog("[Brain] %d of %d walls for pillbox %d", built, take.allWalls.count, pill.number)
            // Without its cover walls, the firing spot is in the range of
            // other pillboxes.
            if take.coverWalls.contains(where: { !world.isWall(at: $0) }) {
                abandonPillAttack(pill)
                return
            }
            if built == 0 {
                attack.take = nil
                attack.spot = nil
                // A tank with the trees plans the walls once more: the
                // builder may have waited for the tank to leave the range.
                if !outOfTrees, attack.wallReplans < 1 {
                    attack.wallReplans += 1
                    attack.wallsPlanned = false
                    NSLog("[Brain] No wall built for pillbox %d in time — planning the walls again", pill.number)
                }
            }
            attack.phase = .approaching
            route.path = nil
            route.replanCounter = replanInterval
            return
        }
        // Wait out of range, on the line from the pillbox through the firing
        // spot. With `nearStaging`, the tank moves up to the out-of-range
        // tile nearest to the next job, so that the builder walks less: a
        // causeway turns river into road as it grows.
        if TakeParameters.active.nearStaging > 0, gameState.builderstate == 1, let next = missing.first,
           let nearer = world.workStagingTile(for: pill.pos, work: next, current: take.staging) {
            NSLog("[Brain] Waiting nearer to the work at (%d, %d) for pillbox %d: (%d, %d)", next.x, next.y, pill.number,
                  nearer.x, nearer.y)
            attack.take?.staging = nearer
            route.path = nil
            route.replanCounter = replanInterval
        }
        let staging = attack.take?.staging ?? take.staging
        // A fast tank brakes in time to stop at the staging tile, which can
        // lie a tile from water.
        let outOfRange = distance(gameState.tankposition, pill.pos.vec2f) >= WorldModel.pillRange + 0.5
        if outOfRange && distance(gameState.tankposition, staging.vec2f) <= stoppingDistance(speed: gameState.tankspeed) + 0.5
            && gameState.tankspeed > 0.3 {
            cmd.decelerate = true
            return
        }
        // On the staging tile but a little in range: the staging tile is out
        // of range from its centre, so the tank moves on along the line from
        // the pillbox, away from it.
        if tankTile == staging && !outOfRange {
            let away = staging.vec2f - pill.pos.vec2f
            let length = max(sqrtf(away.x * away.x + away.y * away.y), 0.001)
            let target = Vec2f(x: staging.vec2f.x + away.x / length, y: staging.vec2f.y + away.y / length)
            applySteeringToCmd(steering.steerToward(target: target, gameState: gameState, stopAtTarget: true), cmd: cmd)
            return
        }
        if tankTile.distance(to: staging) > 1 || !outOfRange {
            // For a lane take, the time for the walls starts when the tank
            // comes near the staging tile: the drive there can be long, as
            // the lane can lie on any side of the pillbox. The drive itself
            // has its own limit.
            if take.lane, tankTile.distance(to: staging) > 3 && tickCount - attack.wallsPlanTick < wallDriveTimeout {
                attack.phase = .buildingWalls(startTick: tickCount)
            }
            if route.replanCounter >= replanInterval || route.path == nil {
                if !planPathToTarget(from: tankTile, to: staging, breakWalls: false) {
                    attack.take = nil
                    attack.spot = nil
                    attack.phase = .approaching
                    return
                }
            }
            if let path = route.path, !path.isEmpty {
                applySteeringToCmd(steering.followPath(path, gameState: gameState, tolerance: SteeringController.exactPath), cmd: cmd)
            }
            return
        }
        cmd.decelerate = true
        // A pillbox fires only at tanks, and the tank waits out of its range,
        // so only an enemy tank endangers the builder. Shells that the
        // pillbox fired before the tank left its range still fly, and they
        // explode at the end of their reach, near the tank: the builder waits
        // for them.
        let shellsLanded = gameState.tick - lastHitTick >= 2 * pillShellFlightTicks
        guard shellsLanded, gameState.builderstate == 1, cmd.buildercommand == .BUILDERNILL, let wall = missing.first,
              !world.enemyTanks.contains(where: { distance($0.position, wall.vec2f) < builderEnemyDistance }) else { return }
        guard take.causeway.contains(wall) || (!take.causeway.isEmpty && take.walls.contains(wall))
                || world.builderCanWalk(from: gameState.tankposition, to: wall) else {
            // The plan checked the walk from the staging tile, and the tank
            // stops up to a tile from it: from the staging tile itself the
            // builder may reach the wall.
            if TakeParameters.active.bridgeToWalls > 0, tankTile != staging,
               world.builderCanWalk(from: staging.vec2f, to: wall) {
                applySteeringToCmd(steering.steerToward(target: staging.vec2f, gameState: gameState, stopAtTarget: true),
                                   cmd: cmd)
                return
            }
            // A bridge from the tile where the tank stands may reach the
            // wall.
            if TakeParameters.active.bridgeToWalls > 0,
               let bridge = world.causewayTiles(from: take.spot, to: wall, staging: tankTile), !bridge.isEmpty,
               bridge.contains(where: { !take.causeway.contains($0) }),
               hasTrees(Int32(2 * (bridge.count + missingWalls.count)), for: .causeway, gameState: gameState) {
                var bridged = take
                bridged.causeway = bridge + take.causeway.filter { !bridge.contains($0) }
                NSLog("[Brain] Bridge of %d tiles to the wall at (%d, %d) for pillbox %d", bridge.count, wall.x, wall.y,
                      pill.number)
                attack.take = bridged
                return
            }
            let bridge = world.causewayTiles(from: take.spot, to: wall, staging: tankTile)
            // Without the trees for the bridge, the tank gets them and comes
            // back to the attack.
            if TakeParameters.active.bridgeToWalls > 0, let bridge, !bridge.isEmpty,
               startTreeTrip(needed: min(Int32(kMaxTrees), Int32(2 * (bridge.count + missingWalls.count))),
                             resumesPillAttack: true, toward: pill.pos, gameState: gameState, tankTile: tankTile) {
                NSLog("[Brain] Trees for a bridge of %d tiles to the wall at (%d, %d)", bridge.count, wall.x, wall.y)
                return
            }
            NSLog("[Brain] The builder cannot reach the wall at (%d, %d): %@", wall.x, wall.y,
                  bridge == nil ? "no bridge" : bridge!.isEmpty ? "no water on the way"
                    : "a bridge of \(bridge!.count) tiles needs more trees")
            if take.coverWalls.contains(where: { !world.isWall(at: $0) }) {
                abandonPillAttack(pill)
                return
            }
            attack.take = built == 0 ? nil : WallTake(spot: take.spot, coverWalls: take.coverWalls,
                                                      walls: take.walls.filter { world.isShellBlock(at: $0) },
                                                      staging: staging)
            if built == 0 { attack.spot = nil }
            attack.phase = .approaching
            return
        }
        // The builder may fail on a tile that the brain sees wrong, such as a
        // hidden mine, or that it cannot reach. After a few tries a road is
        // left out, and a wall ends the walls of the attack.
        pillMemory.laneRoadTries[wall, default: 0] += 1
        let tries = pillMemory.laneRoadTries[wall, default: 0]
        if roadsLeft.first != wall, tries > laneRoadMaxTries {
            // The attack goes on without walls, with bursts.
            pillMemory.laneRoadTries[wall] = nil
            NSLog("[Brain] The builder did not build the wall at (%d, %d) — attacking pillbox %d without walls",
                  wall.x, wall.y, pill.number)
            attack.take = nil
            attack.spot = nil
            attack.wallsPlanned = true
            attack.phase = .approaching
            route.path = nil
            return
        }
        if roadsLeft.first == wall {
            let trees = forestSpot.first == wall
            NSLog("[Brain] Builder: %@ at (%d, %d) for pillbox %d", trees ? "trees" : "road", wall.x, wall.y, pill.number)
            if tries >= laneRoadMaxTries { groundWork.failedRoads.insert(wall) }
            cmd.buildercommand = trees ? .BUILDERTREE : .BUILDERROAD
            cmd.builderx = Int32(wall.x)
            cmd.buildery = Int32(wall.y)
            return
        }
        // A friendly pillbox on the tile, such as a block that the pillbox
        // shot dead in the last sortie, is still the robot's: the builder
        // repairs it, and it stops 15 shells again.
        if !take.coverWalls.contains(wall), gameState.tanktrees >= 1,
           world.pills.contains(where: { $0.pos == wall && $0.ownership == .friendly }) {
            NSLog("[Brain] Builder: repair the block pillbox at (%d, %d) for pillbox %d", wall.x, wall.y, pill.number)
            cmd.buildercommand = .BUILDERPILL
            cmd.builderx = Int32(wall.x)
            cmd.buildery = Int32(wall.y)
            return
        }
        // A carried pillbox stops 15 shells, a wall 5. Cover walls are walls:
        // the line-of-fire check counts only walls.
        // In a lane take the pillbox goes on space #3, as the FAQ advises.
        if !take.coverWalls.contains(wall), !take.lane || wall == take.walls.last,
           gameState.tankpillcount > 0, world.canPlacePill(at: wall),
           hasTrees(pillTrees, for: .blockerPill, gameState: gameState) {
            NSLog("[Brain] Builder: blocker pillbox at (%d, %d) for pillbox %d", wall.x, wall.y, pill.number)
            landings.blockers[wall] = pill.number
            cmd.buildercommand = .BUILDERPILL
        } else {
            NSLog("[Brain] Builder: wall at (%d, %d) for pillbox %d", wall.x, wall.y, pill.number)
            cmd.buildercommand = .BUILDERWALL
        }
        cmd.builderx = Int32(wall.x)
        cmd.buildery = Int32(wall.y)
    }

    /// Turns the gun toward a range of `range` tiles, at most the reach of
    /// the gun, so that the tank can fire as soon as it stands on its spot.
    /// The gun changes its range slowly.
    func setGunRange(_ range: Float, cmd: GSRobotCommandState, gameState: GSRobotGameState) {
        let wanted = min(range, kMaxRange)
        if gameState.gunrange < wanted - 0.25 {
            cmd.gunup = true
        } else if gameState.gunrange > wanted + 0.75 {
            cmd.gundown = true
        }
    }

    /// Turns the tank into the middle of `window`, sets the gun range to
    /// reach the pillbox tile, and fires when the tank points inside the
    /// window.
    func aimThrough(_ window: AimWindow, cmd: GSRobotCommandState, gameState: GSRobotGameState) {
        let diff = normalizeAngle(window.centre - gameState.tankangle)
        let threshold = max(window.halfWidth / 3, 0.004)
        if diff > threshold {
            cmd.left = true
        } else if diff < -threshold {
            cmd.right = true
        }
        // The gun must reach at least past the entry into the pillbox tile,
        // or the tank never fires.
        let wantedRange = min(window.entryDistance + 1.0, kMaxRange)
        if gameState.gunrange < min(max(wantedRange - 0.25, window.entryDistance + 0.2), kMaxRange) {
            cmd.gunup = true
        } else if gameState.gunrange > wantedRange + 0.75 {
            cmd.gundown = true
        }
        cmd.fire = abs(diff) < window.halfWidth - 0.003 && gameState.gunrange >= window.entryDistance + 0.15
    }

    /// The steps for which the brain does not attack a pillbox again after
    /// it found no way to attack it: a minute.
    var pillRetrySteps: Int { 3000 }

    /// Gives up the attack on `pill` for a while, because the tank cannot
    /// reach it or a tile to shoot it from.
    func abandonPillAttack(_ pill: PillInfo, reason: String = "no way to attack it") {
        NSLog("[Brain] Abandoning pillbox %d at (%d, %d): %@", pill.number, pill.pos.x, pill.pos.y, reason)
        route.unreachable[pill.pos] = tickCount
        pillMemory.retryAfter[pill.pos] = tickCount + pillRetrySteps
        pillAttack = nil
        route.path = nil
        state = .scanning
    }

    /// Returns the hostile pillbox to attack, or nil when there is none to
    /// attack now. With `includeLive` false, only dead pillboxes count. A
    /// dead pillbox is the best target, because the tank only
    /// has to drive over it. A live pillbox needs a safe friendly base, where
    /// the tank refuels between attacks, unless a death refuels the tank
    /// (`deathRefuel.isActive`), and it must be cool enough. Each
    /// other pillbox that covers a pillbox makes it much harder, so it counts
    /// as 40 more tiles. A pillbox that the tank can shoot only through cover
    /// or from behind walls costs more, and a pillbox with no way to shoot it
    /// (`attackWay`) does not count. Only the pillboxes for which `isWanted`
    /// returns true count. With `relaxed` true, a pillbox needs no safe
    /// friendly base: the tank takes pillboxes that endanger its own bases,
    /// and those bases are not safe until it does.
    func pickTargetPill(tankTile: TilePos, gameState: GSRobotGameState, includeLive: Bool, relaxed: Bool = false,
                        where isWanted: (PillInfo) -> Bool = { _ in true }) -> PillInfo? {
        route.unreachable = route.unreachable.filter { tickCount - $0.value < unreachableCooldown }
        let hasRefuelBase = world.nearestSafeFriendlyBase(to: tankTile) != nil
        let readyToFight = readyToAttackPills
        let refuelBases = world.friendlyBases.filter {
            !emptyBases.contains($0.number) && world.pillsThreatening($0.pos).isEmpty
        }.count
        let minInterval = refuelBases >= 2 ? pillAttackMinIntervalManyBases : pillAttackMinInterval
        let candidates = world.pills.filter { pill in
            guard pill.ownership == .hostile, route.unreachable[pill.pos] == nil,
                  (pillMemory.retryAfter[pill.pos] ?? 0) <= tickCount, isWanted(pill) else { return false }
            if pill.armorLevel == 0 { return true }
            let interval = pillHeat.fireInterval(of: pill.number)
            // A tank that spawns in a boat in the range of a hot pillbox dies.
            let spawnsNear = interval < PillHeatTracker.calmInterval
                && spawnPoints.contains(where: { $0.floatDistance(to: pill.pos) <= spawnSafetyDistance })
            guard includeLive && (hasRefuelBase || relaxed || deathRefuel.isActive) && readyToFight, !spawnsNear else { return false }
            // A weak pillbox that the tank attacked last waits for it: the
            // attack waits for the pillbox to cool.
            return interval >= minInterval
                || (interval >= pillFinishMinInterval && pill.armorLevel <= expectedSortieHits(interval: interval))
                || (pill.number == pillMemory.lastAttacked && Int(pill.armorLevel) <= unfinishedPillArmour)
        }
        func cost(_ pill: PillInfo) -> Float {
            if pill.armorLevel == 0 {
                return pill.pos.floatDistance(to: tankTile)
            }
            let covering = world.pills.filter { other in
                other.number != pill.number && other.ownership == .hostile && other.armorLevel > 0
                    && other.pos.floatDistance(to: pill.pos) <= WorldModel.pillRange
            }.count
            let weights = TakeParameters.active
            let unfinished: Float = pill.number == pillMemory.lastAttacked && Int(pill.armorLevel) <= unfinishedPillArmour
                ? weights.unfinishedPillTiles : 0
            let owned: Float = pill.owner >= 0 ? weights.enemyPillTiles : 0
            let opens: Float = world.hasOpponents && opensBase(pill) ? weights.opensBaseTiles : 0
            return pill.pos.floatDistance(to: tankTile) + weights.pillArmourTiles * Float(pill.armorLevel)
                + weights.pillCoverTiles * Float(covering) - unfinished - owned
                - opens + repairCost(of: pill)
                // A pillbox that an enemy tank weakened is worth a visit.
                + (pill.armorLevel > agendaWeakArmour ? enemyClaimCost(at: pill.pos, from: tankTile) : 0)
        }
        // The cheapest pillbox that the tank has a way to shoot. A way costs
        // more than a plain spot, and the search for it is slow, so the brain
        // looks for it on the pillboxes in order of their cost, and stops when
        // the next pillbox costs more than the best total so far.
        var best: (pill: PillInfo, total: Float)?
        for pill in candidates.sorted(by: { cost($0) < cost($1) }) {
            let base = cost(pill)
            if let best = best, base >= best.total { break }
            var total = base
            if pill.armorLevel > 0 {
                guard let way = attackWay(for: pill, near: tankTile, gameState: gameState) else { continue }
                total += way.extraCost
                let pathWeight = TakeParameters.active.targetPathWeight
                if pathWeight > 0, best == nil || total < best!.total {
                    let straight = pill.pos.floatDistance(to: tankTile)
                    let path = pathfinder.findPath(from: tankTile, to: pill.pos, breakWalls: true)
                    // Without a path to the pillbox itself, a path to a firing
                    // spot can still exist, so the pillbox counts as far away.
                    total += pathWeight * (path.map { max(0, $0.totalCost / grassPathCost - straight) } ?? noPathDetour)
                }
            }
            if best == nil || total < best!.total {
                best = (pill, total)
            }
        }
        guard let target = best?.pill, target.armorLevel > 0 else { return best?.pill }
        return gatePill(onWayTo: target, from: tankTile, among: candidates, gameState: gameState) ?? target
    }

    /// Returns true when the capture of `pill` opens a friendly base for
    /// refuelling: `pill` is a live neutral pillbox that covers the base.
    func opensBase(_ pill: PillInfo) -> Bool {
        pill.owner < 0 && pill.armorLevel > 0
            && world.friendlyBases.contains { $0.pos.floatDistance(to: pill.pos) <= WorldModel.pillRange }
    }

    /// Returns the tiles that the recent repairs of `pill` by its owner add to
    /// its cost (`TakeParameters.repairedPillTiles`).
    func repairCost(of pill: PillInfo) -> Float {
        let weight = TakeParameters.active.repairedPillTiles
        guard weight > 0 else { return 0 }
        return weight * Float(pillRepairs.recentRepairs(of: pill.number, at: gameTick))
    }

    /// Returns true when the tank attacks the live pillbox `pill` only with
    /// the trees for walls (`TakeParameters.wallTreesRequired`): another
    /// player owns it and can repair it, and half a sortie does not finish it.
    func requiresWallTrees(for pill: PillInfo) -> Bool {
        TakeParameters.active.wallTreesRequired > 0 && pill.owner >= 0 && !deathRefuel.isActive
            && 2 * pill.armorLevel > expectedSortieHits(interval: pillHeat.fireInterval(of: pill.number))
    }

    /// Returns the first live pillbox that the way from `tankTile` to
    /// `target` passes within `TakeParameters.gateDistance` tiles, or nil
    /// when there is none. A road between live pillboxes can be the only way
    /// to a part of the map. The tank takes the pillboxes at the road first,
    /// and then uses the road without fire. Only a pillbox of `candidates`
    /// that the tank has a way to shoot counts.
    func gatePill(onWayTo target: PillInfo, from tankTile: TilePos, among candidates: [PillInfo],
                  gameState: GSRobotGameState) -> PillInfo? {
        let reach = TakeParameters.active.gateDistance
        guard reach > 0, let path = pathfinder.findPath(from: tankTile, to: target.pos, breakWalls: true) else { return nil }
        let gates = candidates.filter { $0.number != target.number && $0.armorLevel > 0 }
        for tile in path.waypoints {
            // Near the target, the tank stops at its firing spot.
            if tile.floatDistance(to: target.pos) <= pillFiringDistance { return nil }
            guard let gate = gates.first(where: { $0.pos.floatDistance(to: tile) <= reach }) else { continue }
            guard attackWay(for: gate, near: tankTile, gameState: gameState) != nil else { return nil }
            NSLog("[Brain] Pillbox %d is on the way to pillbox %d — taking it first", gate.number, target.number)
            return gate
        }
        return nil
    }

    /// The path cost of a tile of grass.
    var grassPathCost: Float { 1.33 }

    /// The detour in tiles that counts for a pillbox to which no path leads.
    var noPathDetour: Float { 100 }

    /// The distance within which the brain picks up a dead pillbox before
    /// anything else.
    var deadPillReach: Float { 15 }
    /// The longest drive, in tiles of grass, for which the tank goes back for
    /// a pillbox that it dropped.
    var droppedPillDrive: Float { 1000 }

    /// The distance in tiles of an enemy tank within which the tank picks up
    /// a dead pillbox at once, without a wall against the pillbox that
    /// covers it.
    var pickupUrgencyDistance: Float { 20 }

    /// Drives the tank onto the dead pillbox `dead` from behind a wall that
    /// stops the shells of the one calm live pillbox that covers it, while
    /// no enemy tank is near. A wall costs a trip of the builder, and it
    /// keeps the live pillbox calm for its own take. Returns false when the
    /// brain does not use a wall: then the tank drives in at once.
    func shieldedPickup(_ attack: inout PillAttack, dead: PillInfo, cmd: GSRobotCommandState,
                        gameState: GSRobotGameState, tankTile: TilePos) -> Bool {
        let covers = world.pillsThreatening(dead.pos)
        guard TakeParameters.active.shieldPickup > 0, covers.count == 1, let cover = covers.first,
              !world.enemyTanks.contains(where: { distance($0.position, dead.pos.vec2f) < pickupUrgencyDistance })
        else { return false }
        if !attack.shieldPlanned {
            attack.shieldPlanned = true
            guard pillHeat.fireInterval(of: cover.number) >= hotPillInterval,
                  gameState.builderstate == 1, let plan = world.shieldedPickup(of: dead.pos, from: cover),
                  hasTrees(2, for: .shieldWall, gameState: gameState) else { return false }
            NSLog("[Brain] Wall at (%d, %d) against pillbox %d for the pickup of pillbox %d",
                  plan.walls[0].x, plan.walls[0].y, cover.number, dead.number)
            attack.take = plan
            attack.wallsPlanTick = tickCount
            attack.phase = .buildingWalls(startTick: tickCount)
            route.path = nil
            route.replanCounter = replanInterval
        }
        guard let take = attack.take, take.spot == dead.pos else { return false }
        if case .buildingWalls(let startTick) = attack.phase {
            buildWalls(&attack, pill: cover, startTick: startTick, cmd: cmd, gameState: gameState, tankTile: tankTile)
            return true
        }
        // The wall stands, or the builder could not build it.
        guard take.walls.allSatisfy({ world.isShellBlock(at: $0) }) else { return false }
        applySteeringToCmd(steering.steerToward(target: dead.pos.vec2f, gameState: gameState), cmd: cmd)
        return true
    }

    /// Returns the nearest dead pillbox within `deadPillReach` of the tank
    /// that the tank can go for (`canPickUp`), or nil when there is none. A
    /// tank that dies drops its pillboxes with 0 armour, and any tank can pick
    /// up a dead pillbox, the friendly ones too. Pillboxes are hard to
    /// capture, so a dead one near the tank comes first.
    func nearDeadPill(tankTile: TilePos) -> PillInfo? {
        let candidates = world.pills.filter { pill in
            // A pillbox that the tank dropped when it died stays the
            // player's until another tank takes it: the tank goes back for it
            // from anywhere.
            pill.armorLevel == 0 && (pill.pos.floatDistance(to: tankTile) <= deadPillReach || pill.ownership == .friendly)
                && route.unreachable[pill.pos] == nil
        }
        return candidates.sorted { $0.pos.floatDistance(to: tankTile) < $1.pos.floatDistance(to: tankTile) }
            .first { canPickUp($0, from: tankTile) }
    }

    /// Returns the dead pillbox that a tank with low armour picks up before it
    /// refuels, or nil when it refuels first. A dead pillbox does not fire,
    /// and the next tank that comes by can take it. A pickup starts when the
    /// pillbox lies within `TakeParameters.pickupReach` tiles and the tank can
    /// go for it (`canPickUp`). A pickup
    /// that has started goes on until the tank has the pillbox. In both cases
    /// the pillbox must be nearer to the tank than to each enemy tank in
    /// sight.
    func pickupBeforeRefuel(gameState: GSRobotGameState, tankTile: TilePos) -> PillInfo? {
        let reach = TakeParameters.active.pickupReach
        guard reach > 0, state == .retreatingToRefuel || shouldRetreat(gameState: gameState),
              !(state == .attackingPill && (pillAttack?.underFire ?? false)) else { return nil }
        func isNearest(_ pill: PillInfo) -> Bool {
            let dist = pill.pos.floatDistance(to: tankTile)
            return !world.enemyTanks.contains { distance($0.position, pill.pos.vec2f) < dist }
        }
        if state == .attackingPill, let started = pillAttack.flatMap({ world.pill(number: $0.pill) }), started.armorLevel == 0 {
            return isNearest(started) ? started : nil
        }
        guard gameState.tankhasboat == 0, let pill = nearDeadPill(tankTile: tankTile), isNearest(pill),
              pill.pos.floatDistance(to: tankTile) <= reach else { return nil }
        return pill
    }

    /// The armour that one hit of a shell takes.
    private var hitArmour: Float { 5 }
    /// The ticks that the tank needs to shoot a wall on its way.
    private var wallOnWayTicks: Float { 150 }
    /// The ticks that an enemy tank needs to shoot down a new pillbox and
    /// pick it up, without its drive there.
    var enemyTakeTicks: Float { 1000 }
    /// The distance in tiles at which an enemy tank out of sight counts.
    var unseenEnemyTiles: Float { 30 }

    /// Returns true when the tank on `tankTile` does well to go for the dead
    /// pillbox `pill` now. The drive must be at most
    /// `TakeParameters.pickupDrive` tiles of grass. The armour of the tank
    /// must cover the hits of the live pillboxes on the way in and out. With
    /// `TakeParameters.riskyPickup`, it is enough that the tank gets there and
    /// can put the pillbox down (`isWorthDeath`). The brain keeps the answer
    /// for `attackWayCacheSteps` steps, while the armour stays the same.
    func canPickUp(_ pill: PillInfo, from tankTile: TilePos) -> Bool {
        if let cached = pillMemory.pickupChecks[pill.number], cached.armour == stocks.armour,
           tickCount - cached.tick < attackWayCacheSteps {
            return cached.canPickUp
        }
        var result = false
        if let trip = pickupTrip(to: pill, from: tankTile),
           trip.ticks <= (pill.ownership == .friendly ? droppedPillDrive : TakeParameters.active.pickupDrive) * RefuelPlanner.ticksPerTile {
            let left = Float(stocks.armour) - hitArmour * trip.hitsIn.rounded(.up)
            result = left > hitArmour * trip.hitsOut.rounded(.up) || (left > 0 && isWorthDeath(at: pill.pos))
        }
        pillMemory.pickupChecks[pill.number] = (tickCount, stocks.armour, result)
        return result
    }

    /// Returns the length of the drive from `tankTile` onto `pill` and the
    /// expected hits on it, or nil when no path leads there. Each live
    /// pillbox that covers a tile of the path fires at its interval.
    private func pickupTrip(to pill: PillInfo, from tankTile: TilePos) -> PickupTrip? {
        guard let path = pathfinder.findPath(from: tankTile, to: pill.pos, breakWalls: stocks.shells >= wallBreakMinShells)
        else { return nil }
        var trip = PickupTrip()
        for tile in path.waypoints {
            let speed = world.tankSpeed(on: tile)
            let ticks = speed > 0 ? Float(kTicksPerSec) / speed : wallOnWayTicks
            let hits = world.pillsThreatening(tile).reduce(Float(0)) { $0 + ticks / pillHeat.fireInterval(of: $1.number) }
            trip.ticks += ticks
            trip.hitsIn += hits
            // The way out is as long as the last part of the way in that a
            // pillbox covers.
            trip.hitsOut = hits > 0 ? trip.hitsOut + hits : 0
        }
        return trip
    }

    /// Returns true when the tank may die to put a dead pillbox at `tile` down
    /// as its own. It has the trees and the builder for it and carries no
    /// other pillbox, which it would lose. A new tank is back before an enemy
    /// tank can shoot the pillbox down and take it, so the answer depends on
    /// the starts of the map (`deathCost`).
    private func isWorthDeath(at tile: TilePos) -> Bool {
        guard TakeParameters.active.riskyPickup > 0, world.hasOpponents, stocks.pills == 0, stocks.trees >= pillTrees,
              builderJob == nil, builderWatch.outSince == nil else { return false }
        let enemyTiles = world.enemyTanks.map { distance($0.position, tile.vec2f) }.min() ?? unseenEnemyTiles
        return deathCost(at: tile) < enemyTakeTicks + enemyTiles * RefuelPlanner.ticksPerTile
    }

    /// Returns about how many hits a sortie lands on a pillbox whose fire
    /// interval is `interval` ticks at the start: about 8 on a calm pillbox,
    /// and fewer on a hot one, because each hit halves the interval.
    func expectedSortieHits(interval: Float) -> Int {
        return Int(2 * log2(max(interval, PillHeatTracker.hottestInterval) / PillHeatTracker.hottestInterval))
    }

}
