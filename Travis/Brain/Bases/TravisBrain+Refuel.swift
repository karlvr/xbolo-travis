//
//  TravisBrain+Refuel.swift
//  Travis
//
//  Chooses the base to refuel on by its stocks and its distance, and decides
//  when to leave a base that has nothing more to give.
//

import Foundation
import BoloKit

/// What the tank does on a friendly base that it refuels on.
enum RefuelDecision {
    /// Stay: the base still gives, or the tank has no better choice.
    case stay
    /// Leave for the next goal: the tank has enough and the base has nothing
    /// more to give.
    case goOn
    /// Leave for another friendly base that serves the tank better.
    case moveTo(BaseInfo)
}

/// What the brain remembers of the refuel in progress and of the last ones.
struct RefuelMemory {
    /// The step at which the tank left the base where it refuels, or nil.
    var offBaseSince: Int?
    /// The step of the last refuel for a pillbox before another base.
    var lastForPill = -Int.max / 2
    /// The base and step of the last fill-up on a base under the tank.
    var lastTopUp: (base: Int, tick: Int)?
    /// The covered bases near which the tank died, by number. The tank does
    /// not refuel there for a while.
    var deadlyBases = Cooldowns<Int>()
    /// The step at which the tank began to wait for a hot pillbox on its way
    /// to calm down, or nil when it did not wait yet in this retreat. It stays
    /// after the wait, so that one retreat has one wait.
    var calmCrossingTick: Int?
    /// True while the tank stands and waits for a hot pillbox on its way to a
    /// base.
    var waitsForCalm = false
}

extension TravisBrain {

    /// The stocks of a neutral base, which is full until a tank takes it.
    var neutralBaseStocks: StockAmounts { StockAmounts(armour: 90, shells: 90, mines: 90) }
    /// The stocks that the brain assumes for a friendly base whose stocks it
    /// never saw.
    var unseenBaseStocks: StockAmounts {
        return StockAmounts(armour: 30, shells: 30, mines: 30)
    }

    /// The cost in ticks that a better base must save before a tank on its
    /// way, or on a drained base, changes its base.
    var refuelSwitchMargin: Float { 150 }

    /// The extra tiles of a base that the tank did not reach a short time ago.
    /// Another base comes first, but the tank still goes there when it has no
    /// other.
    var unreachableBaseTiles: Float { 60 }

    /// A friendly base with its refuel cost.
    struct RankedBase {
        let base: BaseInfo
        /// The refuel cost in ticks (see `RefuelPlanner`).
        let cost: Float
    }

    /// Returns the planner for the stocks of the tank now. With
    /// `Parameters.refuel.fillToMax` the tank counts as full only at the
    /// maximum armour and shells, unless it is in a hurry
    /// (`isInRefuelHurry`).
    func refuelPlanner() -> RefuelPlanner {
        var planner = RefuelPlanner(
            tank: StockAmounts(armour: Float(stocks.armour), shells: Float(stocks.shells), mines: Float(stocks.mines)),
            retreatArmour: Float(world.risk.retreatArmour))
        if Parameters.refuel.fillToMax, !isInRefuelHurry {
            planner.full = Float(kMaxShells)
        }
        return planner
    }

    /// True when a pillbox waits for the tank: a damaged hostile pillbox
    /// that it can finish, or a dead pillbox that it can pick up. A tank in a
    /// hurry leaves a base at the lower full stocks of `RefuelPlanner`.
    var isInRefuelHurry: Bool {
        let tankTile = lastTankTile
        return world.pills.contains { pill in
            pill.pos.floatDistance(to: tankTile) <= damagedPillDistance
                && (pill.armorLevel == 0 || (pill.ownership == .hostile && pill.armorLevel <= damagedPillArmour))
        }
    }

    /// Returns the estimated stocks of `base` at `tick`.
    func stocksOf(_ base: BaseInfo, at tick: Int32) -> StockAmounts {
        if let estimate = friendlyStocks.estimate(of: base.number, at: tick) { return estimate }
        return world.base(at: base.pos)?.ownership == .neutral ? neutralBaseStocks : unseenBaseStocks
    }

