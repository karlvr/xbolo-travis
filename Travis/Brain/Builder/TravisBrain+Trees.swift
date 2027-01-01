//
//  TravisBrain+Trees.swift
//  Travis
//
//  Gets trees for the goals that need them, and keeps the stock that the
//  brain needs now.
//

import Foundation
import BoloKit

/// A trip to forest to get trees for a goal: the forest tile, the stock at
/// which the trip ends and what the brain does after it.
struct TreeTrip {
    /// The forest tile that the builder takes trees from now.
    var forest: TilePos
    /// The trees at which the trip ends.
    let wantedTrees: Int32
    /// The trees that the goal needs. The brain gives the goal a pause after
    /// a trip that ended with fewer.
    let neededTrees: Int32
    /// The step count at which the trip started.
    let startTick: Int
    /// The attack on a pillbox that goes on after the trip, or nil when the
    /// brain chooses its goal again.
    var pausedAttack: PillAttack?
}

/// The pause after a trip for trees that failed. It ends after a time, or when
/// the tank is far from the place where the trip failed: other forest is near
/// there.
struct TreeTripPause {
    /// The distance in tiles from the place of the failure at which the pause
    /// ends.
    private static let reach: Float = 10
    private var failure: (place: TilePos, end: Int)?

    /// Starts a pause of `steps` steps from the step `now` at `place`.
    mutating func start(at place: TilePos, for steps: Int, now: Int) {
        failure = (place, now + steps)
    }

    /// Returns true when a tank at `place` makes no trip at the step `now`.
    func isActive(at place: TilePos, now: Int) -> Bool {
        guard let failure else { return false }
        return now < failure.end && failure.place.floatDistance(to: place) < Self.reach
    }
}

/// The supply of trees: the pauses between trips, and the map of the tiles near
/// forest.
struct TreeSupply {
    /// The step at which the tank stopped at forest to fill up with trees, or
    /// nil while it does not.
    var forestStopTick: Int?
    /// The step before which the tank does not stop at forest again.
    var forestStopBlockedUntil = 0
    /// The pause in which the brain does not start a trip for trees.
    var tripPause = TreeTripPause()
    /// The step before which no stock trip for trees starts (see `startTreeStockTrip`).
    var stockBlockedUntil = 0
    /// The tiles within `treeDetourRadius` of forest, and the step count at
    /// which the brain made the map. Nil before the first map.
    var nearForest: [Bool]?
    var nearForestTick = 0
    /// The step of the last tree shortage of each job (see `hasTrees`).
    var shortageTicks: [TreeJob: Int] = [:]
}

extension TravisBrain {

    // MARK: - Stops at forest

    /// The distance in tiles from the tank to forest at which it stops for
    /// trees.
    var forestStopReach: Float { 2.5 }
    /// The longest stop at forest, and the pause after a stop, in steps.
    var forestStopTimeout: Int { 750 }
    var forestStopPause: Int { 500 }

    /// Returns true when the goal of the tank can wait for trees: it drives to
    /// a base, explores, retreats or goes to a live pillbox before any walls,
    /// no enemy tank threatens it, and no pillbox can fire at it.
    private func canStopForTrees() -> Bool {
        guard Parameters.trees.forestStopTrees > 0, tickCount >= treeSupply.forestStopBlockedUntil,
              gameState.builder != .dead, fightOrFlight.threat == nil,
              isOutOfPillFire, gameState.tankhasboat == 0,
              !world.isWaterTile(at: tankTile) else { return false }
        if let attack = state.pillAttack {
            guard case .approaching = attack.phase, attack.take == nil,
                  let pill = world.pill(number: attack.pill) else { return false }
            return pill.armorLevel > 0
        }
        return collectsTrees && state.kind != .scanning
    }

