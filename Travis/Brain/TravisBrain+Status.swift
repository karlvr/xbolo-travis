//
//  TravisBrain+Status.swift
//  Travis
//
//  What the tank does now, for the brain and for debugging.
//

import Foundation
import BoloKit

extension TravisBrain {

    /// Returns the state, the goal tile and the planned path of the brain,
    /// and with `XBDECISIONS` the decision records since the last call
    /// under "decisions".
    public func debugInfo() -> [String: Any]? {
        var info: [String: Any] = ["state": "\(state.kind)", "pathVersion": route.version]
        if let attack = state.pillAttack {
            // The phase name without its values, such as "cooling".
            info["phase"] = String("\(attack.phase)".prefix { $0 != "(" })
        }
        if let goal = goalTile {
            info["target"] = [goal.x, goal.y]
        }
        if let path = route.path {
            if route.debugWaypoints?.version != route.version {
                route.debugWaypoints = (route.version, path.waypoints.map { [$0.x, $0.y] })
            }
            info["path"] = route.debugWaypoints?.waypoints
        }
        // The decision records go out once each.
        if DecisionRecorder.isEnabled {
            let records = decisions.take()
            if !records.isEmpty { info["decisions"] = records }
        }
        return info
    }

    /// True when no hostile pillbox can hit the tank on its tile: none is in
    /// range, or walls stop the shells.
    var isOutOfPillFire: Bool { world.pillsThreatening(tankTile).isEmpty }

    /// True when the brain tries to drive somewhere in its current state. It
    /// is false while the tank waits on purpose, for example on a base to
    /// refuel or in range of a base that it attacks.
    var isMovingState: Bool {
        // A tank that fills up with trees at forest stands on purpose.
        if treeSupply.forestStopTick != nil { return false }
        // So does a tank that waits for its builder.
        if tickCount - builderWatch.lastWaitStep <= 1 { return false }
        switch state {
        case .retreatingToRefuel:
            // A tank that hides in forest, or that waits for a pillbox to
            // calm down, waits on purpose.
            return hiding.spot?.arrivedTick == nil && !refuel.waitsForCalm && (shelterWork.plan?.orders ?? 0) == 0
        case .navigatingToBase, .exploring, .escaping, .fetchingBuilder, .repairingPill:
            return true
        case .spiking(let plan):
            // The tank waits on purpose on the stand tile of a spike.
            return tilePosFromVec2f(lastTankPosition).floatDistance(to: plan.stand) > 1
        case .landingWork(let work):
            // The tank waits on purpose while the builder walls in a
            // landing tile.
            return !work.waiting
        case .gettingTrees(let trip):
            // The tank waits next to the forest while the builder works.
            return distance(trip.forest.vec2f, lastTankPosition) > treeTripStopDistance
        case .buildingBoat(let site):
            return tilePosFromVec2f(lastTankPosition) != site.stand
        case .attackingPill(let attack):
            // While the builder builds the walls, the tank waits on purpose
            // at the staging tile.
            if case .buildingWalls = attack.phase, let take = attack.take,
               tilePosFromVec2f(lastTankPosition).distance(to: take.staging) <= 1 {
                return false
            }
            // Out of range, it waits on purpose for a pillbox to cool.
            if case .cooling = attack.phase { return false }
            return !attack.underFire
        case .defending(let defence):
            // On its stand tile, the tank waits on purpose.
            return tilePosFromVec2f(lastTankPosition) != defence.stand
        case .scanning, .attackingBase, .refueling, .fightingTank, .angeringPill, .shootingBuilder:
            return false
        }
    }

    /// The tile that the brain drives to in its current state, if any.
    var goalTile: TilePos? {
        switch state {
        case .navigatingToBase(let base), .attackingBase(let base), .refueling(let base):
            return base.pos
        case .retreatingToRefuel(let base):
            return base?.pos
        case .exploring(let place):
            return place?.tile
        case .escaping(let tile):
            return tile
        case .attackingPill(let attack):
            guard let pill = world.pill(number: attack.pill) else { return nil }
            return pill.armorLevel == 0 || attack.underFire ? pill.pos : attack.spot
        case .fightingTank:
            return fightTarget.map { tilePosFromVec2f($0.position) }
        case .buildingBoat(let site):
            return site.stand
        case .angeringPill(let number, _), .repairingPill(let number, _):
            return world.pill(number: number)?.pos
        case .fetchingBuilder:
            return tilePosFromVec2f(builderWatch.position)
        case .spiking(let plan):
            return plan.spot
        case .landingWork(let work):
            return work.tile
        case .gettingTrees(let trip):
            return trip.forest
        case .defending(let defence):
            return defence.stand
        case .scanning, .shootingBuilder:
            return nil
        }
    }
}