    /// Returns the safe friendly bases, the cheapest first. The cost of a
    /// base is the drive from `tankTile`, the time that the base needs to
    /// give what the tank lacks, and a charge for what the base cannot give.
    /// The stocks of a base are the estimate for the tick of arrival. A base
    /// that a friendly pillbox fires along costs the extra distance of
    /// `fireLineBaseDetour`, and a base behind cover costs
    /// `Parameters.refuel.shelteredBaseTiles`. While the tank does not need a safe refuel
    /// (`needsSafeRefuel`), a defended base with low stocks costs
    /// `reserveBaseTiles` more: its stocks are the reserve of the player, and
    /// an open base will likely fall to the enemy with its stocks soon. Without opponents, the
    /// reserve does not count. Bases whose numbers are
    /// in `excluding` do not count.
    func rankedRefuelBases(near tankTile: TilePos, excluding: Set<Int> = []) -> [RankedBase] {
        let planner = refuelPlanner()
        // Without an opponent, an open base does not fall, so the stocks of
        // a defended base need no saving.
        let savesReserve = !needsSafeRefuel && world.hasOpponents
        // With `safeBaseBonus`, a tank that needs a safe refuel while an
        // enemy tank is near counts a defended base as that much nearer: its
        // pillboxes fire on the enemy tank that follows.
        let enemyNear = needsSafeRefuel && Parameters.refuel.safeBaseBonus > 0
            && world.enemyTanks.contains { tilePosFromVec2f($0.position).floatDistance(to: tankTile) <= enemyBaseChoiceDistance }
        return world.refuelCandidates(excluding: excluding).map { candidate in
            let tiles = candidate.base.pos.floatDistance(to: tankTile)
                + (isUnreachable(candidate.base.pos) ? unreachableBaseTiles : 0)
                + (candidate.onFireLine ? WorldModel.fireLineBaseDetour : 0)
                + (candidate.isSheltered ? Parameters.refuel.shelteredBaseTiles : 0)
            let arrival = gameTick &+ Int32(tiles * RefuelPlanner.ticksPerTile)
            let stocks = stocksOf(candidate.base, at: arrival)
            let isLow = min(stocks.armour, stocks.shells) < Parameters.refuel.lowReserveStock
            let reserve = savesReserve && isLow && isDefended(candidate.base) ? reserveBaseTiles
                : (enemyNear && isDefended(candidate.base) ? -Parameters.refuel.safeBaseBonus : 0)
            let cost = planner.cost(tilesAway: tiles, stocks: stocks)
                + (enemyDetourTiles(to: candidate.base.pos, from: tankTile) + reserve - forestBaseBonus(candidate.base))
                    * RefuelPlanner.ticksPerTile
            return RankedBase(base: candidate.base, cost: cost)
        }.sorted { $0.cost < $1.cost }
    }

    /// The extra distance in tiles that a defended base with low stocks costs in
    /// the choice of a base to refuel at, while the tank does not need a safe refuel.
    var reserveBaseTiles: Float { Parameters.refuel.reserveBaseTiles }
    /// The armour at or below which the tank refuels where it is safest.
    var safeRefuelArmour: Int32 { 15 }

    /// True when the tank needs the safest refuel: an enemy tank hunts it,
    /// or its armour is at most `safeRefuelArmour`. Then the pillboxes of a
    /// defended base protect it while it refuels, and that is what the
    /// reserve is for.

    var needsSafeRefuel: Bool {
        return fightOrFlight.isHunted || stocks.armour <= safeRefuelArmour
    }

    /// The distance in tiles from a straight drive to a base within which an
    /// enemy tank makes the drive dangerous.
    var enemyDriveDistance: Float { 7 }
    /// The distance in tiles from a base within which an enemy tank makes the
    /// refuel dangerous.
    var enemyBaseDistance: Float { 9 }
    /// The distance from the tank within which the brain counts an enemy tank
    /// for the choice of a base.
    var enemyBaseChoiceDistance: Float { 25 }

    /// Returns the cost in tiles that the enemy tanks in sight add to a drive
    /// from `tankTile` to `base`. For each enemy tank, the cost is 4 tiles for
    /// each tile by which it stands within `enemyDriveDistance` of the drive,
    /// and 3 tiles for each tile by which it stands within `enemyBaseDistance`
    /// of the base, times the caution that the enemy earns (`avoidanceWeight`):
    /// an opponent that is alone and hits as seldom as a robot adds nothing. A
    /// tank that drives past an enemy tank, or to a base next to one, takes
    /// hits.
    func enemyDetourTiles(to base: TilePos, from tankTile: TilePos) -> Float {
        let from = tankTile.vec2f
        let to = base.vec2f
        let segment = Vec2f(x: to.x - from.x, y: to.y - from.y)
        let lengthSquared = max(segment.x * segment.x + segment.y * segment.y, 0.01)
        var total: Float = 0
        for enemy in world.enemyTanks where distance(enemy.position, from) <= enemyBaseChoiceDistance {
            let t = min(max(((enemy.position.x - from.x) * segment.x + (enemy.position.y - from.y) * segment.y) / lengthSquared, 0), 1)
            let closest = Vec2f(x: from.x + segment.x * t, y: from.y + segment.y * t)
            let cost = 4 * max(0, enemyDriveDistance - distance(enemy.position, closest))
                + 3 * max(0, enemyBaseDistance - distance(enemy.position, to))
            total += cost * avoidanceWeight(of: enemy.player)
        }
        return total
    }