    /// Returns the forest that the builder cuts in a stop of the tank, or nil
    /// when the tank does not stop: it starts a stop below
    /// `Parameters.trees.forestStopTrees` and ends it at `forestStopFill`.
    func forestStopTile() -> TilePos? {
        let limit = treeSupply.forestStopTick == nil ? Parameters.trees.forestStopTrees : Parameters.trees.forestStopFill
        guard Float(stocks.trees) < limit, canStopForTrees() else { return nil }
        if Parameters.trees.fillsWhileWaiting { return baseHarvestForest(within: forestStopReach) }
        guard let forest = world.nearestForest(to: tankTile, within: Int(forestStopReach.rounded(.up))),
              distance(forest.vec2f, gameState.tankposition) <= forestStopReach,
              !treesFail(at: forest), mayHarvest(forest), builderIsSafe(at: forest) else { return nil }
        return forest
    }

    /// Holds the tank while it fills up with trees, and ends the stop when it
    /// has them, when no forest is left or after `forestStopTimeout`.
    func holdForTrees(cmd: GSRobotCommandState) {
        guard let start = treeSupply.forestStopTick else { return }
        let isDone = gameState.builder == .inTank && builderJob == nil && forestStopTile() == nil
        if isDone || !canStopForTrees() || tickCount - start > forestStopTimeout {
            let reason = Float(stocks.trees) >= Parameters.trees.forestStopFill ? "enough trees"
                : isDone ? "no forest in reach" : canStopForTrees() ? "time" : "the tank cannot wait, \(state.kind)"
            NSLog("[Brain] Stopped %d steps at forest: %d trees, %@", tickCount - start, stocks.trees, reason)
            treeSupply.forestStopTick = nil
            treeSupply.forestStopBlockedUntil = tickCount + forestStopPause
            return
        }
        cmd.accelerate = false
        cmd.decelerate = true
        cmd.left = false
        cmd.right = false
    }

    // MARK: - Tree budget

    /// The trees that the brain keeps for roads and repairs, besides the
    /// trees that its goals need now. A road takes 2 trees, and a repair
    /// about 1 tree for each 4 armour.
    var treeReserve: Int32 { 20 }
    /// The steps for which a need for a boat counts in the budget after the
    /// brain last found it: 1 minute.
    var boatNeedSteps: Int { 3000 }

    /// True when the brain needs a boat for a goal and the tank has none.
    var needsBoatTrees: Bool {
        return tickCount < boat.neededUntil && !world.hasBoat
    }

    /// The trees that the tank should have now: 4 for each carried pillbox,
    /// 2 for each wall that the next pillbox take needs, 20 when a goal needs
    /// a boat, and `treeReserve` for roads and repairs, at most a full stock
    /// of 40. The brain gets trees until the tank has them, and it does not
    /// cut more, because trees grow back slowly.
    var treeBudget: Int32 {
        let pills = stocks.pills * pillTrees
        // With `wallTreeStock`, the trees for the walls of the next attack
        // stay in stock while hostile pillboxes are left.
        let nextAttack = Parameters.walls.wallTreeStock && world.pills.contains { $0.ownership == .hostile }
        let walls = pillAttackNeedsWalls || nextAttack ? Int32(wallTakeWalls) * wallTrees : 0
        let boat = needsBoatTrees ? boatTrees : 0
        return min(Int32(kMaxTrees), pills + walls + boat + treeReserve)
    }

    /// True when the attack on a pillbox in progress has not planned its
    /// walls yet, and will plan them.
    private var pillAttackNeedsWalls: Bool {
        guard let attack = state.pillAttack else { return false }
        return !attack.wallsPlanned && attack.spot == nil
    }

