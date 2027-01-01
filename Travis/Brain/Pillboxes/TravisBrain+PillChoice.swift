//
//  TravisBrain+PillChoice.swift
//  Travis
//
//  The choice of the next pillbox to attack.
//

import Foundation
import BoloKit

extension TravisBrain {

    /// Returns true when the player holds as many bases as its pillboxes
    /// allow, so that a pillbox comes before the next neutral base. The player
    /// may hold `Parameters.goals.basesFirst` bases, and
    /// `Parameters.goals.basesPerPill` more for each pillbox. In a game with
    /// opponents this holds only with `Parameters.goals.ratioWithOpponents`.
    /// A player that holds every base wins a domination game, so the ratio
    /// also keeps a test game alone going. With `Parameters.goals.ratioPeak`
    /// the ratio counts the most bases that the player has held, so bases
    /// that an enemy takes back do not hold back the pillboxes.
    func hasBasesAhead() -> Bool {
        guard Parameters.goals.basesPerPill >= 0, !world.hasOpponents || Parameters.goals.ratioWithOpponents else { return false }
        let bases = world.bases.filter { $0.ownership == .friendly }.count
        peakBases = max(peakBases, bases)
        let counted = Parameters.goals.ratioPeak ? peakBases : bases
        return Float(counted) >= Parameters.goals.basesFirst + Parameters.goals.basesPerPill * Float(ownPillCount)
    }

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

    /// True when no enemy tank came within sight for the last
    /// `pillWorkQuietSteps` steps, or when the game has no opponents.
    var enemiesAreFar: Bool {
        guard let since = threatWatch.stepsSinceEnemy(at: tickCount) else { return true }
        return since >= pillWorkQuietSteps
    }

    /// The armour at or below which a hostile pillbox counts as damaged.
    var damagedPillArmour: Int32 { 8 }

    /// The tiles from the tank within which it goes back to a damaged
    /// pillbox before other goals.
    var damagedPillDistance: Float { 30 }

    /// True when the tank carries `placeCarriedPills` pillboxes or more:
    /// a death would drop them all, so they go down before the next attack.
    var carriesPillsToPlace: Bool {
        let limit = Parameters.pickup.placeCarriedPills
        return limit > 0 && Float(stocks.pills) >= limit
    }

    /// True when the tank carries more pillboxes than it keeps as cover for
    /// attacks (`Parameters.pickup.keptBlockers`): the others go to a base first.
    var carriesSparePills: Bool {
        let kept = Parameters.pickup.keptBlockers
        return kept > 0 && Parameters.pickup.protectCarriedPills && Float(stocks.pills) > kept
    }

    /// The armour with which a tank that carries pillboxes attacks a live one,
    /// and the most hits that it accepts without walls.
    var carryingAttackArmour: Int32 { 30 }
    var carryingAttackHits: Float { 1.5 }

    /// True when a death would drop a pillbox that the tank can put down at a
    /// base first.
    func canSaveCarriedPills() -> Bool {
        Parameters.pickup.protectCarriedPills && stocks.pills > 0
            && (blockerHasUse || pillDelivery() != nil)
    }

    /// The steps for which a released pillbox is not kept as a blocker: 2 minutes.
    private var idleBlockerSteps: Int { 6000 }

    /// Stops keeping the carried pillboxes as blockers for a while, so that the
    /// tank puts them down at a base, or attacks with them when no base has
    /// room. Use this when the tank has no other goal.
    func releaseIdleBlocker() {
        guard Parameters.pickup.protectCarriedPills, stocks.pills > 0, blockerHasUse else { return }
        NSLog("[Brain] Nothing to do with %d carried pillboxes — not keeping them as blockers", stocks.pills)
        pillMemory.idleBlockerUntil = tickCount + idleBlockerSteps
    }

