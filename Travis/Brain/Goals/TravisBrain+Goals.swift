//
//  TravisBrain+Goals.swift
//  Travis
//
//  The choice of the next goal: an ordered list of rules.
//

import Foundation
import BoloKit

/// The facts of one choice of a goal, which every goal rule gets.
final class GoalScan {
    let cmd: GSRobotCommandState
    let gameState: GSRobotGameState
    let tankTile: TilePos
    /// The best base to take, or nil when there is none. The search for it
    /// runs when a rule first reads it.
    private(set) lazy var target: BaseInfo? = findTarget()
    private let findTarget: () -> BaseInfo?

    init(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos, findTarget: @escaping () -> BaseInfo?) {
        self.cmd = cmd
        self.gameState = gameState
        self.tankTile = tankTile
        self.findTarget = findTarget
    }

    /// True when the best base to take is not a neutral base, or when there
    /// is none. Neutral bases come before most work on pillboxes.
    var hasNoNeutralTarget: Bool { target?.ownership != .neutral }

    /// The best base to take, when it is a hostile base.
    var hostileTarget: BaseInfo? { target?.ownership == .hostile ? target : nil }
}

/// The reason why a goal rule did not start its goal.
struct GoalSkip: Error {
    /// The reason in a few words, without numbers that change on each step:
    /// the log shows each change of a reason.
    let reason: String
    /// True when the parameters turn the rule off. The log does not show it.
    let isOff: Bool

    init(_ reason: String) {
        self.reason = reason
        isOff = false
    }

    private init() {
        reason = "off"
        isOff = true
    }

    /// The parameters turn the rule off.
    static let off = GoalSkip()
}

/// A rule that starts one kind of goal when the goal fits the situation.
///
/// To add a goal, write a method that starts it, or throws a `GoalSkip` with
/// the reason why it does not, and put the rule at its rank in
/// `TravisBrain.goalRules`.
struct GoalRule {
    /// The name of the rule, for the log.
    let name: String
    /// Starts the goal. A rule that throws leaves the goal of the brain
    /// unchanged.
    let start: (TravisBrain) -> (GoalScan) throws(GoalSkip) -> Void
}

/// The last choice of a goal, so that the log shows only what changed.
struct GoalLog {
    private var started: String?
    private var reasons: [String: String] = [:]

    /// Notes a choice, and returns a text with the rule that started its goal
    /// and each new reason of a rule before it. Returns nil when nothing
    /// changed since the last choice.
    mutating func note(started rule: String, skipped: [(rule: String, reason: String)]) -> String? {
        let changed = skipped.filter { reasons[$0.rule] != $0.reason }
        for skip in changed { reasons[skip.rule] = skip.reason }
        // The next time that this rule does not start, its reason is new.
        reasons[rule] = nil
        guard started != rule || !changed.isEmpty else { return nil }
        started = rule
        return ([rule] + changed.map { "not \($0.rule): \($0.reason)" }).joined(separator: "; ")
    }
}

extension TravisBrain {

