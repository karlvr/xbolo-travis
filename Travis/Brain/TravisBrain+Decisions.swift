//
//  TravisBrain+Decisions.swift
//  Travis
//
//  The decision records of the brain: at each new goal, the goal, the other
//  goals with the costs that the brain gives them, and the situation. Also
//  the forced goal of a test.
//

import Foundation
import BoloKit

extension TravisBrain {

    // MARK: - Goals

    /// The goal that the brain works on in its current state, or nil while it
    /// has none, for example while it looks for one.
    var currentGoal: GoalKey? {
        switch state {
        case .navigatingToBase, .attackingBase:
            guard let base = baseAttack.target else { return nil }
            return GoalKey(kind: base.ownership == .neutral ? "neutralBase"
                           : (base.ownership == .hostile ? "enemyBase" : "friendlyBase"), target: base.number)
        case .retreatingToRefuel, .refueling:
            return GoalKey(kind: "refuel", target: refuel.base?.number)
        case .attackingPill:
            return GoalKey(kind: "pill", target: pillAttack?.pill)
        case .fightingTank:
            return GoalKey(kind: "fight", target: fight.player)
        case .gettingTrees:
            return GoalKey(kind: "trees", target: nil)
        case .exploring:
            return GoalKey(kind: "explore", target: nil)
        case .defending:
            switch defence?.asset {
            case .base(let number): return GoalKey(kind: "defendBase", target: number)
            case .pill(let number): return GoalKey(kind: "defendPill", target: number)
            case nil: return GoalKey(kind: "defend", target: nil)
            }
        case .escaping:
            return GoalKey(kind: "escape", target: nil)
        case .buildingBoat:
            return GoalKey(kind: "boat", target: nil)
        case .repairingPill:
            return GoalKey(kind: "repair", target: repairs.trip?.pill)
        case .spiking:
            return GoalKey(kind: "spike", target: spikes.plan?.target)
        case .angeringPill:
            return GoalKey(kind: "angerPill", target: fortWork.angryPill?.pill)
        case .fetchingBuilder:
            return GoalKey(kind: "fetchBuilder", target: nil)
        case .landingWork:
            return GoalKey(kind: "landing", target: nil)
        case .shootingBuilder:
            return GoalKey(kind: "shootBuilder", target: nil)
        case .scanning:
            return nil
        }
    }

    /// Notes the rule that chooses a goal on this step, for the decision
    /// record. It does not change play.
    func noteRule(_ name: String) {
        guard DecisionRecorder.isEnabled else { return }
        decisions.rule = name
    }

    /// Adds a decision record when the goal differs from the goal of the
    /// last step. Call this once per step, after the brain has chosen. It
    /// reads the state of the brain and does not change play.
    func recordDecision(from previous: BrainState, gameState: GSRobotGameState, tankTile: TilePos) {
        guard DecisionRecorder.isEnabled else { return }
        let goal = currentGoal
        defer {
            decisions.lastGoal = goal
            decisions.rule = nil
        }
        guard let goal = goal, goal != decisions.lastGoal else { return }
        var chosen: [String: Any] = ["kind": goal.kind]
        if let target = goal.target { chosen["target"] = target }
        if let tile = goalTile { chosen["x"] = tile.x; chosen["y"] = tile.y }
        var record: [String: Any] = [
            "gameTick": Int(gameState.tick),
            "from": "\(previous)",
            "state": "\(state)",
            "goal": chosen,
            "situation": decisionSituation(gameState: gameState, tankTile: tankTile),
            "options": decisionOptions(tankTile: tankTile, gameState: gameState),
        ]
        if let rule = decisions.rule { record["rule"] = rule }
        decisions.add(record)
    }

    /// Returns a number rounded to two places, for a record.
    private func rounded(_ value: Float) -> NSDecimalNumber {
        NSDecimalNumber(string: String(format: "%.2f", value))
    }

