//
//  TravisBrain+Goals.swift
//  Travis
//
//  The choice of the next goal: an ordered list of rules.
//

import Foundation
import BoloKit

/// The facts of one choice of a goal, which every goal rule gets.
struct GoalScan {
    let cmd: GSRobotCommandState
    let gameState: GSRobotGameState
    let tankTile: TilePos
    /// The best base to take, or nil when there is none.
    let target: BaseInfo?

    /// True when the best base to take is not a neutral base, or when there
    /// is none. Neutral bases come before most work on pillboxes.
    var hasNoNeutralTarget: Bool { target?.ownership != .neutral }

    /// The best base to take, when it is a hostile base.
    var hostileTarget: BaseInfo? { target?.ownership == .hostile ? target : nil }
}

/// A rule that starts one kind of goal when the goal fits the situation.
///
/// To add a goal, write a method that starts it and returns true when it
/// did, and put the rule at its rank in `TravisBrain.goalRules`.
struct GoalRule {
    /// The name of the rule, for people who read the list.
    let name: String
    /// Returns true when the rule started its goal. A rule that returns false
    /// leaves the goal of the brain unchanged.
    let start: (TravisBrain) -> (GoalScan) -> Bool
}

extension TravisBrain {

    /// The goal rules, the most important first. The first rule that starts
    /// a goal ends the choice. The last rule always starts one.
    static let goalRules: [GoalRule] = [
        GoalRule(name: "refuel an empty tank", start: TravisBrain.startEmptyRefuelGoal),
        GoalRule(name: "refuel behind walls", start: TravisBrain.startShelterGoal),
        GoalRule(name: "trees for a goal", start: TravisBrain.startTreesForGoal),
        GoalRule(name: "tree stock", start: TravisBrain.startTreeStockGoal),
        GoalRule(name: "near dead pillbox", start: TravisBrain.startNearDeadPillGoal),
        GoalRule(name: "back in behind walls", start: TravisBrain.startWallReturnGoal),
        GoalRule(name: "damaged pillbox", start: TravisBrain.startDamagedPillGoal),
        GoalRule(name: "repair trip", start: TravisBrain.startRepairTripGoal),
        GoalRule(name: "secure the home", start: TravisBrain.startSecureHomeGoal),
        GoalRule(name: "spike", start: TravisBrain.startSpikeGoal),
        GoalRule(name: "siege", start: TravisBrain.startSiegeGoal),
        GoalRule(name: "refuel for the siege", start: TravisBrain.startSiegeRefuelGoal),
        GoalRule(name: "deliver pillboxes", start: TravisBrain.startPillDeliveryGoal),
        GoalRule(name: "pillbox for the fort", start: TravisBrain.startFortPillGoal),
        GoalRule(name: "pillbox before another base", start: TravisBrain.startRatioPillGoal),
        GoalRule(name: "refuel before another base", start: TravisBrain.startRatioRefuelGoal),
        GoalRule(name: "focus on pillboxes", start: TravisBrain.startFocusPillGoal),
        GoalRule(name: "pillbox near a held base", start: TravisBrain.startHomePillGoal),
        GoalRule(name: "pillbox before a raid", start: TravisBrain.startPillsFirstGoal),
        GoalRule(name: "refuel before a raid", start: TravisBrain.startPillsFirstRefuelGoal),
        GoalRule(name: "take a base", start: TravisBrain.startBaseGoal),
        GoalRule(name: "dead pillbox", start: TravisBrain.startDeadPillGoal),
        GoalRule(name: "boat to a base", start: TravisBrain.startBoatForBaseGoal),
        GoalRule(name: "pillbox that guards a hostile base", start: TravisBrain.startSiegePillGoal),
        GoalRule(name: "park for shells", start: TravisBrain.startParkForShellsGoal),
        GoalRule(name: "find unseen targets", start: TravisBrain.startExploreUnseenGoal),
        GoalRule(name: "pillbox that covers a friendly base", start: TravisBrain.startGuardPillGoal),
        GoalRule(name: "live pillbox", start: TravisBrain.startLivePillGoal),
        GoalRule(name: "pillbox behind heavy cover", start: TravisBrain.startHeavyCoverPillGoal),
        GoalRule(name: "refuel for a pillbox", start: TravisBrain.startRefuelForPillGoal),
        GoalRule(name: "revisit", start: TravisBrain.startRevisitGoal),
        GoalRule(name: "park", start: TravisBrain.startParkGoal)
    ]