    /// The goal rules, the most important first. The first rule that starts
    /// a goal ends the choice. The last rule always starts one.
    static let goalRules: [GoalRule] = [
        GoalRule(name: "agenda", start: TravisBrain.startAgendaGoal),
        GoalRule(name: "refuel an empty tank", start: TravisBrain.startEmptyRefuelGoal),
        GoalRule(name: "refuel behind walls", start: TravisBrain.startShelterGoal),
        GoalRule(name: "trees for a goal", start: TravisBrain.startTreesForGoal),
        GoalRule(name: "tree stock", start: TravisBrain.startTreeStockGoal),
        GoalRule(name: "near dead pillbox", start: TravisBrain.startNearDeadPillGoal),
        GoalRule(name: "back in behind walls", start: TravisBrain.startWallReturnGoal),
        GoalRule(name: "damaged pillbox", start: TravisBrain.startDamagedPillGoal),
        GoalRule(name: "repair trip", start: TravisBrain.startRepairTripGoal),
        GoalRule(name: "raid beside a forward pillbox", start: TravisBrain.startForwardRaidGoal),
        GoalRule(name: "forward pillbox", start: TravisBrain.startForwardPillGoal),
        GoalRule(name: "pillbox to a home base", start: TravisBrain.startHomeDeliveryGoal),
        GoalRule(name: "raid or pillbox to cover the home", start: TravisBrain.startHomeCoverGoal),
        GoalRule(name: "refuel to cover the home", start: TravisBrain.startHomeRefuelGoal),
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
        var skipped: [(rule: String, reason: String)] = []
        for rule in Self.goalRules {
            do throws(GoalSkip) {
                try rule.start(self)(scan)
                if let change = goalLog.note(started: rule.name, skipped: skipped) {
                    NSLog("[Brain] Goal: %@", change)
                }
                return
            } catch {
                if !error.isOff { skipped.append((rule.name, error.reason)) }
            }
        }
    }

    /// Sends the tank to refuel, or to put pillboxes down, at `base`.
    func startRefuel(at base: BaseInfo, tankTile: TilePos) {
        route.planSoon()
        state = tankTile == base.pos ? .refueling(at: base) : .retreatingToRefuel(to: base)
    }

    // MARK: - Supplies

    private func startEmptyRefuelGoal(_ scan: GoalScan) throws(GoalSkip) {
        try startEmptyRefuel(before: scan.target, tankTile: scan.tankTile)
    }

    private func startShelterGoal(_ scan: GoalScan) throws(GoalSkip) {
        guard Parameters.refuel.shelterWalls > 0 else { throw .off }
        guard needsShelter(tankTile: scan.tankTile) else { throw GoalSkip("a safe base gives enough") }
        try startShelterRefuel(gameState: scan.gameState, tankTile: scan.tankTile)
    }

    /// Gets the trees that a pillbox attack or the placement of carried
    /// pillboxes needs.
    private func startTreesForGoal(_ scan: GoalScan) throws(GoalSkip) {
        guard startTreeTripForPills(gameState: scan.gameState, tankTile: scan.tankTile)
                || startTreeRefill(gameState: scan.gameState, tankTile: scan.tankTile) else {
            throw GoalSkip("no carried pillbox needs trees, or no trip gets them")
        }
        noteRule("treesForGoal")
    }

    private func startTreeStockGoal(_ scan: GoalScan) throws(GoalSkip) {
        try startTreeStockTrip(gameState: scan.gameState, tankTile: scan.tankTile)
        noteRule("treeStock")
    }

    // MARK: - Weak and damaged pillboxes

    private func startNearDeadPillGoal(_ scan: GoalScan) throws(GoalSkip) {
        guard let pill = nearDeadPill(tankTile: scan.tankTile) else { throw GoalSkip("no dead pillbox in reach") }
        NSLog("[Brain] Dead pillbox %d near — picking it up", pill.number)
        noteRule("nearDeadPill")
        startPillAttack(pill)
    }

    /// Goes back to a pillbox behind walls. There the tank takes few hits, so
    /// it goes in with the armour it has, and does not drive far to refuel
    /// first.
    private func startWallReturnGoal(_ scan: GoalScan) throws(GoalSkip) {
        guard Parameters.walls.wallReturn > 0 else { throw .off }
        guard let pill = wallReturnTarget(tankTile: scan.tankTile, gameState: scan.gameState) else {
            throw GoalSkip("the last pillbox is out of reach, or the tank lacks the stocks")
        }
        NSLog("[Brain] Back to pillbox %d behind walls instead of refuelling: the tank has %d armour and %d shells, the pillbox %d armour",
              pill.number, scan.gameState.tankarmor, scan.gameState.tankshells, pill.armorLevel)
        pillMemory.wallReturns[pill.number, default: 0] += 1
        noteRule("wallReturn")
        startPillAttack(pill, wantsWalls: true)
    }