    /// The situation of the player for a decision record.
    func decisionSituation(gameState: GSRobotGameState, tankTile: TilePos) -> [String: Any] {
        let tank = gameState.tankposition
        let nearest = world.enemyTanks.map { distance($0.position, tank) }.min()
        var situation: [String: Any] = [
            "shells": Int(stocks.shells), "armour": Int(stocks.armour), "trees": Int(stocks.trees),
            "mines": Int(stocks.mines), "carriedPills": Int(stocks.pills),
            "tile": [tankTile.x, tankTile.y], "builder": Int(gameState.builderstate),
            "boat": gameState.tankhasboat != 0,
            "minute": rounded(Float(gameState.tick) / Float(60 * kTicksPerSec)),
            "ownBases": world.friendlyBases.count, "enemyBases": world.hostileBases.count,
            "neutralBases": world.neutralBases.count,
            "ownPills": world.pills.filter { $0.ownership == .friendly }.count,
            "enemyPills": world.pills.filter { $0.ownership == .hostile && $0.owner >= 0 }.count,
            "neutralPills": world.pills.filter { $0.ownership == .hostile && $0.owner < 0 }.count,
            "hunted": fightOrFlight.isHunted,
            "readyForPills": readyToAttackPills,
            "posture": "\(posture.strategy)/\(posture.care)",
            "focus": "\(playFocus)",
        ]
        if let nearest = nearest { situation["enemyDistance"] = rounded(nearest) }
        if let threat = fightOrFlight.threat { situation["enemyArmour"] = rounded(threat.armour) }
        return situation
    }

    /// The goals that the brain could choose, each with the cost that the
    /// brain gives it in its first ranking. Lower costs are better. The
    /// costs are those of `pickTargetBase`, of the first ranking in
    /// `pickTargetPill` (before the search for a way to shoot) and of
    /// `rankedRefuelBases`.
    func decisionOptions(tankTile: TilePos, gameState: GSRobotGameState) -> [String: Any] {
        func place(_ pos: TilePos) -> [String: Any] {
            ["x": pos.x, "y": pos.y, "distance": rounded(pos.floatDistance(to: tankTile))]
        }
        let neutral: [[String: Any]] = world.neutralBases.map { base in
            var entry = place(base.pos)
            entry["id"] = base.number
            entry["cost"] = rounded(baseTargetCost(base, from: tankTile))
            entry["blocked"] = route.unreachable[base.pos] != nil
            return entry
        }
        let enemy: [[String: Any]] = world.hostileBases.map { base in
            let armour = hostileArmour.armour(of: base.number, at: gameTick) ?? BaseArmourEstimates.maxArmour
            var entry = place(base.pos)
            entry["id"] = base.number
            entry["armour"] = rounded(armour)
            entry["cost"] = rounded(hostileTargetCost(base, from: tankTile))
            entry["covered"] = !world.pillsInRange(base.pos).isEmpty
            entry["blocked"] = route.unreachable[base.pos] != nil
            return entry
        }
        let pills: [[String: Any]] = world.pills.filter { $0.ownership == .hostile }.map { pill in
            let covering = world.pills.filter { other in
                other.number != pill.number && other.ownership == .hostile && other.armorLevel > 0
                    && other.pos.floatDistance(to: pill.pos) <= WorldModel.pillRange
            }.count
            let cost = pill.armorLevel == 0 ? pill.pos.floatDistance(to: tankTile)
                : pill.pos.floatDistance(to: tankTile) + 2.0 * Float(pill.armorLevel) + 40.0 * Float(covering)
            var entry = place(pill.pos)
            entry["id"] = pill.number
            entry["armour"] = pill.armorLevel
            entry["owner"] = pill.owner
            entry["covering"] = covering
            entry["interval"] = rounded(pillHeat.fireInterval(of: pill.number))
            entry["cost"] = rounded(cost)
            entry["blocked"] = route.unreachable[pill.pos] != nil
            return entry
        }
        let refuel: [[String: Any]] = rankedRefuelBases(near: tankTile).prefix(5).map { ranked in
            var entry = place(ranked.base.pos)
            entry["id"] = ranked.base.number
            entry["cost"] = rounded(ranked.cost)
            entry["defended"] = isDefended(ranked.base)
            return entry
        }
        let fights: [[String: Any]] = world.enemyTanks.map { enemy in
            var entry: [String: Any] = ["player": enemy.player,
                                        "distance": rounded(distance(enemy.position, gameState.tankposition)),
                                        "armour": rounded(enemyWatch.armour(of: enemy.player, at: gameState.tick))]
            entry["x"] = rounded(enemy.position.x)
            entry["y"] = rounded(enemy.position.y)
            return entry
        }
        let forests = treeStockForests(near: tankTile, within: forcedTreeTripTiles)
        var stock: [String: Any] = ["ready": isReadyForTreeStockTrip(gameState: gameState, tankTile: tankTile),
                                    "forests": forests.count]
        if let nearest = forests.first { stock["nearest"] = place(nearest) }
        if let best = cheapestTreeStockPath(to: forests, tankTile: tankTile, maxCost: forcedTreeTripMaxCost) {
            var trip = place(best.forest)
            trip["cost"] = rounded(best.cost)
            stock["trip"] = trip
        }
        return ["neutralBases": neutral, "enemyBases": enemy, "pills": pills, "refuel": refuel, "fights": fights,
                "fightAdvice": "\(fightOrFlight.advice)", "treeStock": stock]
    }

