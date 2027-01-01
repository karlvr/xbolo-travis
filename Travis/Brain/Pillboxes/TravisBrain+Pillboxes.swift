//
//  TravisBrain+Pillboxes.swift
//  Travis
//
//  Attacks and captures pillboxes.
//

import Foundation
import BoloKit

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
        var needed = armourToFinish(pill, interval: pillHeat.fireInterval(of: pill.number), walls: walls)
        // One fast pass on an open lane kills a very weak pillbox, and costs
        // few hits also when the pillbox is hot.
        if Int(pill.armorLevel) <= passFinishArmour, Parameters.takePass.takeNet, needed > passFinishCost,
           takeLaneWait(for: pill, near: gameState.tankposition) != nil {
            needed = passFinishCost
        }
        return min(agendaMinArmour, Int(max(needed, Parameters.sorties.weakPillArmour).rounded(.up)))
    }

    /// The armour of a pillbox that one fast pass on an open lane kills, and the
    /// armour that the tank needs for it: 2 hits, and 10 to get away.
    var passFinishArmour: Int { 4 }
    var passFinishCost: Float { 20 }

    /// The tiles from a pillbox within which the death of the tank counts as a
    /// death at that pillbox.
    var deadlyPillDistance: Float { 12 }

    /// The deaths near a pillbox that the tank dropped after which it leaves the
    /// pillbox alone for a while.
    var pickupDeathLimit: Int { 2 }

    /// Notes a death of the tank at `tile`. The tank leaves the weak and dead
    /// pillboxes near it alone for `Parameters.pillChoice.deadlyPillMinutes`,
    /// when other pillboxes cover them: a new tank would die there again. A
    /// pillbox that the tank dropped gets `pickupDeathLimit` deaths first,
    /// whatever killed the tank. Each further death doubles the pause.
    func noteDeathNearPills(at tile: TilePos) {
        let minutes = Parameters.pillChoice.deadlyPillMinutes
        guard minutes > 0 else { return }
        for pill in world.pills where pill.ownership == .friendly && pill.armorLevel == 0
            && pill.pos.floatDistance(to: tile) <= deadlyPillDistance {
            let deaths = pillMemory.pickupDeaths[pill.number, default: 0] + 1
            pillMemory.pickupDeaths[pill.number] = deaths
            guard deaths >= pickupDeathLimit else { continue }
            let pause = minutes * Float(1 << min(deaths - pickupDeathLimit, 5))
            NSLog("[Brain] The tank died %d times near its dropped pillbox %d — leaving it alone for %.0f minutes",
                  deaths, pill.number, pause)
            pillMemory.paused.extend(pill.pos, for: Int(pause * 60) * kTicksPerSec, at: tickCount)
        }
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

        if Parameters.fights.leavesPillsUnderTankFire, isShotByTank, !attack.underFire, !enemyDrawsFire(of: pill), !deathRefuel.isActive,
           pill.armorLevel > shotSortieShells {
            NSLog("[Brain] Leaving the attack on pillbox %d: an enemy tank shoots, the tank has %d armour", pill.number,
                  stocks.armour)
            pillMemory.paused.pause(pill.pos, for: shotSortiePause, at: tickCount)
            state = .scanning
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
                abandonPillAttack(pill, reason: stocks.trees < wallTrees ? "no firing spot, and no trees for walls" : "no firing spot")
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
        if let spot = attack.spot, opensWayOut(from: spot, pill: pill, attack: &attack, cmd: cmd) {
            return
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

    /// The distance from the tank within which a cool pillbox is attacked
    /// while another one cools.
    var coolPartnerDistance: Float { 14 }

    /// The steps after the start of the wait for a pillbox to cool for which
    /// the tank also waits for its builder: 40 seconds.
    var builderReturnWait: Int { 2000 }

    /// The armour at or below which the pillbox that the tank attacked last
    /// comes first.
    var unfinishedPillArmour: Int { 8 }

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