    /// The distance in tiles within which a trip for trees looks for forest.
    var treeTripReach: Int { 20 }
    /// The highest path cost of a trip to a forest tile.
    var treeTripMaxCost: Float { Parameters.trees.treeTripMaxCost }
    /// The distance in tiles from the target of the tank within which
    /// forest is on the way to the target.
    var treeStopReach: Int { 14 }
    /// The distance in tiles within which a tank with nothing else to do
    /// looks for forest.
    var idleTreeTripReach: Int { 60 }
    /// The highest path cost of a trip to a forest tile for a tank with
    /// nothing else to do: about 75 tiles of grass.
    var idleTreeTripMaxCost: Float { 100 }
    /// The number of forest tiles that a tank with nothing else to do plans
    /// a path to.
    var idleTreeTripCandidates: Int { 12 }
    /// The distance in tiles between those forest tiles, so that they are
    /// parts of different woods.
    var idleTreeTripSpacing: Float { 5 }
    /// The distance from the forest tile at which the tank stops, so that
    /// the builder has a short walk.
    var treeTripStopDistance: Float { 1.8 }
    /// The armour at or below which a trip for trees ends in the range of a
    /// pillbox.
    var treeTripMinArmour: Int32 { 15 }
    /// The steps after which a trip for trees ends: 40 seconds.
    var treeTripTimeout: Int { 2000 }
    /// The steps after which the brain tries a trip again, when a trip ended
    /// before the tank had the trees that its goal needs: 30 seconds.
    var treeTripRetrySteps: Int { 1500 }
    /// The number of forest tiles that the brain plans a path to when a trip
    /// starts.
    var treeTripCandidates: Int { Int(Parameters.trees.treeTripCandidates) }
    /// The distance in tiles from a forest tile within which a path costs
    /// less, while the tank has fewer trees than `treeBudget`. The
    /// builder reaches forest within `passingTreeReach`.
    var treeDetourRadius: Int { 2 }
    /// The steps for which the brain keeps the map of tiles near forest.
    var treeDetourMapSteps: Int { 250 }

    /// Returns true when the paths of the current state may lead past
    /// forest: the tank has fewer trees than `passingTreeTarget`, the game
    /// has no opponents or `Parameters.trees.pastTreesWithOpponents` is above
    /// 0, and the state is not a race for a base, a retreat, an
    /// escape or a fight.
    var routesPastTrees: Bool {
        guard stocks.trees < passingTreeTarget,
              !world.hasOpponents || Parameters.trees.pastTreesWithOpponents else { return false }
        switch state {
        case .exploring:
            return true
        case .attackingPill:
            return !state.isUnderPillFire
        case .navigatingToBase:
            return state.targetBase?.ownership == .hostile
        case .scanning, .attackingBase, .retreatingToRefuel, .refueling, .escaping, .fightingTank, .buildingBoat,
             .angeringPill, .fetchingBuilder, .repairingPill, .spiking, .landingWork, .gettingTrees, .defending, .shootingBuilder:
            return false
        }
    }

    /// Sets the pathfinder to prefer tiles near forest while
    /// `routesPastTrees` is true, and to treat all tiles alike otherwise.
    func updateTreeDetour() {
        guard routesPastTrees else {
            pathfinder.discountedTiles = nil
            return
        }
        if treeSupply.nearForest == nil || tickCount - treeSupply.nearForestTick >= treeDetourMapSteps {
            treeSupply.nearForest = world.nearForestMap(radius: treeDetourRadius)
            treeSupply.nearForestTick = tickCount
        }
        pathfinder.discountedTiles = treeSupply.nearForest
    }

    // MARK: - Trips for trees

    /// Starts a trip for trees when the attack on a pillbox needs walls or a blocker
    /// pillbox that the tank cannot pay for. Returns true when the trip
    /// started.
    /// - Parameter target: The pillbox that the tank attacks. Forest near it
    ///   is on the way, so a trip there may cost more.
    /// - Parameter goesFar: True when the trip may also go to far forest.
    func startTreeTripForTake(toward target: TilePos, goesFar: Bool = false) -> Bool {
        let needed = stocks.pills > 0 ? pillTrees : Int32(2 * wallTakeWalls)
        guard stocks.trees < needed else { return false }
        return startTreeTrip(needed: needed, resumesPillAttack: true, isIdle: goesFar, toward: target)
    }

    /// Starts a trip for trees when the tank carries pillboxes that the
    /// builder can put down, and has fewer trees than they cost. Returns true
    /// when the trip started. In quick expansion, the pillbox that the tank
    /// keeps to block shells does not count.
    func startTreeTripForPills() -> Bool {
        let spare = stocks.pills - (posture.keepsBlocker && !isSecuringHome ? 1 : 0)
        let needed = min(Int32(kMaxTrees), stocks.pills * pillTrees)
        guard spare > 0, stocks.trees < needed, !world.friendlyBases.isEmpty else { return false }
        return startTreeTrip(needed: needed, resumesPillAttack: false)
    }

