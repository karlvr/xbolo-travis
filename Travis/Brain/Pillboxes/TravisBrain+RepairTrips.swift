//
//  TravisBrain+RepairTrips.swift
//  Travis
//
//  The drives to repair friendly pillboxes.
//

import Foundation
import BoloKit

/// The drives to repair badly damaged friendly pillboxes.
struct RepairTrips {
    /// The friendly pillboxes that get no other drive yet, by number.
    var paused = Cooldowns<Int>()
}

extension TravisBrain {

    /// The steps that a drive to repair a pillbox may take: about a second
    /// for each tile of `repairTripDistance`, and at least 30 seconds.
    var repairTripSteps: Int { max(1500, Int(repairTripDistance * 60)) }

    /// The steps before another drive to repair the same pillbox: a minute.
    var repairTripPause: Int { 3001 }

    /// The extra steps before another drive to repair a pillbox, after a
    /// drive that came under the fire of a hostile pillbox: 2 minutes.
    var repairUnderFirePause: Int { 6000 }

    /// The armour at or below which a friendly pillbox gets a repair drive.
    var repairTripArmour: Int32 { 7 }

    /// The tiles from the tank within which it drives to repair a pillbox.
    var repairTripDistance: Float { Parameters.forts.repairTrips }

    /// Returns the nearest friendly pillbox with `repairTripArmour` armour or
    /// less within `repairTripDistance` tiles and out of the builder's
    /// reach. Throws when there is none, or when the tank lacks trees or its
    /// builder. Each pillbox gets one drive a minute at most.
    func repairTripTarget() throws(GoalSkip) -> PillInfo {
        guard repairTripDistance > 0 else { throw .off }
        guard gameState.builder == .inTank else { throw GoalSkip("the builder is out") }
        let target = world.pills
            .filter { $0.pos.floatDistance(to: tankTile) <= repairTripDistance
                && (try? checkRepairTrip(to: $0, isStart: true)) != nil }
            .min { $0.pos.floatDistance(to: tankTile) < $1.pos.floatDistance(to: tankTile) }
        guard let target else { throw GoalSkip("no badly damaged friendly pillbox to drive to") }
        return target
    }

    /// Throws the reason when a drive to repair `pill` does not fit the
    /// situation. A start also needs the builder in the tank, a pillbox out of
    /// its reach that is not paused, and a race that the tank wins.
    func checkRepairTrip(to pill: PillInfo, isStart: Bool) throws(GoalSkip) {
        guard pill.ownership == .friendly else { throw GoalSkip("the pillbox is lost") }
        guard pill.armorLevel <= repairTripArmour else { throw GoalSkip("the pillbox is repaired") }
        guard !isRetrieving(pill.number) else { throw GoalSkip("the tank picks the pillbox up") }
        if isStart {
            guard !repairs.paused.isPaused(pill.number, at: tickCount) else { throw GoalSkip("a drive there ended lately") }
            guard distance(pill.pos.vec2f, gameState.tankposition) > builderReach else {
                throw GoalSkip("the builder reaches the pillbox from here")
            }
            guard gameState.builder == .inTank else { throw GoalSkip("the builder is out") }
        }
        guard hasTrees(1, for: isStart ? .repairTrip : .repairTripEnd) else { throw GoalSkip("no trees for the repair") }
        // A way in under the fire of a hostile pillbox costs the tank more
        // than the repair is worth.
        guard world.pillsThreatening(tankTile).isEmpty else { throw GoalSkip("a pillbox fires on the way") }
        if isStart {
            guard winsRepairRace(for: pill) else { throw GoalSkip("an enemy tank gets there first") }
        }
    }

    /// Starts the drive to repair `pill`.
    func startRepairTrip(to pill: PillInfo) {
        repairs.paused.pause(pill.number, for: repairTripPause, at: tickCount)
        route.restart()
        state = .repairingPill(number: pill.number, startTick: tickCount)
    }

    /// Returns true when the tank can reach `pill` before a visible enemy
    /// tank can reach it and shoot it down, with a margin of 5 seconds, or
    /// when the player sees no enemy tank. The tank drives at about 2 tiles
    /// a second, an enemy tank at grass speed, and each shell takes one
    /// armour off the pillbox, about 3 shells a second.
    func winsRepairRace(for pill: PillInfo) -> Bool {
        let ours = distance(pill.pos.vec2f, gameState.tankposition) / 2.0
        let theirs = world.enemyTanks
            .map { distance($0.position, pill.pos.vec2f) / kGrassMaxSpeed + Float(pill.armorLevel) / 3 }
            .min()
        guard let theirs, ours > theirs + 5 else { return true }
        NSLog("[Brain] No drive to repair pillbox %d: an enemy tank gets there first (%.0f s against %.0f s)",
              pill.number, ours, theirs)
        // Look again in about 10 seconds.
        repairs.paused.pause(pill.number, for: 501, at: tickCount)
        return false
    }

    /// Drives toward the damaged pillbox until the builder can reach
    /// it, and sends the builder to repair it. The drive ends when the
    /// pillbox is repaired or lost, or after 30 seconds.
    func handleRepairingPill(cmd: GSRobotCommandState) {
        guard case .repairingPill(let number, let startTick) = state, let pill = world.pill(number: number) else {
            state = .scanning
            return
        }
        do throws(GoalSkip) {
            guard tickCount - startTick <= repairTripSteps else { throw GoalSkip("it takes too long") }
            try checkRepairTrip(to: pill, isStart: false)
        } catch {
            NSLog("[Brain] The drive to repair pillbox %d ends: %@", pill.number, error.reason)
            if !world.pillsThreatening(tankTile).isEmpty {
                repairs.paused.pause(pill.number, for: repairUnderFirePause + repairTripPause, at: tickCount)
            }
            state = .scanning
            return
        }
        if distance(pill.pos.vec2f, gameState.tankposition) <= builderReach - 1, gameState.builder == .inTank,
           builderIsSafe(at: pill.pos), world.builderCanWalk(from: gameState.tankposition, to: pill.pos) {
            NSLog("[Brain] Builder: repair pillbox %d at (%d, %d)", pill.number, pill.pos.x, pill.pos.y)
            cmd.sendBuilder(.BUILDERPILL, to: pill.pos)
            cmd.decelerate = true
            state = .scanning
            return
        }
        if route.needsPlan {
            guard planPathToTarget(from: tankTile, to: pill.pos, breakWalls: false) else {
                NSLog("[Brain] The drive to repair pillbox %d ends: no path leads to it", pill.number)
                state = .scanning
                return
            }
        }
        if let path = route.path, !path.isEmpty {
            applySteeringToCmd(steering.followPath(path, gameState: gameState, tolerance: SteeringController.travelTolerance),
                               cmd: cmd)
        }
    }
}
