//
//  TravisBrain+Shelter.swift
//  Travis
//
//  Builds walls between a pillbox and a base, so that a weak tank can refuel
//  behind them.
//

import Foundation
import BoloKit

/// A refuel behind walls: the base, the pillbox that covers it, and the tiles
/// between them where the builder puts walls.
struct ShelterPlan {
    let base: Int
    let pill: Int
    let walls: [TilePos]
    /// The tile out of the range of each pillbox where the tank waits for the
    /// builder.
    let stage: TilePos
    /// The step at which the plan began.
    let startStep: Int
    /// The orders that the builder got.
    var orders = 0
}

/// The preparation of a refuel behind walls.
struct ShelterWork {
    /// The refuel behind walls that the tank prepares now, or nil.
    var plan: ShelterPlan?
    /// True while the tank gets the trees for a shelter.
    var getsTrees = false
    /// The step of the last order for a wall of `shelterWork.plan`.
    var lastOrder: Int?
}

extension TravisBrain {

    /// The stocks that a base needs to be worth the walls.
    var shelterBaseStock: Float { 20 }
    /// The distance in tiles within which the tank goes to such a base.
    var shelterReach: Float { 40 }
    /// The most distance in tiles from the tank to a wall for the builder.
    var shelterBuilderReach: Float { 11 }
    /// The steps after which the tank gives up the walls: 50 seconds.
    var shelterTimeout: Int { 2500 }

    /// The trees that the walls of a shelter cost.
    private var shelterTrees: Int32 { wallTrees * Int32(TakeParameters.active.shelterWalls) }

    /// True while a weak tank gets the trees for a shelter. It does not
    /// retreat then, unless an enemy tank is near.
    var isOnShelterTrip: Bool {
        shelterWork.getsTrees && fightOrFlight.threat == nil && (state == .gettingTrees || state == .scanning)
    }

    /// Plans walls for the nearest friendly base with stocks that one
    /// pillbox covers. The plan does not check the trees. Returns nil when
    /// the tank has no builder, when an enemy tank is near, or when no base
    /// fits.
    func planShelter(near tankTile: TilePos) -> ShelterPlan? {
        let count = Int(TakeParameters.active.shelterWalls)
        guard count > 0, builderWatch.lastState == 1,
              fightOrFlight.threat == nil else { return nil }
        let bases = world.friendlyBases.filter { base in
            let stock = stocksOf(base, at: gameTick)
            return world.pillsThreatening(base.pos).count == 1 && base.pos.floatDistance(to: tankTile) <= shelterReach
                && !isDeadly(base) && route.unreachable[base.pos] == nil
                && stock.shells >= shelterBaseStock && stock.armour >= shelterBaseStock
        }.sorted { $0.pos.floatDistance(to: tankTile) < $1.pos.floatDistance(to: tankTile) }
        for base in bases.prefix(3) {
            guard let pill = world.pillsThreatening(base.pos).first else { continue }
            // The walls nearest the base cover the most of it. The builder puts
            // the far one up first, because a wall stops the builder too.
            let walls = Array(world.pillLineTiles(from: pill.pos, to: base.pos).suffix(count))
            guard walls.count == count, walls.allSatisfy(canTakeWall),
                  let path = pathfinder.findPath(from: tankTile, to: base.pos, breakWalls: false),
                  let stage = path.waypoints.last(where: { tile in
                      world.pillsInRange(tile).isEmpty && walls.allSatisfy {
                          $0.floatDistance(to: tile) <= shelterBuilderReach
                              && world.builderCanWalk(from: tile.vec2f, to: $0)
                      }
                  }) else { continue }
            return ShelterPlan(base: base.number, pill: pill.number, walls: walls, stage: stage, startStep: tickCount)
        }
        return nil
    }

    /// Returns true when the builder can put a wall on `tile` as it is.
    private func canTakeWall(_ tile: TilePos) -> Bool {
        guard world.base(at: tile) == nil, !world.pills.contains(where: { $0.pos == tile }) else { return false }
        switch world.tile(at: tile) {
        case .grassTile, .roadTile, .swampTile, .craterTile, .rubbleTile, .wallTile, .damagedWallTile: return true
        default: return false
        }
    }

    /// Returns true when a weak tank gets too little at each safe base: none
    /// can give it `shelterBaseStock` armour and shells, or what it lacks.
    func needsShelter(tankTile: TilePos) -> Bool {
        guard TakeParameters.active.shelterWalls > 0 else { return false }
        let needs = refuelPlanner().needs
        return !rankedRefuelBases(near: tankTile).contains { ranked in
            let given = stocksOf(ranked.base, at: gameTick).given(to: needs)
            return given.armour >= min(needs.armour, shelterBaseStock) && given.shells >= min(needs.shells, shelterBaseStock)
        }
    }