    /// Starts the goal of the first rule that fits.
    func startGoal(for scan: GoalScan) {
        for rule in Self.goalRules where rule.start(self)(scan) { return }
    }

    /// Sends the tank to refuel, or to put pillboxes down, at `base`.
    func startRefuel(at base: BaseInfo, tankTile: TilePos) {
        refuel.base = base
        route.planSoon()
        state = tankTile == base.pos ? .refueling : .retreatingToRefuel
    }

    // MARK: - Supplies

    private func startEmptyRefuelGoal(_ scan: GoalScan) -> Bool {
        startEmptyRefuel(before: scan.target, tankTile: scan.tankTile)
    }

    private func startShelterGoal(_ scan: GoalScan) -> Bool {
        needsShelter(tankTile: scan.tankTile) && startShelterRefuel(gameState: scan.gameState, tankTile: scan.tankTile)
    }

    /// Gets the trees that a pillbox attack or the placement of carried
    /// pillboxes needs.
    private func startTreesForGoal(_ scan: GoalScan) -> Bool {
        guard startTreeTripForPills(gameState: scan.gameState, tankTile: scan.tankTile)
                || startTreeRefill(gameState: scan.gameState, tankTile: scan.tankTile) else { return false }
        noteRule("treesForGoal")
        return true
    }

    private func startTreeStockGoal(_ scan: GoalScan) -> Bool {
        guard startTreeStockTrip(gameState: scan.gameState, tankTile: scan.tankTile) else { return false }
        noteRule("treeStock")
        return true
    }

    // MARK: - Weak and damaged pillboxes

    private func startNearDeadPillGoal(_ scan: GoalScan) -> Bool {
        guard let pill = nearDeadPill(tankTile: scan.tankTile) else { return false }
        NSLog("[Brain] Dead pillbox %d near — picking it up", pill.number)
        noteRule("nearDeadPill")
        startPillAttack(pill)
        return true
    }

    /// Goes back to a pillbox behind walls. There the tank takes few hits, so
    /// it goes in with the armour it has, and does not drive far to refuel
    /// first.
    private func startWallReturnGoal(_ scan: GoalScan) -> Bool {
        guard let pill = wallReturnTarget(tankTile: scan.tankTile, gameState: scan.gameState) else { return false }
        NSLog("[Brain] Back to pillbox %d behind walls instead of refuelling: the tank has %d armour and %d shells, the pillbox %d armour",
              pill.number, scan.gameState.tankarmor, scan.gameState.tankshells, pill.armorLevel)
        pillMemory.wallReturns[pill.number, default: 0] += 1
        noteRule("wallReturn")
        startPillAttack(pill)
        pillAttack?.wantsWalls = true
        return true
    }

    /// Finishes a damaged pillbox. Another tank can take it with a few shells
    /// once it is cool.
    private func startDamagedPillGoal(_ scan: GoalScan) -> Bool {
        guard let pill = damagedPillTarget(tankTile: scan.tankTile, gameState: scan.gameState) else { return false }
        NSLog("[Brain] Damaged pillbox %d (armour %d) first", pill.number, pill.armorLevel)
        noteRule("damagedPill")
        startPillAttack(pill)
        return true
    }

    /// Drives near a badly damaged friendly pillbox, so that the builder
    /// repairs it. It falls to an enemy tank with a few shells.
    private func startRepairTripGoal(_ scan: GoalScan) -> Bool {
        guard let pill = repairTripTarget(tankTile: scan.tankTile, gameState: scan.gameState) else { return false }
        NSLog("[Brain] Driving to repair pillbox %d (armour %d)", pill.number, pill.armorLevel)
        repairs.lastTrips[pill.number] = tickCount
        noteRule("repairTrip")
        repairs.trip = (pill.number, tickCount)
        route.restart()
        state = .repairingPill
        return true
    }

    // MARK: - The home, forts and sieges

    /// Gives the home bases their pillboxes, before the player expands.
    private func startSecureHomeGoal(_ scan: GoalScan) -> Bool {
        startSecureGoal(before: scan.target, gameState: scan.gameState, tankTile: scan.tankTile)
    }

