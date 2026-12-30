//
//  BaseCollectorBrain+Phases.swift
//  Standard Autopilot
//
//  Plays a game with opponents in phases: take a few home bases, cover them
//  with pillboxes, and then expand.
//

import Foundation
import BoloKit

/// The plan of a game in phases: the home bases of the player, and what the
/// brain does about them now.
struct PhasePlan {
    enum Phase: String {
        /// Take neutral bases near each other until the home is complete.
        case settle
        /// Take pillboxes and put them down so that they cover the home.
        case secure
        /// Take other bases. The home is covered.
        case expand
    }

    var phase: Phase = .settle
    /// The numbers of the home bases.
    var home: Set<Int> = []
    /// The step at which the phase began.
    var startStep = 0
    /// The step before which the brain does not secure the home again,
    /// because it took too long.
    var securePausedUntil = 0
    /// The step of the last drive to refuel for a pillbox that covers the
    /// home.
    var lastRefuelStep = -Int.max / 2
    /// The refuel drives of the last minute to each base, by number: the step
    /// of the first one and their count.
    var refuelDrives: [Int: (since: Int, count: Int)] = [:]
    /// The home base where the tank waits for the builder to put a pillbox
    /// down, with the step at which the wait began.
    var placementWait: (base: Int, step: Int)?
}

extension BaseCollectorBrain {

    /// The tiles that each tile of distance from the home adds to the cost of
    /// a neutral base while the brain settles.
    var homeSpreadCost: Float { 1 }
    /// The tiles by which a free pillbox near a neutral base makes the base
    /// cheaper while the brain settles, for at most `settlePillMost` pillboxes.
    var settlePillBonus: Float { 4 }
    var settlePillMost: Int { 2 }
    /// The distance in tiles from a home base within which a pillbox is near
    /// it. The brain takes these pillboxes first.
    var homePillReach: Float { 35 }
    /// The steps between two drives to refuel for a pillbox that covers the
    /// home: a minute. A home base can be empty when the tank arrives.
    var secureRefuelPause: Int { 3000 }
    /// The most drives to one base to refuel for a pillbox in a
    /// `secureRefuelPause`.
    var secureRefuelDrives: Int { 3 }
    /// The steps for which the tank waits on a home base for its builder to
    /// put a pillbox down: 20 seconds.
    var placementWaitSteps: Int { 1000 }

    /// True when the brain plays in phases (`TakeParameters.homeBases`) and
    /// an opponent is in the game.
    var playsPhases: Bool { TakeParameters.active.homeBases > 0 && world.hasOpponents }

    /// True while the brain covers its home bases with pillboxes.
    var isSecuringHome: Bool { playsPhases && phasePlan.phase == .secure }

    /// The home bases that the player holds.
    var heldHomeBases: [BaseInfo] { world.friendlyBases.filter { phasePlan.home.contains($0.number) } }

    /// The home bases that the player holds and that no live friendly
    /// pillbox covers.
    var openHomeBases: [BaseInfo] { heldHomeBases.filter { !isDefended($0) } }