    /// Starts a trip for trees when the tank has fewer than `treeBudget`
    /// and has nothing else to do. Returns true when the trip started. In a
    /// game with opponents, a tank that waits stays near its base, so no
    /// trip starts, except in a style that gets trees while no enemy tank is
    /// in sight.
    func startTreeTripForStock() -> Bool {
        guard stocks.trees < treeBudget, stocks.shells > Int32(kLowShellsThreshold),
              !world.hasOpponents || (PlayStyle.current.getsTreesNearOpponents && world.enemyTanks.isEmpty)
        else { return false }
        return startTreeTrip(needed: treeBudget, resumesPillAttack: false, isIdle: true)
    }

    /// Starts a trip for trees when the tank has fewer than
    /// `Parameters.trees.treeRefill` trees, as it would refuel when it is low,
    /// in games with opponents too. The trip goes only to near forest
    /// (`treeTripMaxCost`) and fills the tank to `treeBudget`. Returns true
    /// when the trip started. Trees build the walls, roads and pillboxes
    /// that every other goal uses.
    func startTreeRefill() -> Bool {
        let below = Parameters.trees.treeRefill
        guard below > 0, Float(stocks.trees) < below, stocks.shells > Int32(kLowShellsThreshold)
        else { return false }
        return startTreeTrip(needed: treeBudget, resumesPillAttack: false)
    }

    /// Starts a trip to the nearest safe forest that the tank reaches, to
    /// get at least `needed` trees, and at least `treeBudget`: the
    /// tank is there already. Returns true when the trip started. It does
    /// not start when the tank has the trees, while the builder is out, in the range of a hostile
    /// pillbox, or soon after a trip that failed.
    /// - Parameter isIdle: True when the tank has nothing else to do, so that
    ///   it also goes to forest that is far away.
    /// - Parameter target: The place that the tank drives to after the trip,
    ///   or nil. Safe forest within `treeStopReach` tiles of it is on the
    ///   way: the trip may cost as much more as the drive to the target.
    func startTreeTrip(needed: Int32, resumesPillAttack: Bool, isIdle: Bool = false, toward target: TilePos? = nil) -> Bool {
        guard stocks.trees < needed, !treeSupply.tripPause.isActive(at: tankTile, now: tickCount),
              gameState.builder == .inTank, gameState.tankhasboat == 0,
              isOutOfPillFire else { return false }
        let candidates = world.forestTiles(near: tankTile, within: treeTripReach)
            .filter { !treesFail(at: $0) && builderIsSafe(at: $0, from: $0.vec2f) }
            .prefix(treeTripCandidates)
            .map { (tile: $0, maxCost: treeTripMaxCost) }
        let farCandidates = isIdle ? distantForest(from: tankTile).map { (tile: $0, maxCost: idleTreeTripMaxCost) } : []
        var stopCandidates: [(tile: TilePos, maxCost: Float)] = []
        if let target, Parameters.trees.treeStops {
            // A tile of grass costs 4/3 in a path.
            let drive = target.floatDistance(to: tankTile) * 4 / 3
            stopCandidates = world.forestTiles(near: target, within: treeStopReach)
                .filter { tile in !treesFail(at: tile) && world.pillsThreatening(tile).isEmpty
                    && builderIsSafe(at: tile, from: tile.vec2f) && !candidates.contains { $0.tile == tile } }
                .sorted { $0.floatDistance(to: tankTile) < $1.floatDistance(to: tankTile) }
                .prefix(treeTripCandidates)
                .map { (tile: $0, maxCost: treeTripMaxCost + drive) }
        }
        var cheapest: Float = .infinity
        for (forest, maxCost) in candidates + stopCandidates + farCandidates {
            guard planPathToTarget(from: tankTile, to: forest), let path = route.path else { continue }
            cheapest = min(cheapest, path.totalCost)
            guard path.totalCost <= maxCost else { continue }
            NSLog("[Brain] Going for trees at (%d, %d), has %d, needs %d", forest.x, forest.y, stocks.trees, needed)
            state = .gettingTrees(TreeTrip(forest: forest, wantedTrees: min(Int32(kMaxTrees), max(needed, treeBudget)),
                                           neededTrees: needed, startTick: tickCount,
                                           pausedAttack: resumesPillAttack ? state.pillAttack : nil))
            return true
        }
        NSLog("[Brain] No trip for trees: %d forest tiles near, %d near the target, cheapest path %.0f",
              candidates.count, stopCandidates.count, cheapest)
        route.path = nil
        treeSupply.tripPause.start(at: tankTile, for: treeTripRetrySteps, now: tickCount)
        return false
    }