    private func startSpikeGoal(_ scan: GoalScan) -> Bool {
        guard let plan = spikePlan(tankTile: scan.tankTile, gameState: scan.gameState) else { return false }
        NSLog("[Brain] Spike for pillbox %d of player %d: a pillbox at (%d, %d) shoots through it at the base at (%d, %d)",
              plan.target ?? -1, plan.target.flatMap { world.pill(number: $0)?.owner } ?? -1, plan.spot.x, plan.spot.y, plan.base.x, plan.base.y)
        noteRule("spike")
        spikes.plan = plan
        route.restart()
        state = .spiking
        return true
    }

    private func startSiegeGoal(_ scan: GoalScan) -> Bool {
        guard let pill = besiegedPill(tankTile: scan.tankTile), readyToAttackPills else { return false }
        NSLog("[Brain] Back to the siege of pillbox %d of player %d (armour %d)", pill.number, pill.owner, pill.armorLevel)
        noteRule("siege")
        startPillAttack(pill)
        return true
    }

    private func startSiegeRefuelGoal(_ scan: GoalScan) -> Bool {
        guard let pill = besiegedPill(tankTile: scan.tankTile), tickCount - refuel.lastForPill > ratioRefuelPause,
              let base = usefulRefuelBase(near: scan.tankTile) else { return false }
        NSLog("[Brain] Refuelling for the siege of pillbox %d: %d armour and %d shells", pill.number,
              stocks.armour, stocks.shells)
        refuel.lastForPill = tickCount
        noteRule("siegeRefuel")
        startRefuel(at: base, tankTile: scan.tankTile)
        return true
    }

    private func startPillDeliveryGoal(_ scan: GoalScan) -> Bool {
        guard scan.hasNoNeutralTarget || carriesPillsToPlace,
              let delivery = pillDeliveryBase(tankTile: scan.tankTile) else { return false }
        NSLog("[Brain] Taking %d pillboxes to the fort base at (%d, %d)", stocks.pills, delivery.pos.x, delivery.pos.y)
        noteRule("pillDelivery")
        if let fort = fortBase(near: scan.tankTile), !baseGroup(of: fort).contains(where: { $0.number == delivery.number }) {
            NSLog("[Brain] The fort base at (%d, %d) has no free tile — pillboxes go to another base", fort.pos.x, fort.pos.y)
        }
        startRefuel(at: delivery, tankTile: scan.tankTile)
        return true
    }

    /// Takes a pillbox near the fort, for the fort.
    private func startFortPillGoal(_ scan: GoalScan) -> Bool {
        guard scan.hasNoNeutralTarget,
              let pill = fortPillTarget(tankTile: scan.tankTile, gameState: scan.gameState) else { return false }
        NSLog("[Brain] Pillbox %d for the fort", pill.number)
        noteRule("fortPill")
        startPillAttack(pill)
        return true
    }

    // MARK: - Pillboxes before bases

    /// Returns true when a pillbox comes before the best base to take: the
    /// player has more bases than its pillboxes cover, and the base is not
    /// near the tank.
    private func pillComesBeforeBase(_ scan: GoalScan) -> Bool {
        guard let next = scan.target else { return false }
        return ratioCovers(next) && hasBasesAhead() && next.pos.floatDistance(to: scan.tankTile) > nearBaseTiles
    }

    private func startRatioPillGoal(_ scan: GoalScan) -> Bool {
        guard pillComesBeforeBase(scan),
              let pill = pickTargetPill(tankTile: scan.tankTile, gameState: scan.gameState, includeLive: true) else { return false }
        NSLog("[Brain] Pillbox %d before another base: the player holds %d bases and %d pillboxes", pill.number,
              world.bases.filter { $0.ownership == .friendly }.count, ownPillCount)
        noteRule("ratioPill")
        startPillAttack(pill)
        return true
    }

    private func startRatioRefuelGoal(_ scan: GoalScan) -> Bool {
        guard pillComesBeforeBase(scan), !readyToAttackPills, TakeParameters.active.ratioRefuel > 0,
              tickCount - refuel.lastForPill > ratioRefuelPause,
              let base = usefulRefuelBase(near: scan.tankTile) else { return false }
        NSLog("[Brain] Refuelling for a pillbox before another base: %d armour and %d shells", stocks.armour, stocks.shells)
        refuel.lastForPill = tickCount
        noteRule("ratioRefuel")
        startRefuel(at: base, tankTile: scan.tankTile)
        return true
    }

    private func startFocusPillGoal(_ scan: GoalScan) -> Bool {
        guard let next = scan.target,
              let pill = focusPill(before: next, tankTile: scan.tankTile, gameState: scan.gameState) else { return false }
        NSLog("[Brain] Focus on pillboxes: pillbox %d before the enemy base at (%d, %d)", pill.number,
              next.pos.x, next.pos.y)
        noteRule("focusPill")
        startPillAttack(pill)
        return true
    }