    /// True when a carried pillbox can be cover in an attack: a live hostile
    /// pillbox that no other one covers waits for walls. False for a while
    /// after the tank had nothing to do (`releaseIdleBlocker`).
    var blockerHasUse: Bool {
        gameState.builder != .dead && tickCount >= pillMemory.idleBlockerUntil && world.pills.contains {
            $0.ownership == .hostile && $0.armorLevel > 0 && !isUnreachable($0.pos)
                && !pillMemory.withoutWalls.isPaused($0.number, at: tickCount) && world.pillsCovering($0).isEmpty
        }
    }

    /// Returns true when the tank expects little damage from an attack on the
    /// live `pill`: it has the armour, no other pillbox covers `pill`, and the
    /// attack has walls or takes few hits. A carried pillbox can be a wall.
    func isSafeTake(_ pill: PillInfo) -> Bool {
        guard stocks.armour >= carryingAttackArmour, world.pillsCovering(pill).isEmpty else { return false }
        return expectedWalls(for: pill) > 0 || isSafeTakeInTheOpen(pill)
    }

    /// Returns true when a tank that carries pillboxes can finish `pill`
    /// without walls and with hardly a hit.
    func isSafeTakeInTheOpen(_ pill: PillInfo) -> Bool {
        return stocks.armour >= carryingAttackArmour && world.pillsCovering(pill).isEmpty
            && hitsToFinish(armour: Int(pill.armorLevel), interval: pillHeat.fireInterval(of: pill.number)) <= carryingAttackHits
    }

