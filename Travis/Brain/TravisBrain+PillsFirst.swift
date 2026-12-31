//
//  TravisBrain+PillsFirst.swift
//  Travis
//
//  Pillboxes before enemy bases: the rules that take pillboxes first, keep
//  trees for their takes, and mine the enemy bases that the tank passes
//  instead of shooting them.
//

import Foundation
import BoloKit

extension TravisBrain {

    /// True when a live pillbox comes before an enemy base
    /// (`TakeParameters.pillsFirst`).
    var pillsFirst: Bool { TakeParameters.active.pillsFirst > 0 }

    /// Starts the attack on the live pillbox `pill`, or first a trip for
    /// trees when the tank has fewer than `TakeParameters.pillTreeStock`
    /// trees. Walls and roads for the take use trees, and the forest near a
    /// pillbox is often in its range. After the trip, the brain chooses its
    /// goal again.
    func startLivePillAttack(_ pill: PillInfo, gameState: GSRobotGameState, tankTile: TilePos) {
        let stock = Int32(TakeParameters.active.pillTreeStock)
        if TakeParameters.active.treesBeforeAllPills > 0 {
            // `startTreesBeforePillAttack` gets the trees after the scan.
            startPillAttack(pill)
            return
        }
        if stock > 0, pill.armorLevel > 0, gameState.tanktrees < stock, TakeParameters.active.treeDetourTiles > 0 {
            startPillAttack(pill)
            if startTreeTripOnTheWay(to: pill, needed: stock, gameState: gameState, tankTile: tankTile) {
                noteRule("treesOnTheWay")
            }
            return
        }
        if stock > 0, pill.armorLevel > 0, gameState.tanktrees < stock,
           startTreeTrip(needed: stock, resumesPillAttack: false, toward: pill.pos, gameState: gameState,
                         tankTile: tankTile) {
            NSLog("[Brain] Trees for pillbox %d first: %d trees", pill.number, gameState.tanktrees)
            noteRule("treesForPill")
            return
        }
        startPillAttack(pill)
    }

    /// Starts a trip for trees with `TakeParameters.treesBeforeAllPills`,
    /// when the brain went from `stateBefore` (a scan) to a new attack on a
    /// live pillbox in this step and the tank has fewer than
    /// `TakeParameters.pillTreeStock` trees. With `treeDetourTiles` the trip
    /// goes only to forest on the way (`startTreeTripOnTheWay`), else to the
    /// nearest safe forest toward the pillbox. After the trip the attack
    /// goes on. Without a trip the attack starts at once.
    func startTreesBeforePillAttack(from stateBefore: BrainState, gameState: GSRobotGameState, tankTile: TilePos) {
        let stock = Int32(TakeParameters.active.pillTreeStock)
        guard TakeParameters.active.treesBeforeAllPills > 0, stock > 0, stateBefore == .scanning,
              state == .attackingPill, gameState.tanktrees < stock, let attack = pillAttack, attack.take == nil,
              let pill = world.pills.first(where: { $0.number == attack.pill }), pill.armorLevel > 0 else { return }
        if TakeParameters.active.treeDetourTiles > 0 {
            if startTreeTripOnTheWay(to: pill, needed: stock, gameState: gameState, tankTile: tankTile) {
                noteRule("treesOnTheWay")
            }
        } else if startTreeTrip(needed: stock, resumesPillAttack: true, toward: pill.pos, gameState: gameState,
                                tankTile: tankTile) {
            NSLog("[Brain] Trees for pillbox %d first: %d trees", pill.number, gameState.tanktrees)
            noteRule("treesForPill")
        }
    }

    /// Starts a trip for trees on the way to the pillbox `pill`, whose attack
    /// has started: to the safe forest tile that adds the least to the drive,
    /// at most `TakeParameters.treeDetourTiles` tiles in a straight line, out
    /// of the range of hostile pillboxes, with a path that costs at most
    /// `treeTripMaxCost`. After the trip the attack goes on. Returns true
    /// when the trip started. It does not start while the builder is out, in
    /// a boat, in the range of a hostile pillbox, or soon after a trip that
    /// failed.
    func startTreeTripOnTheWay(to pill: PillInfo, needed: Int32, gameState: GSRobotGameState,
                               tankTile: TilePos) -> Bool {
        guard tickCount >= treeSupply.tripBlockedUntil, gameState.builderstate == 1, gameState.tankhasboat == 0,
              world.pillsThreatening(tankTile).isEmpty else { return false }
        let detour = TakeParameters.active.treeDetourTiles
        let direct = pill.pos.floatDistance(to: tankTile)
        func added(_ tile: TilePos) -> Float {
            tile.floatDistance(to: tankTile) + tile.floatDistance(to: pill.pos) - direct
        }
        let reach = Int(min(Float(treeTripReach) + detour, direct + detour).rounded(.up))
        let candidates = world.forestTiles(near: tankTile, within: reach)
            .filter { tile in
                added(tile) <= detour && !groundWork.failedRoads.contains(tile) && world.pillsThreatening(tile).isEmpty
                    && builderIsSafe(at: tile, from: tile.vec2f)
            }
            .sorted { added($0) < added($1) }
            .prefix(treeTripCandidates)
        for forest in candidates {
            guard planPathToTarget(from: tankTile, to: forest), let path = route.path,
                  path.totalCost <= treeTripMaxCost else { continue }
            NSLog("[Brain] Trees at (%d, %d) on the way to pillbox %d: %.1f tiles more, has %d trees", forest.x, forest.y,
                  pill.number, added(forest), gameState.tanktrees)
            treeSupply.trip = TreeTrip(forest: forest, wantedTrees: min(Int32(kMaxTrees), max(needed, passingTreeTarget)),
                                neededTrees: needed, startTick: tickCount, resumesPillAttack: true)
            state = .gettingTrees
            return true
        }
        route.path = nil
        route.replanCounter = replanInterval
        return false
    }

