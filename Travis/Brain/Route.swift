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
    /// The path that the tank follows now, or nil.
    var path: PathResult? {
        didSet { version += 1 }
    }
    /// The number of the current path. It changes each time the path changes.
    var version = 0
    /// The waypoints of the current path for `debugInfo`, made once per path.
    var debugWaypoints: (version: Int, waypoints: [[Int]])?
    var replanCounter = 0
    var failCount = 0
    var unreachable: [TilePos: Int] = [:]  // pos -> tick when it was blacklisted
}

extension TravisBrain {
}