    /// Returns the estimated shells that the safe friendly base with the
    /// lowest refuel cost can give, or 0 when the tank has no such base.
    func shellsAvailable(near tankTile: TilePos) -> Float {
        guard let best = rankedRefuelBases(near: tankTile).first else { return 0 }
        return stocksOf(best.base, at: gameTick).shells
    }

    /// Returns what the tank does on the friendly base `base`, where it
    /// stands. The tank stays while the base gives it something. When the base
    /// has nothing more to give, the tank goes on if it has enough for its
    /// next goal, else it goes to another base when that serves it better,
    /// else it stays: a tank that is too weak to act has nowhere better.
    func decision(onBase base: BaseInfo) -> RefuelDecision {
        let planner = refuelPlanner()
        let needs = planner.needs
        let here = stocksOf(base, at: gameTick)
        let given = here.given(to: needs)
        // A base that gives all that the tank lacks keeps it. One that gives
        // only part of it, slowly as it refills, competes with the others.
        if needs.isEmpty || (given.armour >= needs.armour && given.shells >= needs.shells) {
            return .stay
        }
        // A tank that refuels for a pillbox attack goes to a base that has
        // enough for one.
        if !readies(base), let other = readyingBase(near: tankTile) {
            return .moveTo(other)
        }
        if given.shells < givingBaseMinimum, let other = baseWorthTheFire(near: tankTile) {
            return .moveTo(other)
        }
        if given.isEmpty && planner.canGoOn {
            return .goOn
        }
        // With `leaveDrainedBases`, a base that has nothing more to give
        // keeps the tank only when no other base can give.
        if Parameters.refuel.leaveDrainedBases, !canGive(base),
           let other = givingRefuelBase(near: tankTile, excluding: [base.number]) {
            return .moveTo(other)
        }
        let hereCost = planner.cost(tilesAway: 0, stocks: here)
        if let best = rankedRefuelBases(near: tankTile, excluding: [base.number]).first,
           best.cost + refuelSwitchMargin < hereCost {
            return .moveTo(best.base)
        }
        return .stay
    }

    /// Returns a base that is better than `base` for a tank on its way to
    /// `base`, or nil. A base is better when its refuel cost is lower by
    /// `refuelSwitchMargin`. With `Parameters.refuel.leaveDrainedBases`, only a
    /// base that can give (`canGive`) is better. While the tank refuels for a
    /// pillbox attack, a base that does not ready it (`readies`) is not better
    /// than one that does. The tank learns the stocks of a base when it
    /// comes within 8 tiles, so a base that the tank passes can turn out to
    /// have more or less than the estimate.
    func betterBase(than base: BaseInfo, near tankTile: TilePos) -> BaseInfo? {
        let leavesDrained = Parameters.refuel.leaveDrainedBases
        let ranking = rankedRefuelBases(near: tankTile)
        guard let current = ranking.first(where: { $0.base.number == base.number }),
              let best = ranking.first(where: { !leavesDrained || $0.base.number == base.number || canGive($0.base) }),
              !(refuelsForAttack && readies(base) && !readies(best.base)),
              best.base.number != base.number,
              best.cost + refuelSwitchMargin < current.cost else { return nil }
        return best.base
    }

    /// Writes a line to the log that gives the stocks of `base` that the
    /// brain assumes.
    func logRefuelChoice(_ reason: String, base: BaseInfo) {
        let stocks = stocksOf(base, at: gameTick)
        NSLog("[Brain] %@ the base at (%d, %d): about %.0f armour, %.0f shells, %.0f mines; the tank has %d armour, %d shells",
              reason, base.pos.x, base.pos.y, stocks.armour, stocks.shells, stocks.mines, self.stocks.armour, self.stocks.shells)
    }
}