    /// Returns the live pillbox to attack before a raid because it stands
    /// within `TakeParameters.homePillTiles` tiles of a friendly base, or
    /// nil. The choice among those pillboxes is that of `pickTargetPill`.
    func homePill(tankTile: TilePos, gameState: GSRobotGameState) -> PillInfo? {
        let reach = TakeParameters.active.homePillTiles
        guard reach > 0, world.hasOpponents else { return nil }
        return pickTargetPill(tankTile: tankTile, gameState: gameState, includeLive: true) { pill in
            pill.armorLevel > 0 && world.friendlyBases.contains { $0.pos.floatDistance(to: pill.pos) <= reach }
        }
    }

    /// The shells or armour that a base must be able to give now, by its
    /// estimate, to count as a base that can give.
    var givingBaseMinimum: Float { 5 }

    /// Returns true when the friendly `base` can give the tank at least
    /// `givingBaseMinimum` shells or armour now, by the estimate of its
    /// stocks.
    func canGive(_ base: BaseInfo) -> Bool {
        let given = stocksOf(base, at: gameTick).given(to: refuelPlanner().needs)
        return given.shells >= givingBaseMinimum || given.armour >= givingBaseMinimum
    }

    /// Returns the best refuel base by `rankedRefuelBases` that can give
    /// (`canGive`), or nil when no base can.
    func givingRefuelBase(near tankTile: TilePos, excluding: Set<Int> = []) -> BaseInfo? {
        rankedRefuelBases(near: tankTile, excluding: excluding).first { canGive($0.base) }?.base
    }

    /// Returns the tiles by which `base` counts as nearer in the choice of a
    /// refuel base: `TakeParameters.forestBaseTiles` when safe forest lies
    /// within `builderReach` of it and the tank has fewer trees than it gets on the
    /// way (`passingTreeTarget`), else 0. The builder gets trees there while
    /// the tank refuels.
    func forestBaseBonus(_ base: BaseInfo) -> Float {
        let bonus = TakeParameters.active.forestBaseTiles
        guard bonus > 0, stocks.trees < passingTreeTarget,
              world.forestTiles(near: base.pos, within: Int(builderReach)).contains(where: { builderIsSafe(at: $0, from: base.pos.vec2f) })
        else { return 0 }
        return bonus
    }

    /// The trees up to which the builder gets trees next to the tank on the
    /// way: a full stock with `TakeParameters.greedyTrees`, else the tree
    /// budget, and at least the tree stock while `TakeParameters.treeStock`
    /// is above 0.
    var passingTreeTarget: Int32 {
        let target = TakeParameters.active.greedyTrees > 0 ? Int32(kMaxTrees) - 1 : treeBudget
        return TakeParameters.active.treeStock > 0 ? max(target, treeStockTarget) : target
    }

    /// Returns a tile next to an enemy base for a mine of the builder, or nil
    /// when there is none. The base lies within `builderReach` of the tank,
    /// no hostile pillbox covers it, and the builder has laid fewer than
    /// `TakeParameters.mineEnemyBases` mines at it. The tile is grass, road,
    /// swamp, rubble or forest that the builder can walk to safely, the one
    /// nearest to the tank. The tank does not mine a base that it raids now,
    /// and needs a mine to lay.
    func enemyBaseMineSpot(gameState: GSRobotGameState) -> TilePos? {
        let limit = Int(TakeParameters.active.mineEnemyBases)
        guard limit > 0, world.hasOpponents, gameState.tankmines > 0 else { return nil }
        let position = gameState.tankposition
        let minable: [GSTileType] = [.grassTile, .roadTile, .swampTile, .rubbleTile, .forestTile]
        // The base of a raid in progress becomes the player's own.
        let raided = state == .navigatingToBase || state == .attackingBase ? baseAttack.target?.pos : nil
        var best: (tile: TilePos, distance: Float)?
        for base in world.hostileBases where base.pos != raided
            && distance(position, base.pos.vec2f) <= builderReach
            && (mineWork.atEnemyBases[base.number]?.count ?? 0) < limit
            && world.pillsThreatening(base.pos).isEmpty {
            for dy in -1...1 {
                for dx in -1...1 where dx != 0 || dy != 0 {
                    let tile = TilePos(x: base.pos.x + dx, y: base.pos.y + dy)
                    let d = distance(position, tile.vec2f)
                    guard d <= builderReach, d < best?.distance ?? .infinity,
                          minable.contains(world.tile(at: tile)),
                          builderIsSafe(at: tile), world.builderCanWalk(from: position, to: tile) else { continue }
                    best = (tile, d)
                }
            }
        }
        return best?.tile
    }

    /// Notes a mine of the builder at `tile` next to an enemy base.
    func noteEnemyBaseMine(at tile: TilePos) {
        guard let base = world.hostileBases.first(where: {
            abs($0.pos.x - tile.x) <= 1 && abs($0.pos.y - tile.y) <= 1
        }) else { return }
        mineWork.atEnemyBases[base.number, default: []].insert(tile)
    }
}
