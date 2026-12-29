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
        phasePlan.home = Set(home.map(\.number))

        let covered = home.filter(isDefended).count
        let needed = min(home.count, Int(TakeParameters.active.homeCover))
        let next: PhasePlan.Phase
        // The player knows only the bases that it has seen, so it also
        // looks for more.
        let findsMore = hasUnseenTargetsToFind || world.neutralBases.contains { unreachableTargets[$0.pos] == nil }
        if home.count < wanted, findsMore {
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
    /// pillboxes near it that do not cover it. Returns 0 in the other phases.
    func settleCost(of base: BaseInfo) -> Float {
        guard playsPhases, phasePlan.phase == .settle else { return 0 }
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
    /// `base`, because a home base without cover needs them.
    func savesPillsForHome(on base: BaseInfo, tankTile: TilePos) -> Bool {
        guard isSecuringHome, isDefended(base) || !phasePlan.home.contains(base.number) else { return false }
        return homeDeliveryBase(tankTile: tankTile) != nil
    }

    /// Starts the next goal that covers the home: put a carried pillbox down,
    /// attack a pillbox, or refuel for one. A neutral base within
    /// `nearBaseTiles` comes before an attack. Returns false when the brain
    /// does not secure its home, or when no such goal exists now.
    /// - Parameter target: The base that the tank would go to otherwise.
    func startSecureGoal(before target: BaseInfo?, gameState: GSRobotGameState, tankTile: TilePos) -> Bool {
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
        if let pill {
            NSLog("[Brain] Pillbox %d to cover the home: %d home bases without cover", pill.number, open.count)
            noteRule("securePill")
            startLivePillAttack(pill, gameState: gameState, tankTile: tankTile)
            return true
        }
        guard !readyToAttackPills, world.pills.contains(where: { $0.ownership == .hostile && $0.armorLevel > 0 }),
              tickCount - phasePlan.lastRefuelStep > secureRefuelPause,
              let base = givingRefuelBase(near: tankTile) else { return false }
        // A neutral base is full, so a nearer one serves the tank better, and
        // it adds shells to the player's supply.
        if let target, target.ownership == .neutral,
           baseTargetCost(target, from: tankTile) <= base.pos.floatDistance(to: tankTile) { return false }
        phasePlan.lastRefuelStep = tickCount
        NSLog("[Brain] Refuelling for a pillbox to cover the home: %d armour and %d shells", stocks.armour, stocks.shells)
        noteRule("secureRefuel")
        refuelBase = base
        replanCounter = replanInterval
        state = tankTile == base.pos ? .refueling : .retreatingToRefuel
        return true
    }
}