    /// Finishes a damaged pillbox. Another tank can take it with a few shells
    /// once it is cool.
    private func startDamagedPillGoal(_ scan: GoalScan) throws(GoalSkip) {
        let pill = try damagedPillTarget(tankTile: scan.tankTile, gameState: scan.gameState)
        NSLog("[Brain] Damaged pillbox %d (armour %d) first", pill.number, pill.armorLevel)
        noteRule("damagedPill")
        startPillAttack(pill)
    }

    /// Drives near a badly damaged friendly pillbox, so that the builder
    /// repairs it. It falls to an enemy tank with a few shells.
    private func startRepairTripGoal(_ scan: GoalScan) throws(GoalSkip) {
        let pill = try repairTripTarget(tankTile: scan.tankTile, gameState: scan.gameState)
        NSLog("[Brain] Driving to repair pillbox %d (armour %d)", pill.number, pill.armorLevel)
        repairs.paused.pause(pill.number, for: repairTripPause, at: tickCount)
        noteRule("repairTrip")
        route.restart()
        state = .repairingPill(number: pill.number, startTick: tickCount)
    }

    // MARK: - The home, forts and sieges

    private func startSpikeGoal(_ scan: GoalScan) throws(GoalSkip) {
        let plan = try spikePlan(tankTile: scan.tankTile, gameState: scan.gameState)
        NSLog("[Brain] Spike for pillbox %d of player %d: a pillbox at (%d, %d) shoots through it at the base at (%d, %d)",
              plan.target ?? -1, plan.target.flatMap { world.pill(number: $0)?.owner } ?? -1, plan.spot.x, plan.spot.y, plan.base.x, plan.base.y)
        noteRule("spike")
        route.restart()
        state = .spiking(plan)
    }

    private func startSiegeGoal(_ scan: GoalScan) throws(GoalSkip) {
        let pill = try besiegedPill(tankTile: scan.tankTile)
        guard readyToAttackPills else { throw GoalSkip("the tank lacks the stocks for the siege") }
        NSLog("[Brain] Back to the siege of pillbox %d of player %d (armour %d)", pill.number, pill.owner, pill.armorLevel)
        noteRule("siege")
        startPillAttack(pill)
    }

    private func startSiegeRefuelGoal(_ scan: GoalScan) throws(GoalSkip) {
        let pill = try besiegedPill(tankTile: scan.tankTile)
        let base = try pillRefuelBase(near: scan.tankTile)
        NSLog("[Brain] Refuelling for the siege of pillbox %d: %d armour and %d shells", pill.number,
              stocks.armour, stocks.shells)
        refuel.lastForPill = tickCount
        noteRule("siegeRefuel")
        startRefuel(at: base, tankTile: scan.tankTile)
    }

    private func startPillDeliveryGoal(_ scan: GoalScan) throws(GoalSkip) {
        guard scan.hasNoNeutralTarget || carriesPillsToPlace else { throw GoalSkip("a neutral base comes first") }
        guard let delivery = pillDeliveryBase(tankTile: scan.tankTile) else {
            throw GoalSkip("no pillbox that the builder can put down, or no base for it")
        }
        NSLog("[Brain] Taking %d pillboxes to the fort base at (%d, %d)", stocks.pills, delivery.pos.x, delivery.pos.y)
        noteRule("pillDelivery")
        if let fort = fortBase(near: scan.tankTile), !baseGroup(of: fort).contains(where: { $0.number == delivery.number }) {
            NSLog("[Brain] The fort base at (%d, %d) has no free tile — pillboxes go to another base", fort.pos.x, fort.pos.y)
        }
        startRefuel(at: delivery, tankTile: scan.tankTile)
    }

