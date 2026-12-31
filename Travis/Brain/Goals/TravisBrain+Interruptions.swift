//
//  TravisBrain+Interruptions.swift
//  Travis
//
//  The rules that can end the current goal for something more urgent.
//

import Foundation

/// A rule that can end the current goal for something more urgent, or note what
/// happens around the tank for that. It changes `state` when it does.
struct GoalInterruption {
    let name: String
    let consider: (TravisBrain) -> () -> Void
}

extension TravisBrain {

    /// The rules in the order of their rank. Each runs on every step, and a
    /// later one sees the state that the earlier ones left.
    static let interruptions: [GoalInterruption] = [
        GoalInterruption(name: "supplies", consider: considerSupplies),
        GoalInterruption(name: "fire on the boat", consider: considerLeavingFireInBoat),
        GoalInterruption(name: "fight", consider: considerFight),
        GoalInterruption(name: "angry pillbox", consider: considerAngeringPill),
        GoalInterruption(name: "fire line", consider: considerLeavingFireLine),
        GoalInterruption(name: "defence", consider: considerDefending),
        GoalInterruption(name: "fetch the builder", consider: considerFetchingBuilder),
        GoalInterruption(name: "enemy builder", consider: considerShootingBuilder),
        GoalInterruption(name: "landing work", consider: considerLandingWork),
        GoalInterruption(name: "base on the way", consider: considerBaseOnTheWay),
    ]

    /// Runs the rules that can end the current goal.
    func considerInterruptions() {
        for rule in Self.interruptions {
            rule.consider(self)()
        }
    }
}
