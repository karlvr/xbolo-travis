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
        var dodgeAngle = Parameters.sorties.dodgeAngle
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
    /// True when the armour of the tank is enough only behind walls. The
    /// attack then ends when the tank gets none.
    var countsOnWalls = false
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
            return Parameters.walls.bigWallPlans ? 20 + Float(trees) : 30
        }
    }
}

/// What the brain learned about the pillboxes in its attacks. It stays when an
/// attack ends.
struct PillMemory {
    /// The live pillbox that the tank attacked last, or nil.
    var lastAttacked: Int?
    /// The last firing spot of an attack on each pillbox, by number.
    var lastFiringSpots: [Int: TilePos] = [:]
    /// The walls that the builder built for the last walled attack on each
    /// pillbox, by number.
    var preparedWalls: [Int: [TilePos]] = [:]
    /// The orders that the builder had for each lane road of a pillbox
    /// attack.
    var laneRoadTries: [TilePos: Int] = [:]
    /// The tiles of the pillboxes that the brain could not attack, and leaves
    /// alone for a while.
    var paused = Cooldowns<TilePos>()
    /// The numbers of the pillboxes for which the brain found no walls a short
    /// time ago.
    var withoutWalls = Cooldowns<Int>()
    /// The step until which a carried pillbox is not kept as a blocker,
    /// because the tank found nothing to do with it.
    var idleBlockerUntil = 0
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

    // MARK: - Pillbox Attack

    /// The distances from a pillbox of the tiles that the tank drives to, to
    /// shoot it. The tank's gun reaches `kMaxRange` tiles, so the spots lie at
    /// the edge of the gun's reach. There, a few hits push the tank out of the
    /// pillbox's range when the tank stops firing.
    var pillSpotMinDistance: Float { Parameters.sorties.firingDistance - Parameters.sorties.spotDepth }
    var pillSpotMaxDistance: Float { Parameters.sorties.firingDistance }
    /// The distance from a pillbox within which the tank stops and fires,
    /// when its shells reach the pillbox.
    var pillFiringDistance: Float { Parameters.sorties.firingDistance }
    /// The game ticks for which a tank without shells waits in the fire of a
    /// pillbox that does not hit it, before it tries another pillbox: 5
    /// seconds.
    var deathWaitTicks: Int32 { 250 }
    /// The least armour at which the tank stops firing. It stops earlier
    /// when it needs more hits to be pushed out of range, but not earlier
    /// than at `pillCeaseMaxArmour`.
    var pillCeaseArmour: Int { Int(Parameters.sorties.ceaseArmour) }
    var pillCeaseMaxArmour: Int { Int(Parameters.sorties.ceaseMaxArmour) }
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
    /// The ticks that a tank needs, on top of its drive, to stop at the firing
    /// distance after it drove back in.
    var pillSettleTicks: Float { 20 }
    /// The distance from a pillbox that its shells reach, with a margin.
    var pillShellReach: Float { WorldModel.pillRange + 0.1 }
    /// The distance from a pillbox within which it fires at the tank, with a
    /// margin.
    var pillFireReach: Float { WorldModel.pillRange + 0.2 }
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
    var pillAttackMinArmour: Int { Int(Parameters.sorties.minArmour) }
    var pillAttackMinShells: Int { 20 }

    /// The armour that the tank may lose on the way in before it gives up an
    /// attack.
    var pillAttackArmourMargin: Int { 10 }

    /// Returns the armour with which the tank starts an attack on `pill` from
    /// behind `walls` walls. For a weak pillbox, the armour covers the hits
    /// that the tank expects until the pillbox is dead: few for a very weak
    /// one, and fewer behind walls.
    func armourToAttack(_ pill: PillInfo, walls: Int) -> Int {
        guard Parameters.goals.agenda, isWeak(pill) else { return pillAttackMinArmour }
        // The estimate counts only the hits of `pill` itself.
        guard world.pillsCovering(pill).isEmpty else { return agendaMinArmour }
        let needed = armourToFinish(pill, interval: pillHeat.fireInterval(of: pill.number), walls: walls)
        return min(agendaMinArmour, Int(max(needed, Parameters.sorties.weakPillArmour).rounded(.up)))
    }

    /// The tiles from a pillbox within which the death of the tank counts as a
    /// death at that pillbox.
    var deadlyPillDistance: Float { 12 }