    /// Takes a pillbox near the fort, for the fort.
    private func startFortPillGoal(_ scan: GoalScan) throws(GoalSkip) {
        guard scan.hasNoNeutralTarget else { throw GoalSkip("a neutral base comes first") }
        guard let pill = fortPillTarget(tankTile: scan.tankTile, gameState: scan.gameState) else {
            throw GoalSkip("no pillbox near the fort to take now")
        }
        NSLog("[Brain] Pillbox %d for the fort", pill.number)
        noteRule("fortPill")
        startPillAttack(pill)
    }

    // MARK: - Pillboxes before bases

    /// The reason why the tank attacks no live pillbox, when the search for one
    /// (`pickTargetPill`) found none.
    private var noPillToAttack: GoalSkip {
        GoalSkip(readyToAttackPills ? "no pillbox that the tank can attack now"
                 : "too little armour or too few shells for an attack")
    }

    /// Throws unless a pillbox comes before the best base to take: the player
    /// has more bases than its pillboxes cover, and the base is not near the
    /// tank.
    private func requirePillBeforeBase(_ scan: GoalScan) throws(GoalSkip) {
        guard let next = scan.target else { throw GoalSkip("no base to take") }
        guard ratioCovers(next), hasBasesAhead(), next.pos.floatDistance(to: scan.tankTile) > nearBaseTiles else {
            throw GoalSkip("a base comes first")
        }
    }

    /// Returns the base where the tank refuels for a pillbox. Throws when it
    /// did so a short time ago, or when no base helps it.
    private func pillRefuelBase(near tankTile: TilePos) throws(GoalSkip) -> BaseInfo {
        guard tickCount - refuel.lastForPill > ratioRefuelPause else { throw GoalSkip("the tank refuelled for a pillbox a short time ago") }
        guard let base = usefulRefuelBase(near: tankTile) else { throw GoalSkip("no base to refuel on") }
        return base
    }

    private func startRatioPillGoal(_ scan: GoalScan) throws(GoalSkip) {
        try requirePillBeforeBase(scan)
        guard let pill = pickTargetPill(tankTile: scan.tankTile, gameState: scan.gameState, includeLive: true) else {
            throw noPillToAttack
        }
        NSLog("[Brain] Pillbox %d before another base: the player holds %d bases and %d pillboxes", pill.number,
              world.bases.filter { $0.ownership == .friendly }.count, ownPillCount)
        noteRule("ratioPill")
        startPillAttack(pill)
    }

    private func startRatioRefuelGoal(_ scan: GoalScan) throws(GoalSkip) {
        try requirePillBeforeBase(scan)
        guard Parameters.goals.ratioRefuel else { throw .off }
        guard !readyToAttackPills else { throw GoalSkip("the tank has the stocks for an attack") }
        let base = try pillRefuelBase(near: scan.tankTile)
        NSLog("[Brain] Refuelling for a pillbox before another base: %d armour and %d shells", stocks.armour, stocks.shells)
        refuel.lastForPill = tickCount
        noteRule("ratioRefuel")
        startRefuel(at: base, tankTile: scan.tankTile)
    }

    private func startFocusPillGoal(_ scan: GoalScan) throws(GoalSkip) {
        guard let next = scan.target else { throw GoalSkip("no base to take") }
        guard let pill = focusPill(before: next, tankTile: scan.tankTile, gameState: scan.gameState) else {
            throw GoalSkip("no lead in bases to turn into pillboxes, or the base costs less")
        }
        NSLog("[Brain] Focus on pillboxes: pillbox %d before the enemy base at (%d, %d)", pill.number,
              next.pos.x, next.pos.y)
        noteRule("focusPill")
        startPillAttack(pill)
    }

    /// Takes a pillbox near a held base before a raid: it protects the base.
    private func startHomePillGoal(_ scan: GoalScan) throws(GoalSkip) {
        guard Parameters.goals.homePillTiles > 0 else { throw .off }
        guard let next = scan.hostileTarget else { throw GoalSkip("no enemy base to raid") }
        guard let pill = homePill(tankTile: scan.tankTile, gameState: scan.gameState) else { throw noPillToAttack }
        NSLog("[Brain] Pillbox %d near a held base before the enemy base at (%d, %d)", pill.number,
              next.pos.x, next.pos.y)
        noteRule("homePill")
        startLivePillAttack(pill, gameState: scan.gameState, tankTile: scan.tankTile)
    }