    /// Updates the home bases and the phase. Call this before the brain
    /// chooses a goal.
    func updatePhase(tankTile: TilePos) {
        guard playsPhases else { return }
        let wanted = Int(TakeParameters.active.homeBases)
        // A lost base leaves the home, and the nearest held base takes its
        // place.
        var home = heldHomeBases
        while home.count < wanted {
            let others = world.friendlyBases.filter { base in !home.contains { $0.number == base.number } }
            guard let next = others.min(by: { homeDistance($0, home: home, tankTile: tankTile)
                                            < homeDistance($1, home: home, tankTile: tankTile) }) else { break }
            home.append(next)
        }
        var covered = home.filter(isDefended).count
        var needed = min(home.count, Int(TakeParameters.active.homeCover))
        if TakeParameters.active.growHome > 0 {
            // Each held base next to the covered home joins it, so the player
            // goes on until all its bases are covered.
            while covered >= needed, home.count >= wanted,
                  let next = world.friendlyBases.filter({ base in !home.contains { $0.number == base.number } })
                    .min(by: { homeDistance($0, home: home, tankTile: tankTile)
                                < homeDistance($1, home: home, tankTile: tankTile) }) {
                home.append(next)
                needed = home.count
                covered = home.filter(isDefended).count
            }
        }
        phasePlan.home = Set(home.map(\.number))
        let next: PhasePlan.Phase
        // The player knows only the bases that it has seen, so it also
        // looks for more.
        let findsMore = hasUnseenTargetsToFind || world.neutralBases.contains { unreachableTargets[$0.pos] == nil }
        // The race: the bases that nobody holds go to the first tank there.
        // Without such a base there is nothing to race for: a raid on an
        // enemy base is not a race. The player looks for unseen bases only
        // while it knows no enemy base, because a raid comes before a search.
        let basesLeft = TakeParameters.active.raceEndsWithBases > 0
            ? world.neutralBases.contains { unreachableTargets[$0.pos] == nil }
                || world.unseenBases > 0 && !reachableMapSeen
                    && !world.hostileBases.contains { unreachableTargets[$0.pos] == nil }
            : findsMore
        let races = Float(tickCount) < TakeParameters.active.raceMinutes * 60 * Float(kTicksPerSec)
            && basesLeft
        if home.count < wanted && findsMore || races {
            next = .settle
        } else if home.isEmpty || covered >= needed || tickCount < phasePlan.securePausedUntil {
            next = .expand
        } else if phasePlan.phase == .secure, TakeParameters.active.secureMinutes > 0,
                  tickCount - phasePlan.startStep > secureSteps {
            phasePlan.securePausedUntil = tickCount + secureSteps
            next = .expand
        } else {
            next = .secure
        }
        guard next != phasePlan.phase else { return }
        NSLog("[Brain] Phase %@ after %@: %d home bases, %d of them covered, %d bases held", next.rawValue,
              phasePlan.phase.rawValue, home.count, covered, world.friendlyBases.count)
        phasePlan.phase = next
        phasePlan.startStep = tickCount
    }

    /// The steps after which the brain stops securing the home for as long
    /// again.
    private var secureSteps: Int { Int(TakeParameters.active.secureMinutes * 60) * kTicksPerSec }

    /// Returns the distance from `base` to the nearest base of `home`, or to
    /// the tank when `home` is empty.
    private func homeDistance(_ base: BaseInfo, home: [BaseInfo], tankTile: TilePos) -> Float {
        home.map { $0.pos.floatDistance(to: base.pos) }.min() ?? base.pos.floatDistance(to: tankTile)
    }

    /// Returns the tiles to add to the cost of the neutral `base` while the
    /// brain settles: more for a base far from the home, and less for one with
    /// pillboxes near it that do not cover it. Returns 0 in the other phases,
    /// and in a race for bases (`TakeParameters.raceMinutes`), where only the
    /// drive counts.
    func settleCost(of base: BaseInfo) -> Float {
        guard playsPhases, phasePlan.phase == .settle, TakeParameters.active.raceMinutes == 0 else { return 0 }
        let spread = heldHomeBases.map { $0.pos.floatDistance(to: base.pos) }.min() ?? 0
        let pills = world.pills.filter {
            let away = $0.pos.floatDistance(to: base.pos)
            return $0.ownership == .hostile && away > WorldModel.pillRange && away <= 2.5 * WorldModel.pillRange
        }.count
        return homeSpreadCost * spread - settlePillBonus * Float(min(pills, settlePillMost))
    }

    /// Returns the home base without cover where the tank puts a carried
    /// pillbox down, the nearest first, or nil when there is none, or when
    /// the tank cannot put a pillbox down.
    func homeDeliveryBase(tankTile: TilePos) -> BaseInfo? {
        guard isSecuringHome, canPlacePill else { return nil }
        let fort = fortBase(near: tankTile)
        return openHomeBases
            .filter { world.pillsThreatening($0.pos).isEmpty && unreachableTargets[$0.pos] == nil
                && pillSpot(around: $0, fort: fort) != nil }
            .min { $0.pos.floatDistance(to: tankTile) < $1.pos.floatDistance(to: tankTile) }
    }

    /// Returns true while the tank waits on the home base `base` for the
    /// builder to put a carried pillbox down. After `placementWaitSteps` the
    /// brain gives the base up for a while.
    func waitsForHomePill(on base: BaseInfo, tankTile: TilePos) -> Bool {
        guard tankTile == base.pos, homeDeliveryBase(tankTile: tankTile)?.number == base.number else {
            phasePlan.placementWait = nil
            return false
        }
        guard let wait = phasePlan.placementWait, wait.base == base.number else {
            phasePlan.placementWait = (base.number, tickCount)
            return true
        }
        guard tickCount - wait.step > placementWaitSteps else { return true }
        NSLog("[Brain] The builder put no pillbox down at the home base at (%d, %d)", base.pos.x, base.pos.y)
        phasePlan.placementWait = nil
        unreachableTargets[base.pos] = tickCount
        return false
    }

