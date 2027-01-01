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

/// The changes of the goal that the interruptions made. Two rules that undo each
/// other would change the goal on each step, and the tank would do neither. Use
/// this to let the rule with the higher rank win.
struct InterruptionLog {
    /// The steps within which a change back counts as an undone one.
    private static let undoSteps = 5
    /// The steps for which the rule with the lower rank then waits: 10 seconds.
    private static let pauseSteps = 500

    /// The last change of the goal: the rank of the rule, the states before and
    /// after it, and its step.
    private var last: (rank: Int, from: BrainState.Kind, to: BrainState.Kind, step: Int)?
    /// The ranks of the rules that wait.
    private var paused = Cooldowns<Int>()

    /// Returns true when the rule with the rank `rank` waits.
    func isPaused(_ rank: Int, at step: Int) -> Bool { paused.isPaused(rank, at: step) }

    /// Notes that the rule with the rank `rank` changed the state. Returns the
    /// rank of the rule that waits from now on, or nil when no rule undid the
    /// change of another one.
    mutating func note(rank: Int, from: BrainState.Kind, to: BrainState.Kind, at step: Int) -> Int? {
        defer { last = (rank, from, to, step) }
        guard let last, last.rank != rank, step - last.step <= Self.undoSteps, last.from == to, last.to == from else { return nil }
        let lower = max(last.rank, rank)
        paused.pause(lower, for: Self.pauseSteps, at: step)
        return lower
    }
}

extension TravisBrain {

    /// The rules in the order of their rank, the highest first. Each runs on
    /// every step, and a later one sees the state that the earlier ones left.
    static let interruptions: [GoalInterruption] = [
        GoalInterruption(name: "supplies", consider: considerSupplies),
        GoalInterruption(name: "fire on the boat", consider: considerLeavingFireInBoat),
        GoalInterruption(name: "hot pillbox", consider: considerLeavingHotFire),
        GoalInterruption(name: "fight", consider: considerFight),
        GoalInterruption(name: "angry pillbox", consider: considerAngeringPill),
        GoalInterruption(name: "fire line", consider: considerLeavingFireLine),
        GoalInterruption(name: "defence", consider: considerDefending),
        GoalInterruption(name: "fetch the builder", consider: considerFetchingBuilder),
        GoalInterruption(name: "enemy builder", consider: considerShootingBuilder),
        GoalInterruption(name: "landing work", consider: considerLandingWork),
        GoalInterruption(name: "base on the way", consider: considerBaseOnTheWay),
    ]

    /// Runs the rules that can end the current goal. When two rules undo each
    /// other, the one with the lower rank waits.
    func considerInterruptions() {
        for (rank, rule) in Self.interruptions.enumerated() where !interruptionLog.isPaused(rank, at: tickCount) {
            let before = state.kind
            rule.consider(self)()
            guard state.kind != before,
                  let paused = interruptionLog.note(rank: rank, from: before, to: state.kind, at: tickCount) else { continue }
            NSLog("[Brain] The rule “%@” undid a change from %@ to %@ — the rule “%@” waits", rule.name,
                  "\(state.kind)", "\(before)", Self.interruptions[paused].name)
        }
    }
}