    private func startPillsFirstGoal(_ scan: GoalScan) throws(GoalSkip) {
        guard pillsFirst else { throw .off }
        guard let next = scan.hostileTarget else { throw GoalSkip("no enemy base to raid") }
        guard let pill = pickTargetPill(tankTile: scan.tankTile, gameState: scan.gameState, includeLive: true) else {
            throw noPillToAttack
        }
        NSLog("[Brain] Pillboxes first: pillbox %d before the enemy base at (%d, %d)", pill.number,
              next.pos.x, next.pos.y)
        noteRule("pillsFirst")
        startLivePillAttack(pill, gameState: scan.gameState, tankTile: scan.tankTile)
    }

    /// Refuels for the next pillbox, so that the shells do not go to an enemy
    /// base.
    private func startPillsFirstRefuelGoal(_ scan: GoalScan) throws(GoalSkip) {
        guard pillsFirst else { throw .off }
        guard scan.hostileTarget != nil else { throw GoalSkip("no enemy base to raid") }
        guard !readyToAttackPills, hasLiveHostilePill else { throw GoalSkip("no refuel needed for a pillbox") }
        guard let base = givingRefuelBase(near: scan.tankTile) else { throw GoalSkip("no base to refuel on") }
        NSLog("[Brain] Pillboxes first: refuelling for a pillbox with %d armour and %d shells, not raiding",
              stocks.armour, stocks.shells)
        noteRule("pillsFirstRefuel")
        startRefuel(at: base, tankTile: scan.tankTile)
    }

    // MARK: - Bases

    private func startBaseGoal(_ scan: GoalScan) throws(GoalSkip) {
        guard let target = scan.target else { throw GoalSkip("no base to take") }
        NSLog("[Brain] Target: %@ base at (%d, %d)", "\(target.ownership)", target.pos.x, target.pos.y)
        noteRule("targetBase")
        planPathToTarget(from: scan.tankTile, to: target.pos, breakWalls: true)
        state = .navigatingToBase(target)
    }

