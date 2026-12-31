//
//  Route.swift
//  Travis
//
//  The path that the tank follows to its goal.
//

import Foundation

/// The path that the tank follows to its goal, when the brain searches for a new
/// one, and the places that it could not reach.
struct Route {
    /// The steps after which the brain searches for a new path: one second.
    static let planInterval = 50
    /// The failed searches after which the brain gives up a goal.
    static let maxFailures = 3
    /// The steps after which the brain tries an unreachable goal again.
    static let unreachableCooldown = 500

    /// The path that the tank follows now, or nil.
    var path: PathResult? {
        didSet { version += 1 }
    }
    /// The number of the current path. It changes each time the path changes.
    var version = 0
    /// The waypoints of the current path for `debugInfo`, made once per path.
    var debugWaypoints: (version: Int, waypoints: [[Int]])?
    /// The steps since the last search for a path.
    var stepsSincePlan = 0
    /// The searches in a row that found no path to the goal.
    var failCount = 0
    /// The goals that the tank could not reach.
    var unreachable = Cooldowns<TilePos>()

    /// True when the last search for a path is `planInterval` steps ago or more.
    var planIsOld: Bool { stepsSincePlan >= Self.planInterval }

    /// True when the brain must search for a path before the tank drives on.
    var needsPlan: Bool { planIsOld || path == nil }

    /// Makes the next check of `planIsOld` ask for a new search. The tank
    /// keeps its path until then.
    mutating func planSoon() { stepsSincePlan = Self.planInterval }

    /// Drops the path, and makes the brain search for a new one at once.
    mutating func restart() {
        path = nil
        planSoon()
    }

    /// Forgets the path and its failures, for a new tank.
    mutating func reset() {
        path = nil
        stepsSincePlan = 0
        failCount = 0
        unreachable.removeAll()
    }
}

extension TravisBrain {

    /// Returns true when the tank failed to reach `goal` a short time ago.
    func isUnreachable(_ goal: TilePos) -> Bool {
        route.unreachable.isPaused(goal, at: tickCount)
    }

    /// Plans the path to `to`. With `breakWalls`, the path can go through
    /// walls that the tank shoots on the way, when the tank has the shells.
    /// With `allowBoats` false, the path does not board a boat; a tank in a
    /// boat keeps it until it lands. With `avoidingTanks`, the path keeps
    /// away from the enemy tanks in sight.
    @discardableResult
    func planPathToTarget(from: TilePos, to: TilePos, breakWalls: Bool = false, allowBoats: Bool = true,
                          avoidingTanks: Bool = false, wallShells: Int32? = nil) -> Bool {
        route.stepsSincePlan = 0
        updateTreeDetour()
        pathfinder.tankThreats = avoidingTanks || isDefenceless
            ? world.enemyTanks.map { Pathfinder.TankAvoidance(position: $0.position, weight: avoidanceWeight(of: $0.player)) }
            : []
        defer { pathfinder.tankThreats = [] }
        // A base at the end of the path refills the shells: a neutral one
        // when the tank takes it, a friendly one from its stocks. The tank
        // then spends its last shells on the walls on the way.
        let refills = world.base(at: to).map { base in
            base.ownership == .neutral
                || (base.ownership == .friendly && stocksOf(base, at: gameTick).shells >= retreatWallBaseShells)
        } ?? false
        let minimumShells = wallShells ?? (refills ? refillWallShells : wallBreakMinShells)
        route.path = pathfinder.findPath(from: from, to: to, breakWalls: breakWalls && stocks.shells >= minimumShells,
                                          allowBoats: allowBoats)
        steering.resetPathProgress()
        if let path = route.path {
            NSLog("[Brain] Path: (%d,%d)→(%d,%d), %d waypoints, cost %.1f",
                  from.x, from.y, to.x, to.y, path.waypoints.count, path.totalCost)
            return true
        } else {
            NSLog("[Brain] Path FAILED: (%d,%d)→(%d,%d)", from.x, from.y, to.x, to.y)
            return false
        }
    }

    func applySteeringToCmd(_ steer: SteeringOutput, cmd: GSRobotCommandState) {
        if steer.accelerate { cmd.accelerate = true }
        if steer.decelerate { cmd.decelerate = true }
        if steer.left { cmd.left = true }
        if steer.right { cmd.right = true }
    }
}