    /// Takes a pillbox near a held base before a raid: it protects the base.
    private func startHomePillGoal(_ scan: GoalScan) -> Bool {
        guard let next = scan.hostileTarget,
              let pill = homePill(tankTile: scan.tankTile, gameState: scan.gameState) else { return false }
        NSLog("[Brain] Pillbox %d near a held base before the enemy base at (%d, %d)", pill.number,
              next.pos.x, next.pos.y)
        noteRule("homePill")
        startLivePillAttack(pill, gameState: scan.gameState, tankTile: scan.tankTile)
        return true
    }

    private func startPillsFirstGoal(_ scan: GoalScan) -> Bool {
        guard let next = scan.hostileTarget, pillsFirst,
              let pill = pickTargetPill(tankTile: scan.tankTile, gameState: scan.gameState, includeLive: true) else { return false }
        NSLog("[Brain] Pillboxes first: pillbox %d before the enemy base at (%d, %d)", pill.number,
              next.pos.x, next.pos.y)
        noteRule("pillsFirst")
        startLivePillAttack(pill, gameState: scan.gameState, tankTile: scan.tankTile)
        return true
    }

    /// Refuels for the next pillbox, so that the shells do not go to an enemy
    /// base.
    private func startPillsFirstRefuelGoal(_ scan: GoalScan) -> Bool {
        guard scan.hostileTarget != nil, pillsFirst, !readyToAttackPills, hasLiveHostilePill,
              let base = givingRefuelBase(near: scan.tankTile) else { return false }
        NSLog("[Brain] Pillboxes first: refuelling for a pillbox with %d armour and %d shells, not raiding",
              stocks.armour, stocks.shells)
        noteRule("pillsFirstRefuel")
        startRefuel(at: base, tankTile: scan.tankTile)
        return true
    }

    // MARK: - Bases

    private func startBaseGoal(_ scan: GoalScan) -> Bool {
        guard let target = scan.target else { return false }
        baseAttack.target = target
        NSLog("[Brain] Target: %@ base at (%d, %d)", "\(target.ownership)", target.pos.x, target.pos.y)
        noteRule("targetBase")
        planPathToTarget(from: scan.tankTile, to: target.pos, breakWalls: true)
        state = .navigatingToBase
        return true
    }

    /// Builds a boat for a neutral base that the tank cannot reach on foot.
    /// The base may be on another island.
    private func startBoatForBaseGoal(_ scan: GoalScan) -> Bool {
        guard world.neutralBases.contains(where: { route.unreachable[$0.pos] != nil }),
              startBoatTrip(scan) else { return false }
        noteRule("boatForBase")
        return true
    }

    /// Starts to build a boat, or gets the trees for it. Returns true when it
    /// did.
    private func startBoatTrip(_ scan: GoalScan) -> Bool {
        guard needsBoat(gameState: scan.gameState, tankTile: scan.tankTile, ignoringTrees: true),
              let site = world.boatBuildSite(near: scan.tankTile, excluding: boat.failedSites) else { return false }
        return startBuildingBoatOrGetTrees(at: site, gameState: scan.gameState, tankTile: scan.tankTile)
    }

    // MARK: - Live pillboxes

    /// True when a live hostile pillbox is left to take.
    private var hasLiveHostilePill: Bool {
        world.pills.contains { $0.ownership == .hostile && $0.armorLevel > 0 }
    }

    /// Picks up a dead pillbox. It only needs the tank to drive over it.
    private func startDeadPillGoal(_ scan: GoalScan) -> Bool {
        guard let pill = pickTargetPill(tankTile: scan.tankTile, gameState: scan.gameState, includeLive: false) else { return false }
        noteRule("deadPill")
        startPillAttack(pill)
        return true
    }

    /// Takes a pillbox that guards a hostile base, so that a base opens.
    private func startSiegePillGoal(_ scan: GoalScan) -> Bool {
        guard let pill = siegePillTarget(tankTile: scan.tankTile, gameState: scan.gameState) else { return false }
        NSLog("[Brain] Pillbox %d guards a hostile base", pill.number)
        noteRule("siegePill")
        startPillAttack(pill)
        return true
    }