    /// Returns true when the tank keeps its carried pillboxes on the covered
    /// `base`, because a home base without cover or an advance to an enemy
    /// base needs them.
    func savesPillsForHome(on base: BaseInfo, tankTile: TilePos) -> Bool {
        if savesPillForAdvance(on: base, tankTile: tankTile) { return true }
        guard isSecuringHome, isDefended(base) || !phasePlan.home.contains(base.number) else { return false }
        return homeDeliveryBase(tankTile: tankTile) != nil
    }

    /// The tiles within which the tank takes a carried pillbox to an enemy
    /// base, and the tiles between that pillbox and the base.
    var forwardReach: Float { 40 }
    var forwardPillDistance: Int { 3 }
    /// The steps after which the tank gives up the base that its forward
    /// pillbox covers: a minute.
    var forwardBaseSteps: Int { 3000 }

    /// Starts the next step of an advance: take the enemy base that a forward
    /// pillbox covers, or carry a pillbox to the next enemy base. Returns
    /// false when `TakeParameters.forwardPills` is off, or when no advance is
    /// possible now.
    func startForwardGoal(gameState: GSRobotGameState, tankTile: TilePos) -> Bool {
        guard TakeParameters.active.forwardPills > 0, playsPhases, phasePlan.phase != .settle else { return false }
        if let forward = forwardBase {
            if let base = world.base(at: forward.pos), base.ownership == .hostile, posture.attacksBases,
               unreachableTargets[base.pos] == nil, tickCount - forward.step <= forwardBaseSteps,
               stocks.shells > Int32(kLowShellsThreshold) {
                noteRule("forwardRaid")
                targetBase = base
                planPathToTarget(from: tankTile, to: base.pos, breakWalls: true)
                state = .navigatingToBase
                return true
            }
            forwardBase = nil
        }
        guard let plan = forwardPlan(gameState: gameState, tankTile: tankTile) else { return false }
        NSLog("[Brain] Forward: a pillbox at (%d, %d) for the enemy base at (%d, %d)", plan.spot.x, plan.spot.y,
              plan.base.x, plan.base.y)
        noteRule("forwardPill")
        spike = plan
        currentPath = nil
        replanCounter = replanInterval
        state = .spiking
        return true
    }

    /// Returns the shells that the tank needs to shoot the enemy base `base`
    /// open.
    private func raidShells(for base: BaseInfo) -> Float {
        let armour = hostileArmour.armour(of: base.number, at: gameTick) ?? BaseArmourEstimates.maxArmour
        return max(0, armour - BaseArmourEstimates.blockingArmour) / BaseArmourEstimates.hitDamage
    }

    /// Returns the enemy bases within `forwardReach` that the tank can put a
    /// pillbox beside: no live enemy pillbox covers them, and no visible enemy
    /// tank is near them.
    private func advanceBases(tankTile: TilePos) -> [BaseInfo] {
        world.hostileBases.filter { base in
            unreachableTargets[base.pos] == nil && !isContested(base) && world.pillsInRange(base.pos).isEmpty
                && base.pos.floatDistance(to: tankTile) <= forwardReach
                && !world.enemyTanks.contains { distance($0.position, base.pos.vec2f) <= raidGuardTiles }
        }
    }

    /// Returns true when the tank refuels on the covered `base` with a
    /// pillbox for an enemy base, so the builder does not put it down here.
    private func savesPillForAdvance(on base: BaseInfo, tankTile: TilePos) -> Bool {
        TakeParameters.active.forwardPills > 0 && playsPhases && phasePlan.phase != .settle && isDefended(base)
            && Float(defendedBases.count) >= TakeParameters.active.forwardPills
            && !advanceBases(tankTile: tankTile).isEmpty
    }

