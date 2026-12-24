//
//  DecisionLog.swift
//  Standard Autopilot
//
//  A record of each goal that the brain chooses, with the other goals and the
//  situation at that time, for the study of the brain's choices. A test can
//  also make the brain take another goal at one tick of a game.
//

import Foundation

/// The goal that the brain works on: its kind and the number of its target.
///
/// Use it to tell when the brain changes its goal. Two equal values are the
/// same goal, also when the state of the brain changes between them, for
/// example from the drive to a base to the attack on it.
struct GoalKey: Equatable {
    /// The kind of goal, such as "enemyBase", "pill" or "refuel".
    let kind: String
    /// The number of the base, the pillbox or the player that the goal is
    /// for, or nil when the goal has no such target.
    let target: Int?
}

/// A goal that a test makes the brain take at one game tick, from the
/// environment variable `XBFORCEGOAL` as "tick:kind:target". The kinds are
/// "base" (any base by its number), "pill" (a pillbox by its number) and
/// "refuel" (a friendly base by its number).
///
/// Use it only in tests that compare the outcomes of goals: it changes the
/// play of the robot.
struct ForcedGoal: Equatable {
    let tick: Int32
    let kind: String
    let target: Int

    /// The forced goal of the environment, or nil when it has none.
    static let fromEnvironment: ForcedGoal? = {
        guard let text = ProcessInfo.processInfo.environment["XBFORCEGOAL"] else { return nil }
        let parts = text.split(separator: ":").map(String.init)
        guard parts.count == 3, let tick = Int32(parts[0]), let target = Int(parts[2]) else { return nil }
        return ForcedGoal(tick: tick, kind: parts[1], target: target)
    }()
}

/// The decision records of a brain that are not yet collected, as JSON
/// objects, one per line of text.
///
/// The recorder works only when the environment variable `XBDECISIONS` is set
/// and not "0". Then the brain adds a record at each goal choice. Collect the
/// records with `take()` once per step. The recorder keeps at most
/// `maxPending` records: when nobody collects them, it drops the oldest.
struct DecisionRecorder {
    /// True when the environment asks for decision records.
    static let isEnabled: Bool = {
        guard let value = ProcessInfo.processInfo.environment["XBDECISIONS"] else { return false }
        return !value.isEmpty && value != "0"
    }()

    /// The most records that wait to be collected.
    static let maxPending = 32

    /// The goal of the last record, or nil when the brain had no goal at the
    /// last step.
    var lastGoal: GoalKey?
    /// The name of the rule that chose the goal on this step, or nil. The
    /// brain sets it where it chooses, and clears it at the start of a step.
    var rule: String?
    /// The forced goal of a test, until the brain takes it.
    var forced: ForcedGoal? = ForcedGoal.fromEnvironment
    private(set) var pending: [String] = []

    /// Adds `record` as a JSON object. A record that cannot be written as
    /// JSON is dropped.
    mutating func add(_ record: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return }
        pending.append(text)
        if pending.count > Self.maxPending { pending.removeFirst(pending.count - Self.maxPending) }
    }

    /// Returns the records that wait, oldest first, and forgets them.
    mutating func take() -> [String] {
        defer { pending.removeAll() }
        return pending
    }
}