    /// Sends the tank to refuel behind walls, or first to near forest when it
    /// has too few trees. Returns false when the tank is not weak, no plan
    /// exists, or it finds no trees.
    func startShelterRefuel(gameState: GSRobotGameState, tankTile: TilePos) -> Bool {
        let hadTrip = shelterWork.getsTrees
        shelterWork.getsTrees = false
        guard TakeParameters.active.shelterWalls > 0,
              stocks.armour < calmRefuelMinArmour || Float(stocks.shells) < RefuelPlanner.goOnShells,
              let plan = planShelter(near: tankTile), let base = world.friendlyBases.first(where: { $0.number == plan.base })
        else {
            if tickCount % 500 == 0 {
                NSLog("[Brain] No shelter plan: %d armour, %d shells, %d trees, builder state %d, enemy near %@", stocks.armour,
                      stocks.shells, stocks.trees, builderWatch.lastState, fightOrFlight.threat == nil ? "no" : "yes")
            }
            return false
        }
        if stocks.trees < shelterTrees {
            // One trip only: a trip that got nothing would fail again.
            guard !hadTrip, startTreeTrip(needed: shelterTrees, resumesPillAttack: false, toward: base.pos,
                                          gameState: gameState, tankTile: tankTile) else { return false }
            NSLog("[Brain] Trees first for the shelter against pillbox %d", plan.pill)
            shelterWork.getsTrees = true
            return true
        }
        NSLog("[Brain] Shelter against pillbox %d: %d walls for the base at (%d, %d), %d armour, %d shells and %d trees",
              plan.pill, plan.walls.count, base.pos.x, base.pos.y, stocks.armour, stocks.shells, stocks.trees)
        noteRule("shelter")
        shelterWork.plan = plan
        refuel.base = base
        route.path = nil
        route.replanCounter = replanInterval
        state = .retreatingToRefuel
        return true
    }

    /// Drives the tank to the stage of the shelter plan and orders the walls.
    /// Returns false when the walls stand or the plan has failed; then the
    /// tank goes on to the base, or gives the base up.
    func handleShelter(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) -> Bool {
        guard let plan = shelterWork.plan else { return false }
        guard refuel.base?.number == plan.base, let base = refuel.base, world.base(at: base.pos)?.ownership == .friendly,
              world.pill(number: plan.pill).map({ $0.ownership == .hostile && $0.armorLevel > 0 }) ?? false else {
            shelterWork.plan = nil
            return false
        }
        let missing = plan.walls.first { ![.wallTile, .damagedWallTile].contains(world.tile(at: $0)) }
        guard let wall = missing else {
            // The builder comes back before the tank drives into the range.
            if gameState.builderstate != 1, tickCount - plan.startStep <= shelterTimeout {
                cmd.decelerate = true
                return true
            }
            NSLog("[Brain] The shelter at the base at (%d, %d) stands after %d steps", base.pos.x, base.pos.y,
                  tickCount - plan.startStep)
            shelterWork.plan = nil
            return false
        }
        let failed = tickCount - plan.startStep > shelterTimeout || fightOrFlight.threat != nil
            || (gameState.builderstate == 1 && (gameState.tanktrees < wallTrees || plan.orders > plan.walls.count + 1))
        if failed {
            NSLog("[Brain] No shelter at the base at (%d, %d): %d orders, %d trees, builder state %d", base.pos.x, base.pos.y,
                  plan.orders, gameState.tanktrees, gameState.builderstate)
            refuel.deadlyBases[base.number] = tickCount + calmRefuelPause
            shelterWork.plan = nil
            state = .scanning
            cmd.decelerate = true
            return true
        }
        guard tankTile == plan.stage || plan.orders > 0 else {
            if route.replanCounter >= replanInterval || route.path == nil {
                planPathToTarget(from: tankTile, to: plan.stage)
            }
            if let path = route.path, !path.isEmpty {
                applySteeringToCmd(steering.followPath(path, gameState: gameState, tolerance: SteeringController.exactPath), cmd: cmd)
            }
            return true
        }
        cmd.decelerate = true
        if gameState.builderstate == 1, gameState.tankspeed < 1, cmd.buildercommand == .BUILDERNILL {
            // The pillbox fires only at a tank, and the tank is out of its
            // range, so the builder is safe in it.
            guard !hazards.threatens(from: gameState.tankposition, to: wall, world: world) else { return true }
            if shelterWork.lastOrder.map({ tickCount - $0 > 50 }) ?? true {
                NSLog("[Brain] Builder: wall at (%d, %d) for the shelter against pillbox %d", wall.x, wall.y, plan.pill)
                shelterWork.lastOrder = tickCount
                shelterWork.plan?.orders += 1
            }
            cmd.buildercommand = .BUILDERWALL
            cmd.builderx = Int32(wall.x)
            cmd.buildery = Int32(wall.y)
        }
        return true
    }
}