    /// Returns the plan to put a carried pillbox down beside the enemy base
    /// with the lowest raid cost, or nil. The player covers enough of its own
    /// bases, no live enemy pillbox covers the enemy base, no visible enemy
    /// tank is near it, and the tank has the shells to take the base.
    private func forwardPlan(gameState: GSRobotGameState, tankTile: TilePos) -> SpikePlan? {
        guard gameState.tankpillcount > 0, gameState.tanktrees >= pillTrees, gameState.builderstate == 1,
              Float(defendedBases.count) >= TakeParameters.active.forwardPills else { return nil }
        let bases = advanceBases(tankTile: tankTile).filter { Float(stocks.shells) > raidShells(for: $0) + 2 }
            .sorted { raidCost($0, from: tankTile) < raidCost($1, from: tankTile) }
        for base in bases.prefix(3) {
            var best: (plan: SpikePlan, cost: Float)?
            for dy in -forwardPillDistance...forwardPillDistance {
                for dx in -forwardPillDistance...forwardPillDistance {
                    let spot = TilePos(x: base.pos.x + dx, y: base.pos.y + dy)
                    let away = spot.floatDistance(to: base.pos)
                    guard away >= 1.5, away <= Float(forwardPillDistance), (failedSpikes[spot] ?? 0) <= tickCount,
                          world.canPlacePill(at: spot), !world.pills.contains(where: { $0.pos == spot }),
                          !world.pillBlocksPassage(at: spot),
                          let stand = spikeStand(for: spot, tankTile: tankTile) else { continue }
                    let cost = stand.floatDistance(to: tankTile) + stand.floatDistance(to: spot)
                    if best == nil || cost < best!.cost {
                        best = (SpikePlan(target: nil, base: base.pos, spot: spot, stand: stand, startTick: tickCount), cost)
                    }
                }
            }
            if let best { return best.plan }
        }
        return nil
    }

    /// The tiles from an enemy base within which a visible enemy tank
    /// protects it from a quick raid.
    var raidGuardTiles: Float { 12 }

    /// Returns the cost in tiles of a quick raid from `tankTile` on `base`:
    /// more for a base far from the home (`TakeParameters.frontierTiles`).
    func raidCost(_ base: BaseInfo, from tankTile: TilePos) -> Float {
        let border = heldHomeBases.map { $0.pos.floatDistance(to: base.pos) }.min() ?? 0
        return hostileTargetCost(base, from: tankTile) + TakeParameters.active.frontierTiles * border
    }

    /// Returns the cheapest enemy base for a quick raid, or nil: one with an
    /// estimated armour of `TakeParameters.cheapRaidArmour` or less, within
    /// `TakeParameters.cheapRaidTiles` tiles, that no live enemy pillbox
    /// covers and that no visible enemy tank is near.
    func cheapRaid(tankTile: TilePos) -> BaseInfo? {
        let limit = TakeParameters.active.cheapRaidArmour
        // A tank that carries pillboxes does not attack a base.
        guard limit > 0, posture.attacksBases else { return nil }
        let reach = TakeParameters.active.cheapRaidTiles
        return world.hostileBases.filter { base in
            let armour = hostileArmour.armour(of: base.number, at: gameTick) ?? BaseArmourEstimates.maxArmour
            return armour <= limit && Float(stocks.shells) > raidShells(for: base) + 2
                && unreachableTargets[base.pos] == nil && !isContested(base) && world.pillsInRange(base.pos).isEmpty
                && base.pos.floatDistance(to: tankTile) <= reach
                && !world.enemyTanks.contains { distance($0.position, base.pos.vec2f) <= raidGuardTiles }
        }.min { raidCost($0, from: tankTile) < raidCost($1, from: tankTile) }
    }