    /// Notes a death of the tank at `tile`. The tank leaves the weak and dead
    /// pillboxes near it alone for `Parameters.pillChoice.deadlyPillMinutes`,
    /// when other pillboxes cover them: a new tank would die there again.
    func noteDeathNearPills(at tile: TilePos) {
        let minutes = Parameters.pillChoice.deadlyPillMinutes
        guard minutes > 0 else { return }
        for pill in world.pills where pill.armorLevel <= agendaWeakArmour && pill.ownership != .friendly
            && pill.pos.floatDistance(to: tile) <= deadlyPillDistance && !world.pillsCovering(pill).isEmpty {
            NSLog("[Brain] The tank died near pillbox %d (armour %d), which others cover — leaving it alone for %.0f minutes",
                  pill.number, pill.armorLevel, minutes)
            pillMemory.paused.extend(pill.pos, for: Int(minutes * 60) * kTicksPerSec, at: tickCount)
        }
    }

    /// Returns the armour at which the tank gives up its way in to `pill`. It
    /// is `pillAttackArmourMargin` less than a sortie starts with, so an attack
    /// that can start does not end at once.
    func armourToGiveUp(_ attack: PillAttack, on pill: PillInfo) -> Int {
        let walls = attack.take?.walls.count ?? (attack.wallsPlanned ? 0 : expectedWalls(for: pill))
        let start = attack.returns == 0 ? armourToAttack(pill, walls: walls)
            : attack.finishing ? 10
            : Int(Parameters.sorties.burstRetryArmour)
        return start - pillAttackArmourMargin
    }

    /// Shoots the target pillbox from a firing spot until its armour is 0,
    /// and then drives over it to pick it up. The retreat rule takes the tank
    /// to refuel when its armour is low, and the attack goes on after that.
    func handleAttackingPill(cmd: GSRobotCommandState) {
        guard var attack = state.pillAttack, let pill = world.pill(number: attack.pill),
              pill.ownership == .hostile || pill.armorLevel == 0 else {
            // The pillbox is ours and alive, or the map no longer shows it.
            state = .scanning
            return
        }
        defer { savePillAttack(attack) }

        if pill.armorLevel == 0 {
            pickUpDeadPill(pill, attack: &attack, cmd: cmd)
            return
        }

        if case .buildingWalls(let startTick) = attack.phase {
            buildWalls(&attack, pill: pill, startTick: startTick, cmd: cmd)
            if let take = attack.take {
                setGunRange(distance(take.spot.vec2f, pill.pos.vec2f) + 0.5, cmd: cmd)
            }
            return
        }

        let dist = distance(gameState.tankposition, pill.pos.vec2f)
        let otherPillFires = !world.pillsThreatening(tankTile).allSatisfy({ $0.number == pill.number })

        if case .cooling(let startTick) = attack.phase {
            waitForCooling(&attack, pill: pill, startTick: startTick, dist: dist, otherPillFires: otherPillFires,
                           cmd: cmd)
            return
        }
        // Another pillbox that covers the way in and is no stronger comes
        // first: it would fire at the tank during the whole attack.
        if case .approaching = attack.phase, attack.take == nil, Parameters.pillChoice.shooterFirst,
           let other = world.pillsThreatening(tankTile).first(where: {
               $0.number != pill.number && $0.ownership == .hostile && $0.armorLevel > 0 && $0.armorLevel <= pill.armorLevel
               && Int(stocks.armour) >= armourToAttack($0, walls: 0)
           }) {
            NSLog("[Brain] Pillbox %d covers the way to pillbox %d — taking it first", other.number, pill.number)
            startPillAttack(other)
            return
        }

        if runTakePass(&attack, pill: pill, dist: dist, otherPillFires: otherPillFires, cmd: cmd) {
            return
        }

        if case .ceasing(let cease) = attack.phase {
            leavePillRange(of: pill, cease: cease, attack: &attack, dist: dist, otherPillFires: otherPillFires, cmd: cmd)
            return
        }

        if firesAtPill(pill, attack: &attack, dist: dist, otherPillFires: otherPillFires, cmd: cmd) { return }
        if plansWalls(for: pill, attack: &attack) { return }

        // The walls can fall before the tank fires, when the pillbox is hot.
        if Parameters.sorties.dodgeExit, dist <= pillFireReach, let take = attack.take, attack.spot != nil,
           wallsAreSpent(take, pill: pill) {
            endPillSortie(&attack, pill: pill, dist: dist, reason: "the walls fell before the tank fired")
            return
        }

        driveToFiringSpot(of: pill, attack: &attack, cmd: cmd)
    }