    // MARK: - Forced goal

    /// The farthest forest, in tiles, for a forced trip for trees and for
    /// the trips for trees in a decision record.
    var forcedTreeTripTiles: Float { 10 }

    /// The most path cost of a forced trip for trees.
    var forcedTreeTripMaxCost: Float { 3 * forcedTreeTripTiles }

    /// Makes the brain take the forced goal of a test (`ForcedGoal`) at the
    /// first step at or after its tick, while the tank lives. A goal that the
    /// brain cannot take, such as a base that it does not know, ends the
    /// forcing without a change. Call this once per step after the brain has
    /// chosen.
    ///
    /// The kind "trees" starts a short trip for trees, with the target as the
    /// trees to get, to safe forest within `forcedTreeTripTiles` tiles. It
    /// needs the same conditions as a trip for the tree stock.
    func applyForcedGoal(tankTile: TilePos, gameState: GSRobotGameState) {
        guard let forced = decisions.forced, gameTick >= forced.tick else { return }
        decisions.forced = nil
        switch forced.kind {
        case "base":
            guard let base = world.bases.first(where: { $0.number == forced.target }), base.ownership != .friendly else {
                NSLog("[Brain] Forced goal: no base %d to take", forced.target)
                return
            }
            baseAttack.target = base
            planPathToTarget(from: tankTile, to: base.pos, breakWalls: true)
            state = .navigatingToBase
        case "pill":
            guard let pill = world.pill(number: forced.target), pill.ownership == .hostile else {
                NSLog("[Brain] Forced goal: no pillbox %d to take", forced.target)
                return
            }
            startPillAttack(pill)
        case "refuel":
            guard let base = world.friendlyBases.first(where: { $0.number == forced.target }) else {
                NSLog("[Brain] Forced goal: no friendly base %d", forced.target)
                return
            }
            refuel.base = base
            route.path = nil
            route.replanCounter = replanInterval
            state = tankTile == base.pos ? .refueling : .retreatingToRefuel
        case "trees":
            let forests = treeStockForests(near: tankTile, within: forcedTreeTripTiles)
            guard isReadyForTreeStockTrip(gameState: gameState, tankTile: tankTile),
                  startTreeStockTrip(to: forests, tankTile: tankTile, maxCost: forcedTreeTripMaxCost,
                                     wantedTrees: Int32(min(forced.target, kMaxTrees)), gameState: gameState)
            else {
                NSLog("[Brain] Forced goal: no trip for trees")
                return
            }
        default:
            NSLog("[Brain] Forced goal: unknown kind %@", forced.kind)
            return
        }
        noteRule("forced")
        NSLog("[Brain] Forced goal at tick %d: %@ %d", gameTick, forced.kind, forced.target)
    }
}