    /// Starts the next goal that covers the home: put a carried pillbox down,
    /// attack a pillbox, or refuel for one. A neutral base within
    /// `nearBaseTiles` comes before an attack. Returns false when the brain
    /// does not secure its home, or when no such goal exists now.
    /// - Parameter target: The base that the tank would go to otherwise.
    func startSecureGoal(before target: BaseInfo?, gameState: GSRobotGameState, tankTile: TilePos) -> Bool {
        if startForwardGoal(gameState: gameState, tankTile: tankTile) { return true }
        guard isSecuringHome else { return false }
        if let base = homeDeliveryBase(tankTile: tankTile) {
            NSLog("[Brain] Taking %d pillboxes to the home base at (%d, %d)", stocks.pills, base.pos.x, base.pos.y)
            noteRule("homeDelivery")
            refuelBase = base
            replanCounter = replanInterval
            state = tankTile == base.pos ? .refueling : .retreatingToRefuel
            return true
        }
        if let target, target.ownership == .neutral, target.pos.floatDistance(to: tankTile) <= nearBaseTiles { return false }
        let open = openHomeBases
        let pill = pickTargetPill(tankTile: tankTile, gameState: gameState, includeLive: true, where: { pill in
            open.contains { $0.pos.floatDistance(to: pill.pos) <= self.homePillReach }
        }) ?? pickTargetPill(tankTile: tankTile, gameState: gameState, includeLive: true)
        let pillComesFirst = pill.map { TakeParameters.active.readyPillsFirst > 0
            || TakeParameters.active.openingPillsFirst > 0 && opensBase($0) } ?? false
        if !(pillComesFirst && readyToAttackPills),
           let raid = cheapRaid(tankTile: tankTile) {
            NSLog("[Brain] Quick raid on the enemy base at (%d, %d): about %.0f armour, no enemy tank near", raid.pos.x,
                  raid.pos.y, hostileArmour.armour(of: raid.number, at: gameTick) ?? BaseArmourEstimates.maxArmour)
            noteRule("cheapRaid")
            targetBase = raid
            planPathToTarget(from: tankTile, to: raid.pos, breakWalls: true)
            state = .navigatingToBase
            return true
        }
        if let pill {
            NSLog("[Brain] Pillbox %d to cover the home: %d home bases without cover", pill.number, open.count)
            noteRule("securePill")
            startLivePillAttack(pill, gameState: gameState, tankTile: tankTile)
            return true
        }
        // A tank with too few shells or too little armour for an attack goes to
        // a base that gives it enough. Below the stocks for an attack it can
        // do nothing else for the home.
        if let base = readyingBase(near: tankTile) {
            startSecureRefuel(at: base, tankTile: tankTile)
            return true
        }
        guard !readyToAttackPills, world.pills.contains(where: { $0.ownership == .hostile && $0.armorLevel > 0 }),
              tickCount - phasePlan.lastRefuelStep > secureRefuelPause,
              let base = givingRefuelBase(near: tankTile) else { return false }
        // A neutral base is full, so a nearer one serves the tank better, and
        // it adds shells to the player's supply.
        if let target, target.ownership == .neutral,
           baseTargetCost(target, from: tankTile) <= base.pos.floatDistance(to: tankTile) { return false }
        startSecureRefuel(at: base, tankTile: tankTile)
        return true
    }

    /// True when the tank refuels for a pillbox attack
    /// (`TakeParameters.readyRefuel`): it covers its home, lacks the stocks
    /// for an attack, and a live hostile pillbox is left.
    var refuelsForAttack: Bool {
        TakeParameters.active.readyRefuel > 0 && isSecuringHome && !readyToAttackPills
            && world.pills.contains { $0.ownership == .hostile && $0.armorLevel > 0 }
    }

    /// Returns true when the estimated stocks of `base` fill the tank to the
    /// stocks for a pillbox attack.
    func readies(_ base: BaseInfo) -> Bool {
        // The estimate can be wrong, and the way can be blocked, so after
        // some drives in vain the base does not count for a while.
        if let drives = phasePlan.refuelDrives[base.number], drives.count >= secureRefuelDrives,
           tickCount - drives.since <= secureRefuelPause { return false }
        let stock = stocksOf(base, at: gameTick)
        return Float(stocks.shells) + stock.shells >= Float(pillAttackMinShells)
            && Float(stocks.armour) + stock.armour >= Float(pillAttackMinArmour)
    }

    /// Returns the base with the lowest refuel cost that readies the tank for
    /// a pillbox attack, or nil when the tank does not refuel for one or no
    /// base has enough. The base under the tank does not count.
    func readyingBase(near tankTile: TilePos) -> BaseInfo? {
        guard refuelsForAttack else { return nil }
        return rankedRefuelBases(near: tankTile).first { $0.base.pos != tankTile && readies($0.base) }?.base
    }

    /// Sends the tank to `base` to refuel for a pillbox attack.
    private func startSecureRefuel(at base: BaseInfo, tankTile: TilePos) {
        phasePlan.lastRefuelStep = tickCount
        var drives = phasePlan.refuelDrives[base.number] ?? (tickCount, 0)
        if tickCount - drives.since > secureRefuelPause { drives = (tickCount, 0) }
        drives.count += 1
        phasePlan.refuelDrives[base.number] = drives
        NSLog("[Brain] Refuelling for a pillbox to cover the home: %d armour and %d shells", stocks.armour, stocks.shells)
        noteRule("secureRefuel")
        refuelBase = base
        replanCounter = replanInterval
        state = tankTile == base.pos ? .refueling : .retreatingToRefuel
    }
}