    /// Takes a pillbox that covers a friendly base, unless another live
    /// pillbox is much nearer.
    private func startGuardPillGoal(_ scan: GoalScan) -> Bool {
        guard let pill = guardPillTarget(tankTile: scan.tankTile, gameState: scan.gameState),
              !hasMuchNearerPill(than: pill, tankTile: scan.tankTile, gameState: scan.gameState) else { return false }
        NSLog("[Brain] Pillbox %d covers a friendly base — taking it first", pill.number)
        noteRule("guardPill")
        startPillAttack(pill)
        return true
    }

    private func startLivePillGoal(_ scan: GoalScan) -> Bool {
        guard let pill = pickTargetPill(tankTile: scan.tankTile, gameState: scan.gameState, includeLive: true) else { return false }
        noteRule("livePill")
        startLivePillAttack(pill, gameState: scan.gameState, tankTile: scan.tankTile)
        return true
    }

    private func startHeavyCoverPillGoal(_ scan: GoalScan) -> Bool {
        guard let pill = heavyCoverPillTarget(tankTile: scan.tankTile, gameState: scan.gameState) else { return false }
        NSLog("[Brain] Nothing else to do — shooting through the walls at pillbox %d", pill.number)
        noteRule("heavyCoverPill")
        startPillAttack(pill)
        return true
    }

    /// Refuels when a live pillbox is left to take but the tank lacks the
    /// armour or the shells for it, instead of driving around.
    private func startRefuelForPillGoal(_ scan: GoalScan) -> Bool {
        guard TakeParameters.active.refuelForPills > 0, !readyToAttackPills, hasLiveHostilePill,
              refuelBaseCandidate(near: scan.tankTile) != nil else { return false }
        noteRule("refuelForPill")
        park(cmd: scan.cmd, gameState: scan.gameState, tankTile: scan.tankTile)
        return true
    }

    // MARK: - Exploration and waiting

    /// Refuels before exploration. Without shells, exploration finds targets
    /// that the tank cannot attack.
    private func startParkForShellsGoal(_ scan: GoalScan) -> Bool {
        guard needsShellsFirst(tankTile: scan.tankTile) else { return false }
        noteRule("parkForShells")
        park(cmd: scan.cmd, gameState: scan.gameState, tankTile: scan.tankTile)
        return true
    }

    /// Explores the map to find the bases and pillboxes that the player has
    /// not seen, before the long fights with live pillboxes. After a round
    /// on foot, other islands need a boat.
    private func startExploreUnseenGoal(_ scan: GoalScan) -> Bool {
        guard hasUnseenTargetsToFind else { return false }
        noteRule("exploreUnseen")
        if !(exploration.byBoat && startBoatTrip(scan)) {
            transitionToExploring(tankTile: scan.tankTile)
        }
        return true
    }

    /// Looks at a part of the map that the tank has not seen for a long time.
    private func startRevisitGoal(_ scan: GoalScan) -> Bool {
        guard mayRevisit(tankTile: scan.tankTile) else { return false }
        noteRule("revisit")
        transitionToExploring(tankTile: scan.tankTile)
        return true
    }

    private func startParkGoal(_ scan: GoalScan) -> Bool {
        noteRule("park")
        park(cmd: scan.cmd, gameState: scan.gameState, tankTile: scan.tankTile)
        return true
    }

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
                if fortWork.moat.shot != nil { return }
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
           refuel.lastTopUp.map({ $0.base != base.number || tickCount - $0.tick > topUpRepeatSteps }) ?? true {
            let baseStocks = stocksOf(base, at: gameTick)
            let lacksShells = Float(stocks.shells) < topUpBelow && baseStocks.shells >= topUpBaseMinimum
            let lacksArmour = Float(stocks.armour) < topUpBelow && baseStocks.armour >= topUpBaseMinimum
            if lacksShells || lacksArmour {
                NSLog("[Brain] Filling up on the base at (%d, %d): %d armour and %d shells", base.pos.x, base.pos.y,
                      stocks.armour, stocks.shells)
                refuel.lastTopUp = (base.number, tickCount)
                noteRule("topUp")
                refuel.base = base
                state = .refueling
                return
            }
        }

        updatePhase(tankTile: tankTile)
        // Dead, weak and damaged pillboxes come before the other goals.
        if startAgendaGoal(tankTile: tankTile, gameState: gameState) { return }

        startGoal(for: GoalScan(cmd: cmd, gameState: gameState, tankTile: tankTile,
                                target: pickTargetBase(tankTile: tankTile)))
    }
}