    /// Returns safe forest tiles within `idleTreeTripReach` tiles of
    /// `tankTile`, nearest first, that are at least `idleTreeTripSpacing`
    /// tiles from each other: `idleTreeTripCandidates` at most.
    private func distantForest(from tankTile: TilePos) -> [TilePos] {
        var found: [TilePos] = []
        for tile in world.forestTiles(near: tankTile, within: idleTreeTripReach) {
            guard found.count < idleTreeTripCandidates else { break }
            if !treesFail(at: tile), found.allSatisfy({ $0.floatDistance(to: tile) >= idleTreeTripSpacing }),
               builderIsSafe(at: tile, from: tile.vec2f) {
                found.append(tile)
            }
        }
        return found
    }

    /// Drives to forest, stops next to it and sends the builder for trees
    /// until the tank has the trees that the trip wants.
    func handleGettingTrees(cmd: GSRobotCommandState) {
        guard case .gettingTrees(var trip) = state else { return }
        // On the way, the tank may cross the range of a pillbox. It does not
        // stop there to wait for its builder.
        let crosses = Parameters.trees.treeTripCrossing && stocks.armour > treeTripMinArmour
            && distance(trip.forest.vec2f, gameState.tankposition) > treeTripStopDistance
        guard stocks.trees < trip.wantedTrees, tickCount - trip.startTick <= treeTripTimeout,
              gameState.builder != .dead, crosses || isOutOfPillFire else {
            finishTreeTrip(trip)
            return
        }
        if world.tile(at: trip.forest) != .forestTile || treesFail(at: trip.forest)
            || !builderIsSafe(at: trip.forest, from: trip.forest.vec2f) {
            // The builder took the trees of this tile, or cannot take them.
            guard let next = world.forestTiles(near: tankTile, within: treeTripReach)
                .first(where: { !treesFail(at: $0) && builderIsSafe(at: $0, from: $0.vec2f) }) else {
                finishTreeTrip(trip)
                return
            }
            trip.forest = next
            state = .gettingTrees(trip)
            route.restart()
        }
        if distance(trip.forest.vec2f, gameState.tankposition) <= treeTripStopDistance {
            cmd.decelerate = true
            if gameState.builder == .inTank, world.builderCanWalk(from: gameState.tankposition, to: trip.forest) {
                builderJob = .road(tile: trip.forest, before: world.tile(at: trip.forest))
                cmd.sendBuilder(.BUILDERTREE, to: trip.forest)
            } else if gameState.builder == .inTank {
                noteFailedTrees(at: trip.forest)
            }
            return
        }
        if route.needsPlan {
            if !planPathToTarget(from: tankTile, to: trip.forest) {
                noteFailedTrees(at: trip.forest)
                return
            }
        }
        if let path = route.path, !path.isEmpty {
            followPathOverRoads(path, cmd: cmd, tolerance: SteeringController.travelTolerance)
        } else {
            cmd.decelerate = true
        }
    }

    /// Ends the trip for trees. The brain goes back to the pillbox attack
    /// that the trip served, or chooses its goal again.
    private func finishTreeTrip(_ trip: TreeTrip) {
        NSLog("[Brain] Trees: %d after the trip for %d", stocks.trees, trip.neededTrees)
        if stocks.trees < trip.neededTrees {
            treeSupply.tripPause.start(at: tankTile, for: treeTripRetrySteps, now: tickCount)
        }
        route.restart()
        state = trip.pausedAttack.map { .attackingPill($0) } ?? .scanning
    }
}