    /// Returns the cost in tiles of an attack on `pill` from `tile`, before
    /// the reasons that make a pillbox a better or worse target now: the
    /// distance, and for a live pillbox its armour and the live hostile
    /// pillboxes that cover it.
    func plainCost(of pill: PillInfo, from tile: TilePos) -> Float {
        let away = pill.pos.floatDistance(to: tile)
        guard pill.armorLevel > 0 else { return away }
        return away + Parameters.pillChoice.pillArmourTiles * Float(pill.armorLevel)
            + Parameters.pillChoice.pillCoverTiles * Float(world.pillsCovering(pill).count)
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
    /// With `isReady` true, the tank has the stocks for the attack, whatever
    /// `readyToAttackPills` is.
    func pickTargetPill(includeLive: Bool, relaxed: Bool = false, isReady: Bool = false,
                        where isWanted: (PillInfo) -> Bool = { _ in true }) -> PillInfo? {
        let hasRefuelBase = world.nearestSafeFriendlyBase(to: tankTile) != nil
        let readyToFight = isReady || readyToAttackPills
        let refuelBases = world.friendlyBases.filter {
            !emptyBases.contains($0.number) && world.pillsThreatening($0.pos).isEmpty
        }.count
        let minInterval = refuelBases >= 2 ? pillAttackMinIntervalManyBases : pillAttackMinInterval
        let savesPills = includeLive && canSaveCarriedPills()
        let candidates = world.pills.filter { pill in
            guard pill.ownership == .hostile, !isUnreachable(pill.pos),
                  !pillMemory.paused.isPaused(pill.pos, at: tickCount), isWanted(pill) else { return false }
            if pill.armorLevel == 0 { return true }
            if savesPills, !isSafeTake(pill) { return false }
            if Parameters.pillChoice.skipsNearEnemy, enemyCanInterfere(at: pill) { return false }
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
            let unfinished: Float = pill.number == pillMemory.lastAttacked && Int(pill.armorLevel) <= unfinishedPillArmour
                ? Parameters.pillChoice.unfinishedPillTiles : 0
            let owned: Float = pill.owner >= 0 ? Parameters.pillChoice.enemyPillTiles : 0
            let opens: Float = world.hasOpponents && opensBase(pill) ? Parameters.pillChoice.opensBaseTiles : 0
            let prepared: Float = isPrepared(pill) ? Parameters.pillChoice.preparedPillTiles : 0
            return plainCost(of: pill, from: tankTile) - unfinished - owned
                - opens - prepared + repairCost(of: pill)
                // A pillbox that an enemy tank weakened is worth a visit.
                + (pill.armorLevel > agendaWeakArmour ? enemyClaimCost(at: pill.pos, from: tankTile) : 0)
                + (enemyCanInterfere(at: pill) ? Parameters.pillChoice.nearEnemyTiles : 0)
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
                guard let way = attackWay(for: pill, near: tankTile) else { continue }
                total += way.extraCost
                let pathWeight = Parameters.pillChoice.targetPathWeight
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
        return gatePill(onWayTo: target, from: tankTile, among: candidates) ?? target
    }

    /// Returns true when an enemy tank was seen a short time ago so near to `pill`
    /// that it can probably attack the tank during an attack on the pillbox or on
    /// the way to a base after it. A weak pillbox is worth the risk: it falls fast.
    func enemyCanInterfere(at pill: PillInfo) -> Bool {
        pill.armorLevel > agendaWeakArmour
            && enemySightings.wasSeen(near: pill.pos, within: Parameters.pillChoice.nearEnemyReach,
                                      inLast: enemySightingSteps, at: tickCount)
    }
    /// The steps for which a sighting of an enemy tank counts: 20 seconds.
    private var enemySightingSteps: Int { 1000 }

    /// Returns true when a wall from the last walled attack on `pill` still
    /// stands, so that the next attack needs less work.
    func isPrepared(_ pill: PillInfo) -> Bool {
        pillMemory.preparedWalls[pill.number]?.contains { world.isShellBlock(at: $0) } ?? false
    }

    /// Returns true when the capture of `pill` opens a friendly base for
    /// refuelling: `pill` is a live neutral pillbox that covers the base.
    func opensBase(_ pill: PillInfo) -> Bool {
        pill.owner < 0 && pill.armorLevel > 0
            && world.friendlyBases.contains { $0.pos.floatDistance(to: pill.pos) <= WorldModel.pillRange }
    }

    /// Returns the tiles that the recent repairs of `pill` by its owner add to
    /// its cost (`Parameters.pillChoice.repairedPillTiles`).
    func repairCost(of pill: PillInfo) -> Float {
        let weight = Parameters.pillChoice.repairedPillTiles
        guard weight > 0, !isBuilderless(pill.owner) else { return 0 }
        return weight * Float(pillRepairs.recentRepairs(of: pill.number, at: gameTick))
    }

    /// Returns the first live pillbox that the way from `tankTile` to
    /// `target` passes within `Parameters.pillChoice.gateDistance` tiles, or nil
    /// when there is none. A road between live pillboxes can be the only way
    /// to a part of the map. The tank takes the pillboxes at the road first,
    /// and then uses the road without fire. Only a pillbox of `candidates`
    /// that the tank has a way to shoot counts.
    func gatePill(onWayTo target: PillInfo, from tankTile: TilePos, among candidates: [PillInfo]) -> PillInfo? {
        let reach = Parameters.pillChoice.gateDistance
        guard reach > 0, let path = pathfinder.findPath(from: tankTile, to: target.pos, breakWalls: true) else { return nil }
        let gates = candidates.filter { $0.number != target.number && $0.armorLevel > 0 }
        for tile in path.waypoints {
            // Near the target, the tank stops at its firing spot.
            if tile.floatDistance(to: target.pos) <= pillFiringDistance { return nil }
            guard let gate = gates.first(where: { $0.pos.floatDistance(to: tile) <= reach }) else { continue }
            guard attackWay(for: gate, near: tankTile) != nil else { return nil }
            NSLog("[Brain] Pillbox %d is on the way to pillbox %d — taking it first", gate.number, target.number)
            return gate
        }
        return nil
    }

    /// Returns the live hostile pillbox to attack first for the safety of the
    /// friendly bases, or nil when none covers a friendly base or the tank is
    /// not ready to fight it. A pillbox of any owner, neutral included, covers
    /// a base when it is within its range. A pillbox that covers a base fires
    /// at the tank each time that it refuels there, and at each tank of the
    /// player that drives to the base. When no way gets a firing spot for it,
    /// the pillboxes that cover its firing tiles come first.
    func guardPillTarget() -> PillInfo? {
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
            if attackWay(for: pill, near: tankTile) == nil {
                for other in world.pillsCoveringRing(of: pill, minDistance: pillSpotMinDistance,
                                                     maxDistance: pillSpotMaxDistance) {
                    wanted.insert(other.number)
                }
            }
        }
        return pickTargetPill(includeLive: true, relaxed: true) {
            wanted.contains($0.number)
        }
    }

    /// Returns true when the tank can take another pillbox that is more than
    /// `Parameters.pillChoice.guardLead` tiles nearer than `pill`. The drive across
    /// the map to a pillbox costs more than the pillbox next door.
    func hasMuchNearerPill(than pill: PillInfo) -> Bool {
        let lead = Parameters.pillChoice.guardLead
        guard lead >= 0, let other = pickTargetPill(includeLive: true) else { return false }
        return other.pos.floatDistance(to: tankTile) + lead < pill.pos.floatDistance(to: tankTile)
    }

    /// Returns a live hostile pillbox to shoot through heavy cover, or nil
    /// when there is none. Use this when the tank has no other goal: it adds
    /// each pillbox that the tank had no way to shoot to `pillMemory.heavyCover`.
    func heavyCoverPillTarget() -> PillInfo? {
        guard pillHeavyCoverShellsLimit > pillCoverShellsLimit, enemiesAreFar else { return nil }
        let closed = world.pills.filter {
            $0.ownership == .hostile && $0.armorLevel > 0 && !pillMemory.heavyCover.contains($0.number)
                && attackWay(for: $0, near: tankTile) == nil
        }
        guard !closed.isEmpty else { return nil }
        for pill in closed {
            pillMemory.heavyCover.insert(pill.number)
            pillMemory.attackWays[pill.number] = nil
        }
        return pickTargetPill(includeLive: true)
    }

    /// Returns the nearest hostile pillbox with `damagedPillArmour` armour or
    /// less within `damagedPillDistance` tiles that the tank can finish
    /// with its armour and shells. Throws when there is none.
    func damagedPillTarget() throws(GoalSkip) -> PillInfo {
        // The attack itself refuses a tank with too little armour. The tank
        // needs the shells to finish the pillbox. A pillbox whose attack the
        // tank abandoned waits as for any target.
        guard Parameters.pillChoice.damagedPillsFirst else { throw .off }
        guard stocks.armour > Int32(pillAttackMinArmour) - 10 else { throw GoalSkip("too little armour") }
        let nearest = world.pills
            .filter { $0.ownership == .hostile && $0.armorLevel > 0 && $0.armorLevel <= damagedPillArmour
                && $0.pos.floatDistance(to: tankTile) <= damagedPillDistance
                && stocks.shells >= Int32($0.armorLevel) + Int32(kLowShellsThreshold) + 2
                && !pillMemory.paused.isPaused($0.pos, at: tickCount)
                && canFinish($0, interval: PillHeatTracker.calmInterval) }
            .min { $0.pos.floatDistance(to: tankTile) < $1.pos.floatDistance(to: tankTile) }
        guard let nearest else { throw GoalSkip("no damaged pillbox near that the tank can finish") }
        return nearest
    }

    /// Returns the pillbox that the tank last attacked, when the tank can go
    /// straight back in behind walls: the pillbox is near and alive, the tank
    /// has at least 20 armour, the shells to finish it and the trees for the
    /// walls (or forest round the pillbox), and it went back in fewer than
    /// `Parameters.walls.wallReturn` times since it last filled up. Returns nil
    /// otherwise.
    func wallReturnTarget() -> PillInfo? {
        let limit = Int(Parameters.walls.wallReturn)
        if stocks.armour >= Int32(kMaxArmor) - 2 { pillMemory.wallReturns.removeAll() }
        guard limit > 0, let number = pillMemory.lastAttacked, gameState.builder != .dead,
              stocks.armour >= 20, (pillMemory.wallReturns[number] ?? 0) < limit,
              let pill = world.pills.first(where: { $0.number == number }),
              pill.ownership == .hostile, pill.armorLevel > 0,
              pill.pos.floatDistance(to: tankTile) <= 15,
              stocks.shells >= Int32(pill.armorLevel) + Int32(kLowShellsThreshold) + 2,
              isOutOfPillFire else { return nil }
        let forest = (-2...2).flatMap { dy in (-2...2).map { dx in TilePos(x: pill.pos.x + dx, y: pill.pos.y + dy) } }
            .filter { world.isForestTile(at: $0) }.count
        guard stocks.trees >= Int32(2 * wallTakeWalls) || (Parameters.walls.forestLanes > 0 && forest >= 6)
        else { return nil }
        return pill
    }

    /// Returns a live pillbox of an enemy player in range of a hostile base
    /// to attack, or nil when the tank has no hostile base to take or no such
    /// pillbox is ready to attack. The brain attacks a hostile base only when
    /// no live hostile pillbox covers it, so without this a player whose
    /// pillboxes cover all of their bases keeps them. A neutral pillbox that
    /// is ready to attack comes first, and then this returns nil: it has no
    /// pillbox of its own side next to it and no tank of an owner near, so it
    /// is an easier target. The last goal takes it (`pickTargetPill`).
    func siegePillTarget() -> PillInfo? {
        let guarded = world.hostileBases.filter { !world.pillsInRange($0.pos).isEmpty }
        guard !guarded.isEmpty else { return nil }
        if pickTargetPill(includeLive: true,
                          where: { $0.owner < 0 && $0.armorLevel > 0 }) != nil {
            return nil
        }
        return pickTargetPill(includeLive: true) { pill in
            pill.armorLevel > 0 && pill.owner >= 0
                && guarded.contains { $0.pos.floatDistance(to: pill.pos) <= WorldModel.pillRange }
        }
    }

    /// Returns the cheapest way to get a firing spot for `pill`, or nil when
    /// there is none: a plain spot, a spot behind cover that the shells clear,
    /// or a spot behind walls that the builder builds. The brain keeps the
    /// answer for `attackWayCacheSteps` steps.
    func attackWay(for pill: PillInfo, near tankTile: TilePos) -> PillAttackWay? {
        if let cached = pillMemory.attackWays[pill.number], tickCount - cached.tick < attackWayCacheSteps {
            return cached.way
        }
        let way: PillAttackWay?
        if let spot = attackSpot(for: pill, near: tankTile) {
            way = spot.coverShells == 0 ? .plain : .throughCover(shells: spot.coverShells)
        } else if enemiesAreFar, gameState.builder != .dead,
                  let take = world.wallTake(at: pill, near: tankTile, minDistance: pillSpotMinDistance,
                                            maxDistance: pillSpotMaxDistance, wallCount: wallTakeWalls) {
            way = .behindWalls(trees: world.treesLeft(for: take))
        } else {
            way = nil
        }
        pillMemory.attackWays[pill.number] = (tickCount, way)
        return way
    }

    /// Returns the tile from which the tank shoots `pill`: a plain firing
    /// spot, or when there is none, a tile where the forest and the walls on
    /// the line of fire take at most `pillCoverShellsLimit` shells, or
    /// `pillHeavyCoverShellsLimit` for a pillbox of `pillMemory.heavyCover`. The
    /// shells of the tank and of the pillbox clear that cover.
    func attackSpot(for pill: PillInfo, near tankTile: TilePos) -> CoveredSpot? {
        // A spot with a fast way out and a safe retreat comes first, then a
        // spot with a fast way out, then a spot on fast ground.
        if let plain = (Parameters.sorties.safeRetreats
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
}