    /// Drives over a dead pillbox to pick it up. The tank first keeps out of the
    /// way of the shells that the pillbox fired before it died.
    func pickUpDeadPill(_ pill: PillInfo, attack: inout PillAttack, cmd: GSRobotCommandState) {
        // The shells that the pillbox fired before it died still fly.
        // The tank keeps out of their way until they land.
        if Parameters.sorties.dodgeExit,
           distance(gameState.tankposition, pill.pos.vec2f) <= pillShellReach + 0.5,
           pillShellsInFlight(from: pill) {
            var cease: PillAttack.Cease
            if case .ceasing(let current) = attack.phase {
                cease = current
            } else {
                cease = PillAttack.Cease(tick: gameState.tick, distance: distance(gameState.tankposition, pill.pos.vec2f),
                                         armour: stocks.armour)
            }
            if cease.side == 0 {
                cease.side = dodgeSide(from: pill)
            }
            attack.phase = .ceasing(cease)
            dodgeOut(from: pill, cease: &cease, cmd: cmd)
            attack.phase = .ceasing(cease)
            return
        }
        if shieldedPickup(&attack, dead: pill, cmd: cmd) {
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
        if route.needsPlan {
            if !planPathToTarget(from: tankTile, to: pill.pos, breakWalls: true) {
                abandonPillAttack(pill, reason: "no path to the dead pillbox")
                return
            }
        }
        if let path = route.path, !path.isEmpty {
            followPathBreakingWalls(path, cmd: cmd, tolerance: SteeringController.exactPath)
        }
        return
    }

    /// Brings the tank out of the range of `pill` after a sortie. Then the brain
    /// chooses how the attack goes on.
    func leavePillRange(of pill: PillInfo, cease started: PillAttack.Cease, attack: inout PillAttack, dist: Float,
                        otherPillFires: Bool, cmd: GSRobotCommandState) {
        var cease = started
        // Stand still and let the hits push the tank out of range. The
        // shells in flight reach `pillShellReach` tiles, so wait until the tank is out
        // of their reach too, or until they had time to land. Then the
        // brain refuels, and attacks again when the pillbox is cool.
        if stocks.armour < cease.armour {
            cease.lastHitTick = gameState.tick
        }
        cease.armour = stocks.armour
        attack.phase = .ceasing(cease)
        let quietTicks = gameState.tick - cease.lastHitTick
        let outOfRange = dist > WorldModel.pillRange
        if dist > pillShellReach || (outOfRange && quietTicks >= pillShellFlightTicks) || otherPillFires {
            if Parameters.sorties.dodgeExit && gameState.tankspeed > 0.3 && !otherPillFires {
                // The way out ends at full speed: stop first, so that
                // the tank does not drive on into water.
                cmd.decelerate = true
                return
            }
            chooseAfterSortie(against: pill, attack: &attack, otherPillFires: otherPillFires)
            return
        }
        if Parameters.sorties.dodgeExit {
            if cease.side == 0 {
                cease.side = dodgeSide(from: pill)
                attack.phase = .ceasing(cease)
            }
            dodgeOut(from: pill, cease: &cease, cmd: cmd)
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
            planPathToTarget(from: tankTile, to: safe)
            state = .escaping(to: safe)
            return
        }
        cmd.decelerate = true
        return
    }

    /// Chooses what the tank does out of range after a sortie: another pillbox,
    /// new walls, a wait until `pill` is cool, or another goal.
    func chooseAfterSortie(against pill: PillInfo, attack: inout PillAttack, otherPillFires: Bool) {
        NSLog("[Brain] Out of range of pillbox %d (armour %d)", pill.number, pill.armorLevel)
        attack.phase = .approaching
        if attack.endedWithBurst, !otherPillFires, canReturnAfterBurst(),
           let partner = coolPartner(of: pill) {
            // Another pillbox near is cool: the tank attacks it while
            // this one cools, and comes back to this one after.
            NSLog("[Brain] Pillbox %d while pillbox %d cools", partner.number, pill.number)
            startPillAttack(partner)
            return
        }
        if attack.endedWithBurst, !otherPillFires, canWallWhileCooling(pill: pill) {
            // The builder builds the walls for the next sortie while
            // the pillbox cools, and the tank goes back in behind them.
            NSLog("[Brain] Walls for pillbox %d while it cools: the tank has %d armour", pill.number, stocks.armour)
            attack.returns += 1
            attack.take = nil
            attack.spot = nil
            attack.wallsPlanned = false
            attack.wantsWalls = true
            attack.endedWithBurst = false
            route.restart()
            return
        }
        if attack.endedWithBurst, !otherPillFires, canReturnAfterBurst() {
            NSLog("[Brain] Waiting for pillbox %d to cool: the tank has %d armour", pill.number, stocks.armour)
            attack.phase = .cooling(startTick: tickCount)
            return
        }
        if Parameters.walls.walledRetry, attack.take != nil, !otherPillFires,
           stocks.armour >= Int32(pillRetryArmour), stocks.shells > Int32(kLowShellsThreshold),
           stocks.armour > armourToCease(attack, dist: pillFiringDistance) {
            // Build the walls again and attack again when the
            // pillbox is cool enough (see buildWalls).
            NSLog("[Brain] Walls again for pillbox %d", pill.number)
            attack.take = nil
            attack.spot = nil
            attack.wallsPlanned = false
            route.restart()
            return
        }
        if !otherPillFires, attack.returns < finishReturnsLimit,
           !canFinish(pill, interval: PillHeatTracker.calmInterval) {
            do throws(GoalSkip) {
                try checkFinishBehindWalls(of: pill)
                NSLog("[Brain] Walls to finish pillbox %d (armour %d) with %d armour", pill.number, pill.armorLevel,
                      stocks.armour)
                attack.returns += 1
                attack.take = nil
                attack.spot = nil
                attack.wallsPlanned = false
                attack.wantsWalls = true
                attack.countsOnWalls = true
                attack.finishing = true
                attack.endedWithBurst = false
                route.restart()
                return
            } catch {
                NSLog("[Brain] No finish behind walls of pillbox %d (armour %d) with %d armour, %d trees: %@", pill.number,
                      pill.armorLevel, stocks.armour, stocks.trees, error.reason)
            }
        }
        if !otherPillFires, attack.returns < finishReturnsLimit,
           canFinish(pill, interval: PillHeatTracker.calmInterval) {
            NSLog("[Brain] Staying to finish pillbox %d: the tank has %d armour, the pillbox %d",
                  pill.number, stocks.armour, pill.armorLevel)
            attack.phase = .cooling(startTick: tickCount)
            attack.finishing = true
            return
        }
        attack.finishing = false
        state = .scanning
    }

    /// Fires at `pill` when the tank stands at its firing spot, or brings a
    /// tank that fires back to the spot. Returns true when it did, or when the
    /// attack ends here, and false when the tank must drive to a spot first.
    func firesAtPill(_ pill: PillInfo, attack: inout PillAttack, dist: Float, otherPillFires: Bool,
                     cmd: GSRobotCommandState) -> Bool {
        // A shell from a boat explodes on land, so the tank fires from land.
        let onLand = gameState.tankhasboat == 0 && !world.isWaterTile(at: tankTile)
        // Behind walls, the tank aims past them at a part of the pillbox
        // tile, not at its centre.
        // With `forestLanes`, the tank cuts a lane through the forest and
        // keeps the forest of the plan, which stops the pillbox's shells.
        let window = attack.take.flatMap {
            world.aimWindow(at: pill.pos, from: gameState.tankposition,
                            walls: Parameters.walls.forestLanes > 0 ? Set($0.allWalls) : [],
                            cutForest: Parameters.walls.forestLanes > 0)
        }.flatMap { $0.isUsable ? $0 : nil }
        let reaches = window != nil || aiming.canReach(tile: pill.pos, from: gameState.tankposition)
        let lineIsOpen = window != nil
            || (world.coverShells(from: gameState.tankposition, to: pill.pos).map { $0 <= attack.coverLimit } ?? false)
        let canFire = onLand && !otherPillFires && reaches && lineIsOpen
        let firing: Bool
        if case .firing = attack.phase { firing = true } else { firing = false }
        // In the range of a pillbox that it passes, a tank that turns back
        // stays in the fire longer than one that drives on.
        let passesPill = Parameters.sorties.driveOnPastPills && otherPillFires
        if !firing && stocks.armour <= Int32(armourToGiveUp(attack, on: pill)) && !deathRefuel.isActive && !passesPill {
            // Hits on the way cost too much armour: refuel first.
            NSLog("[Brain] Armour too low to attack pillbox %d", pill.number)
            attack.phase = .approaching
            state = .scanning
            return true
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
                return true
            }
        }
        let atSpot = attack.take.map { !$0.lane || distance(gameState.tankposition, $0.spot.vec2f) < 0.3 } ?? true
        // On the way to its spot, the tank can get a clear shot from much
        // nearer. There, nearly each shell of the pillbox hits it, so it
        // drives on.
        let tooNear = attack.take == nil && dist - stopping < Parameters.sorties.minFireDistance
        if canFire && atSpot && (firing || (dist - stopping <= pillFiringDistance && !tooNear)) {
            // Stand, turn the gun to the pillbox and fire.
            if !firing {
                attack.firingArmour = stocks.armour
                attack.firingPillArmour = Int(pill.armorLevel)
                attack.firingShells = stocks.shells
            }
            attack.phase = .firing
            attack.blockedSteps = 0
            cmd.decelerate = true
            aim(at: pill, through: window, dist: dist, startsNow: !firing, cmd: cmd)
            endSortieWhenSpent(against: pill, attack: &attack, dist: dist)
            return true
        }
        if firing && dist <= pillFireReach && onLand {
            // The tank can lose the clear line for a moment while it brakes
            // and drifts from the firing spot. It drives back to the spot,
            // and does not end the sortie with its armour whole.
            if !otherPillFires && reaches && !lineIsOpen && attack.blockedSteps < pillBlockedStepsLimit,
               let spot = attack.spot {
                attack.blockedSteps += 1
                applySteeringToCmd(steering.steerToward(target: spot.vec2f, gameState: gameState, stopAtTarget: true), cmd: cmd)
                return true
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
            if Parameters.walls.wallReturn > 0, let take = attack.take, !take.allWalls.isEmpty,
               take.allWalls.allSatisfy({ world.isShellBlock(at: $0) }) {
                stepBackArmour = min(stepBackArmour, 10 + pillHomeReserve)
            }
            if canStepBack && (deathRefuel.isActive || attack.finishing || stocks.armour > stepBackArmour) {
                applySteeringToCmd(steering.steerToward(target: pill.pos.vec2f, gameState: gameState), cmd: cmd)
                return true
            }
            endPillSortie(&attack, pill: pill, dist: dist,
                          reason: otherPillFires ? "another pillbox fires"
                              : (reaches ? "no clear shot"
                                 : (canStepBack ? "pushed out of the reach of the gun, the way back in needs \(stepBackArmour) armour"
                                    : "pushed out of the reach of the gun")))
            cmd.decelerate = true
            return true
        }
        return false
    }

    /// Turns the gun to `pill` and fires, through `window` when the tank stands
    /// behind walls.
    func aim(at pill: PillInfo, through window: AimWindow?, dist: Float, startsNow: Bool, cmd: GSRobotCommandState) {
        if let window = window {
            if startsNow {
                NSLog("[Brain] Firing at pillbox %d behind walls: %@, window %.3f", pill.number,
                      world.wallsProtect(from: gameState.tankposition, pill: pill.pos) ? "protected" : "open", window.halfWidth)
            }
            aimThrough(window, cmd: cmd)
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
    }

    /// Returns the armour at which the tank stops firing at `pill` from `dist`
    /// tiles. A sortie makes sense only with more armour than this.
    func armourToCease(_ attack: PillAttack, dist: Float) -> Int32 {
        if attack.finishing { return 0 }
        return attack.returns > 0 ? Int32(pillCeaseArmour) : pillCeaseArmourLevel(atDistance: dist)
    }

    /// Ends the sortie when the armour, the shells, the walls or the burst of
    /// the tank are spent.
    func endSortieWhenSpent(against pill: PillInfo, attack: inout PillAttack, dist: Float) {
        // Stop firing while the armour still covers the hits that push
        // the tank out of the reach of the pillbox's shells.
        // Deeper in the range, the tank drives out (see endPillSortie), so
        // it never keeps more than pillCeaseMaxArmour for the way out.
        // A tank that came back for another burst drives out at once after
        // the burst, so it keeps less.
        // Behind cover that no pillbox shoots past, it needs none for the way out.
        let isCovered = world.pillsThreatening(tankTile).isEmpty
        let ceaseArmour = isCovered ? min(Int32(pillCeaseArmour), armourToCease(attack, dist: dist))
            : armourToCease(attack, dist: dist)
        let outOfShells = stocks.shells <= Int32(kLowShellsThreshold)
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
        } else if stocks.armour <= ceaseArmour || outOfShells {
            endPillSortie(&attack, pill: pill, dist: dist,
                          reason: stocks.armour <= ceaseArmour ? "armour" : "shells")
        } else if let take = attack.take, wallsAreSpent(take, pill: pill) {
            endPillSortie(&attack, pill: pill, dist: dist, reason: "walls")
        } else if attack.take == nil, !attack.finishing, burstIsOver(attack, pill: pill, dist: dist) {
            // Without walls, the hits come faster with each hit on the
            // pillbox. The tank leaves after a burst, while its shells are
            // still in flight.
            endPillSortie(&attack, pill: pill, dist: dist, reason: burstReason)
        }
    }

    /// Plans the walls for the attack when it needs them, and gets the trees for
    /// them. Returns true when the brain did one of these, and the drive to the
    /// firing spot must wait.
    func plansWalls(for pill: PillInfo, attack: inout PillAttack) -> Bool {
        // Plan walls when one sortie without them cannot kill the pillbox.
        // Plan walls too when no tile out of the range of other pillboxes is
        // free to fire from: walls can shut those pillboxes out.
        // When the tank has too few trees for the walls, it gets them first.
        let usesCarriedPill = plansCoverFirst(attack, pill: pill)
        let needsWalls = !attack.wallsPlanned && attack.spot == nil && gameState.builder != .dead
            && (attack.countsOnWalls || usesCarriedPill || !skipsWallsOnOpenLane(to: pill))
            && (usesCarriedPill || !opensWithoutWalls(attack, pill: pill))
            && (attack.wantsWalls || usesCarriedPill || wantsWallTake(pill: pill, ignoringTrees: true)
                || attackSpot(for: pill, near: tankTile).map { hasSlowWayOut(from: $0.tile, pill: pill) } ?? true)
        let needsWallTrees = needsWalls && requiresWallTrees(for: pill)
        if needsWalls, startTreeTripForTake(toward: pill.pos, goesFar: needsWallTrees) {
            return true
        }
        if needsWallTrees, stocks.trees < Int32(2 * wallTakeWalls), gameState.builder == .inTank {
            NSLog("[Brain] Pillbox %d waits: %d trees are too few for walls, and its owner defends it", pill.number,
                  stocks.trees)
            pillMemory.paused.pause(pill.pos, for: treeTripRetrySteps, at: tickCount)
            route.path = nil
            state = .scanning
            return true
        }
        if needsWalls, hasTrees(Int32(2 * wallTakeWalls), for: .takeWalls) {
            attack.wallsPlanned = true
            attack.take = wallPlan(for: pill)
            // A causeway over water costs more trees than the walls alone:
            // the tank gets them first, and plans again.
            // A plan that needs more trees than the tank holds is built in
            // stages: the tank fills up, and gets more when it runs out.
            if let take = attack.take, Int32(min(treesToBuild(take), kMaxTrees)) > stocks.trees,
               startTreeTrip(needed: Int32(min(treesToBuild(take), kMaxTrees)), resumesPillAttack: true) {
                NSLog("[Brain] Trees for a causeway of %d tiles to the walls of pillbox %d", take.causeway.count, pill.number)
                attack.wallsPlanned = false
                attack.take = nil
                return true
            }
        }
        if attack.take == nil, attack.spot == nil {
            let reason = reasonForNoWalls(attack, needsWalls: needsWalls)
            NSLog("[Brain] No walls for pillbox %d: %@", pill.number, reason)
            if needsWalls, attack.wallsPlanned {
                pillMemory.withoutWalls.pause(pill.number, for: usesCarriedPill ? carryingRetrySteps : pillRetrySteps,
                                              at: tickCount)
            }
            if canSaveCarriedPills(), !isSafeTakeInTheOpen(pill) {
                NSLog("[Brain] No attack on pillbox %d without walls while the tank carries %d pillboxes", pill.number,
                      stocks.pills)
                pillMemory.paused.pause(pill.pos, for: treeTripRetrySteps, at: tickCount)
                route.path = nil
                state = .scanning
                return true
            }
            if attack.countsOnWalls {
                NSLog("[Brain] Armour too low to finish pillbox %d without walls", pill.number)
                state = .scanning
                return true
            }
        }
        if let take = attack.take, attack.spot == nil {
            NSLog("[Brain] Walls for pillbox %d%@: %d, and %d against other pillboxes, firing from (%d, %d)",
                  pill.number, take.lane ? " (lane)" : "", take.walls.count, take.coverWalls.count, take.spot.x, take.spot.y)
            attack.spot = take.spot
            attack.wallsPlanTick = tickCount
            attack.phase = .buildingWalls(startTick: tickCount)
            route.restart()
            return true
        }
        return false
    }

    /// Returns the best plan for walls against `pill`, or nil when there is none.
    func wallPlan(for pill: PillInfo) -> WallTake? {
        // A lane take needs a carried pillbox for space #3: with two
        // walls alone it costs more armour than the other wall takes.
        let lane = Parameters.walls.laneTake && stocks.pills > 0
        // A friendly pillbox next to the target, such as a blocker from
        // an earlier pickup, is a wall already: the plan fires from
        // behind it, from any side, and may clear a forest spot.
        let blocker = Parameters.walls.useBlockers
            ? world.pills.first { $0.ownership == .friendly && $0.pos.floatDistance(to: pill.pos) <= 1.5 } : nil
        let blockerTake = blocker.flatMap {
            world.wallTake(at: pill, near: tankTile, minDistance: pillSpotMinDistance, maxDistance: pillSpotMaxDistance,
                           wallCount: wallCount(for: pill), allRound: true, through: $0.pos)
        }
        if let blocker, blockerTake != nil {
            NSLog("[Brain] Walls for pillbox %d from behind the friendly pillbox at (%d, %d)", pill.number,
                  blocker.pos.x, blocker.pos.y)
        }
        return blockerTake ?? (lane ? world.laneWallTake(at: pill, near: tankTile) : nil)
            ?? world.wallTake(at: pill, near: tankTile, minDistance: pillSpotMinDistance,
                              maxDistance: pillSpotMaxDistance, wallCount: wallCount(for: pill))
            // Without a plan on the near side, a spot on any side of the
            // pillbox: the path there goes round its range.
            ?? (Parameters.walls.wallSpotsFallback
                ? world.wallTake(at: pill, near: tankTile, minDistance: pillSpotMinDistance,
                                 maxDistance: pillSpotMaxDistance, wallCount: wallCount(for: pill), allRound: true)
                : nil)
    }

    /// Returns the reason for an attack without walls, for the log.
    func reasonForNoWalls(_ attack: PillAttack, needsWalls: Bool) -> String {
        return gameState.builder == .dead ? "the builder is dead"
            : attack.wallsPlanned && needsWalls ? "the planner found no walls"
            : attack.wallsPlanned ? "walls were planned before"
            : !needsWalls ? "walls are not needed"
            : tickCount < treeSupply.tripBlockedUntil ? "too few trees, a trip failed lately"
            : !world.pillsThreatening(tankTile).isEmpty ? "too few trees, in range of a pillbox"
            : gameState.builder != .inTank ? "too few trees, the builder is out"
            : "too few trees, no forest in reach"
    }

    /// Chooses a firing spot when the attack has none, and drives to it.
    func driveToFiringSpot(of pill: PillInfo, attack: inout PillAttack, cmd: GSRobotCommandState) {
        // Drive to a firing spot.
        attack.phase = .approaching
        if let take = attack.take {
            setGunRange(distance(take.spot.vec2f, pill.pos.vec2f) + 0.5, cmd: cmd)
        }
        if attack.spot == nil || route.needsPlan {
            // Without a new spot, the last spot of an attack on the pillbox
            // that fired at it stays: walls or cover can change the ring.
            let found = attack.take.map { CoveredSpot(tile: $0.spot, coverShells: 0) } ?? attackSpot(for: pill, near: tankTile)
                ?? pillMemory.lastFiringSpots[pill.number].map { CoveredSpot(tile: $0, coverShells: 0) }
            guard let spot = found?.tile else {
                NSLog("[Brain] Pillbox %d: %@", pill.number,
                      world.spotRingReport(at: pill, minDistance: pillSpotMinDistance, maxDistance: pillSpotMaxDistance).description)
                abandonPillAttack(pill, reason: stocks.trees < 2 ? "no firing spot, and no trees for walls" : "no firing spot")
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
        if let spot = attack.spot, paveSpot(spot, pill: pill, cmd: cmd) {
            return
        }
        if let path = route.path, !path.isEmpty {
            followPathBreakingWalls(path, cmd: cmd, tolerance: SteeringController.exactPath)
        } else {
            cmd.decelerate = true
        }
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

    /// The steps for which the brain keeps the way to attack a pillbox.
    var attackWayCacheSteps: Int { 150 }

    /// The most tank shells of cover on the line of fire that the brain
    /// accepts at a firing spot.
    var pillCoverShellsLimit: Int { 6 }

    /// The most tank shells of cover on the line of fire when the tank has
    /// nothing else to do. Three walls take 15 shells, and a pillbox 15 more,
    /// so one load of 40 shells is enough. The walls that fell stay down for
    /// the next sortie.
    var pillHeavyCoverShellsLimit: Int { Int(Parameters.pillChoice.heavyCoverShells) }

    /// The least armour with which the tank stays near a pillbox for another
    /// sortie behind walls.
    var pillRetryArmour: Int { 20 }
    /// The fire interval at which a sortie behind walls stops waiting for
    /// the pillbox to cool: a cooler pillbox gives few more hits.
    var pillRetryCalmInterval: Float { 50 }
    /// The most steps that the tank waits behind built walls for the
    /// pillbox to cool.
    var pillCoolingTimeout: Int { 3500 }

    /// The reason of a sortie that ends after a burst.
    var burstReason: String { "burst" }

    /// The most steps that the tank waits for a pillbox to cool after a
    /// burst.
    var burstCoolingTimeout: Int { 3500 }

    /// The distance in tiles from a pillbox within which an enemy tank stops
    /// a first sortie without walls.
    var hardlinerEnemyDistance: Float { 25 }

    /// The most times that the tank goes back in to finish a weak pillbox
    /// before it refuels.
    var finishReturnsLimit: Int { 3 }

    /// The ticks from the range of a pillbox to the first hit on it: the
    /// tank stops and aims, and the shell flies.
    var finishAimTicks: Float { 80 }
    /// The ticks between two shells of the tank.
    var finishReloadTicks: Float { 13 }

    // MARK: - Walls

    /// The walls that the builder builds for one attack. Each wall stops 5
    /// shells and costs 2 trees. One wall next to the pillbox is the most
    /// robust, and a second wall costs another trip of the builder: in 24
    /// games of 30 minutes alone, two walls captured 157 pillboxes and one
    /// wall 174.
    var wallTakeWalls: Int { Int(Parameters.walls.wallCount) }

    /// The steps for which the tank may drive to the staging tile of a plan
    /// with walls before the time for the walls starts.
    var wallDriveTimeout: Int { 1500 }
    /// The steps after which the brain gives up building walls.
    var wallBuildTimeout: Int { 1500 }

    /// The steps that each road tile of a lane adds to `wallBuildTimeout`.
    var laneRoadTimeout: Int { 600 }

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

    /// Turns the gun toward a range of `range` tiles, at most the reach of
    /// the gun, so that the tank can fire as soon as it stands on its spot.
    /// The gun changes its range slowly.
    func setGunRange(_ range: Float, cmd: GSRobotCommandState) {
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
    func aimThrough(_ window: AimWindow, cmd: GSRobotCommandState) {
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
        cmd.fire = abs(diff) < window.halfWidth - AimWindow.edge && gameState.gunrange >= window.entryDistance + 0.15
    }

    /// The steps for which the brain does not attack a pillbox again after
    /// it found no way to attack it: a minute.
    var pillRetrySteps: Int { 3000 }

    /// The steps for which a tank that carries pillboxes leaves out a pillbox
    /// for which the brain found no walls: 4 minutes. It puts its pillboxes
    /// down first.
    var carryingRetrySteps: Int { 12000 }

    /// Gives up the attack on `pill` for a while, because the tank cannot
    /// reach it or a tile to shoot it from.
    func abandonPillAttack(_ pill: PillInfo, reason: String = "no way to attack it") {
        NSLog("[Brain] Abandoning pillbox %d at (%d, %d): %@", pill.number, pill.pos.x, pill.pos.y, reason)
        route.unreachable.pause(pill.pos, for: Route.unreachableCooldown, at: tickCount)
        pillMemory.paused.pause(pill.pos, for: pillRetrySteps, at: tickCount)
        route.path = nil
        state = .scanning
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

    /// The armour that one hit of a shell takes.
    var hitArmour: Float { 5 }
    /// The ticks that the tank needs to shoot a wall on its way.
    var wallOnWayTicks: Float { 150 }
    /// The ticks that an enemy tank needs to shoot down a new pillbox and
    /// pick it up, without its drive there.
    var enemyTakeTicks: Float { 1000 }
    /// The distance in tiles at which an enemy tank out of sight counts.
    var unseenEnemyTiles: Float { 30 }

    /// Starts a new attack on `pill`, in place of the attack in progress.
    /// - Parameter wantsWalls: True when the attack plans walls also where a
    ///   sortie without them can kill the pillbox.
    func startPillAttack(_ pill: PillInfo, wantsWalls: Bool = false) {
        NSLog("[Brain] Target: pillbox %d at (%d, %d), armour %d, owner %d", pill.number, pill.pos.x, pill.pos.y, pill.armorLevel, pill.owner)
        var attack = PillAttack(pill: pill.number)
        attack.wantsWalls = wantsWalls
        if pill.armorLevel > 0 { pillMemory.lastAttacked = pill.number }
        route.restart()
        state = .attackingPill(attack)
    }

    /// Saves the changes of a step to the attack in progress, or to the
    /// attack that a trip for trees paused. When the step started an attack on
    /// another pillbox, or gave this one up, the changes do not count any more.
    private func savePillAttack(_ attack: PillAttack) {
        switch state {
        case .attackingPill(let current) where current.pill == attack.pill:
            state = .attackingPill(attack)
        case .gettingTrees(var trip) where trip.pausedAttack?.pill == attack.pill:
            trip.pausedAttack = attack
            state = .gettingTrees(trip)
        default:
            break
        }
    }
}
