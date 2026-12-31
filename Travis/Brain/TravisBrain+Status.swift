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
        var info: [String: Any] = ["state": "\(state)", "pathVersion": route.version]
        if state == .attackingPill, let attack = pillAttack {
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

    /// True when the brain tries to drive somewhere in its current state. It
    /// is false while the tank waits on purpose, for example on a base to
    /// refuel or in range of a base that it attacks.
    var isMovingState: Bool {
        switch state {
        case .retreatingToRefuel:
            // A tank that hides in forest, or that waits for a pillbox to
            // calm down, waits on purpose.
            return hiding.spot?.arrivedTick == nil && refuel.calmCrossingTick == nil && (shelterWork.plan?.orders ?? 0) == 0
        case .navigatingToBase, .exploring, .escaping, .fetchingBuilder, .repairingPill:
            return true
        case .spiking:
            // The tank waits on purpose on the stand tile of a spike.
            return spikes.plan.map { tilePosFromVec2f(lastTankPosition).floatDistance(to: $0.stand) > 1 } ?? true
        case .landingWork:
            // The tank waits on purpose while the builder walls in a
            // landing tile.
            return !(landingWork?.waiting ?? false)
        case .gettingTrees:
            // The tank waits next to the forest while the builder works.
            return treeSupply.trip.map { distance($0.forest.vec2f, lastTankPosition) > treeTripStopDistance } ?? false
        case .buildingBoat:
            return boat.site.map { tilePosFromVec2f(lastTankPosition) != $0.stand } ?? false
        case .attackingPill:
            // While the builder builds the walls, the tank waits on purpose
            // at the staging tile.
            if let attack = pillAttack, case .buildingWalls = attack.phase, let take = attack.take,
               tilePosFromVec2f(lastTankPosition).distance(to: take.staging) <= 1 {
                return false
            }
            // Out of range, it waits on purpose for a pillbox to cool.
            if let attack = pillAttack, case .cooling = attack.phase { return false }
            return !(pillAttack?.underFire ?? false)
        case .defending:
            // On its stand tile, the tank waits on purpose.
            return defence.map { tilePosFromVec2f(lastTankPosition) != $0.stand } ?? false
        case .scanning, .attackingBase, .refueling, .fightingTank, .angeringPill, .shootingBuilder:
            return false
        }
    }

    /// The tile that the brain drives to in its current state, if any.
    var goalTile: TilePos? {
        switch state {
        case .navigatingToBase, .attackingBase:
            return baseAttack.target?.pos
        case .retreatingToRefuel, .refueling:
            return refuel.base?.pos
        case .exploring:
            return exploration.target
        case .escaping:
            return escapeTarget
        case .attackingPill:
            guard let attack = pillAttack, let pill = world.pill(number: attack.pill) else { return nil }
            return pill.armorLevel == 0 || attack.underFire ? pill.pos : attack.spot
        case .fightingTank:
            return fightTarget.map { tilePosFromVec2f($0.position) }
        case .buildingBoat:
            return boat.site?.stand
        case .angeringPill:
            return fortWork.angryPill.flatMap { world.pill(number: $0.pill)?.pos }
        case .fetchingBuilder:
            return tilePosFromVec2f(builderWatch.position)
        case .repairingPill:
            return repairs.trip.flatMap { world.pill(number: $0.pill)?.pos }
        case .spiking:
            return spikes.plan?.spot
        case .landingWork:
            return landingWork?.tile
        case .gettingTrees:
            return treeSupply.trip?.forest
        case .defending:
            return defence?.stand
        case .scanning, .shootingBuilder:
            return nil
        }
    }
}