    /// Builds a boat for a neutral base that the tank cannot reach on foot.
    /// The base may be on another island.
    private func startBoatForBaseGoal(_ scan: GoalScan) throws(GoalSkip) {
        guard world.neutralBases.contains(where: { isUnreachable($0.pos) }),
              startBoatTrip(scan) else { throw GoalSkip("no neutral base needs a boat, or the tank cannot get one") }
        noteRule("boatForBase")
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
    private func startDeadPillGoal(_ scan: GoalScan) throws(GoalSkip) {
        guard let pill = pickTargetPill(tankTile: scan.tankTile, gameState: scan.gameState, includeLive: false) else {
            throw GoalSkip("no dead pillbox to pick up")
        }
        noteRule("deadPill")
        startPillAttack(pill)
    }

    /// Takes a pillbox that guards a hostile base, so that a base opens.
    private func startSiegePillGoal(_ scan: GoalScan) throws(GoalSkip) {
        guard let pill = siegePillTarget(tankTile: scan.tankTile, gameState: scan.gameState) else {
            throw GoalSkip("no pillbox that guards an enemy base to take now")
        }
        NSLog("[Brain] Pillbox %d guards a hostile base", pill.number)
        noteRule("siegePill")
        startPillAttack(pill)
    }

    /// Takes a pillbox that covers a friendly base, unless another live
    /// pillbox is much nearer.
    private func startGuardPillGoal(_ scan: GoalScan) throws(GoalSkip) {
        guard let pill = guardPillTarget(tankTile: scan.tankTile, gameState: scan.gameState) else {
            throw GoalSkip("no pillbox that covers a friendly base to take now")
        }
        guard !hasMuchNearerPill(than: pill, tankTile: scan.tankTile, gameState: scan.gameState) else {
            throw GoalSkip("another pillbox is much nearer")
        }
        NSLog("[Brain] Pillbox %d covers a friendly base — taking it first", pill.number)
        noteRule("guardPill")
        startPillAttack(pill)
    }

    private func startLivePillGoal(_ scan: GoalScan) throws(GoalSkip) {
        guard let pill = pickTargetPill(tankTile: scan.tankTile, gameState: scan.gameState, includeLive: true) else {
            throw noPillToAttack
        }
        noteRule("livePill")
        startLivePillAttack(pill, gameState: scan.gameState, tankTile: scan.tankTile)
    }

    private func startHeavyCoverPillGoal(_ scan: GoalScan) throws(GoalSkip) {
        guard let pill = heavyCoverPillTarget(tankTile: scan.tankTile, gameState: scan.gameState) else {
            throw noPillToAttack
        }
        NSLog("[Brain] Nothing else to do — shooting through the walls at pillbox %d", pill.number)
        noteRule("heavyCoverPill")
        startPillAttack(pill)
    }

    /// Refuels when a live pillbox is left to take but the tank lacks the
    /// armour or the shells for it, instead of driving around.
    private func startRefuelForPillGoal(_ scan: GoalScan) throws(GoalSkip) {
        guard Parameters.pillChoice.refuelForPills else { throw .off }
        guard !readyToAttackPills, hasLiveHostilePill else { throw GoalSkip("no refuel needed for a pillbox") }
        guard refuelBaseCandidate(near: scan.tankTile) != nil else { throw GoalSkip("no base to refuel on") }
        noteRule("refuelForPill")
        park(cmd: scan.cmd, gameState: scan.gameState, tankTile: scan.tankTile)
    }

    // MARK: - Exploration and waiting

    /// Refuels before exploration. Without shells, exploration finds targets
    /// that the tank cannot attack.
    private func startParkForShellsGoal(_ scan: GoalScan) throws(GoalSkip) {
        guard needsShellsFirst(tankTile: scan.tankTile) else { throw GoalSkip("the tank has shells, or no base gives them") }
        noteRule("parkForShells")
        park(cmd: scan.cmd, gameState: scan.gameState, tankTile: scan.tankTile)
    }

    /// Explores the map to find the bases and pillboxes that the player has
    /// not seen, before the long fights with live pillboxes. After a round
    /// on foot, other islands need a boat.
    private func startExploreUnseenGoal(_ scan: GoalScan) throws(GoalSkip) {
        guard hasUnseenTargetsToFind else { throw GoalSkip("the reachable map is seen") }
        noteRule("exploreUnseen")
        if !(exploration.byBoat && startBoatTrip(scan)) {
            transitionToExploring(tankTile: scan.tankTile)
        }
    }

    /// Looks at a part of the map that the tank has not seen for a long time.
    private func startRevisitGoal(_ scan: GoalScan) throws(GoalSkip) {
        guard mayRevisit(tankTile: scan.tankTile) else { throw GoalSkip("no place is worth another look") }
        noteRule("revisit")
        transitionToExploring(tankTile: scan.tankTile)
    }

    private func startParkGoal(_ scan: GoalScan) throws(GoalSkip) {
        noteRule("park")
        park(cmd: scan.cmd, gameState: scan.gameState, tankTile: scan.tankTile)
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
        if Parameters.refuel.topUpOnBase, let base = world.base(at: tankTile), base.ownership == .friendly,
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
                state = .refueling(at: base)
                return
            }
        }

        updatePhase(tankTile: tankTile)
        startGoal(for: GoalScan(cmd: cmd, gameState: gameState, tankTile: tankTile,
                                findTarget: { self.pickTargetBase(tankTile: tankTile) }))
    }
}
