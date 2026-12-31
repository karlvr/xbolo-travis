//
//  Cooldowns.swift
//  Travis
//
//  The things that the brain leaves alone for a while.
//

/// The things that the brain leaves alone until a later step, such as a place
/// that the tank could not reach.
///
/// Use one of these for each kind of thing. The owner gives the current step,
/// so all calls on one value must count the same steps.
struct Cooldowns<Key: Hashable> {
    /// The first step at which the brain may try each thing again.
    private var ends: [Key: Int] = [:]

    /// Leaves `key` alone for `steps` steps from the step `now`. This replaces
    /// an earlier pause, also a longer one.
    mutating func pause(_ key: Key, for steps: Int, at now: Int) {
        ends[key] = now + steps
    }

    /// Leaves `key` alone for at least `steps` steps from the step `now`. A
    /// longer pause stays.
    mutating func extend(_ key: Key, for steps: Int, at now: Int) {
        ends[key] = max(ends[key] ?? now, now + steps)
    }

    /// Returns true when the brain leaves `key` alone at the step `now`.
    func isPaused(_ key: Key, at now: Int) -> Bool {
        ends[key].map { now < $0 } ?? false
    }

    /// Returns the things that the brain leaves alone at the step `now`.
    func paused(at now: Int) -> [Key] {
        ends.filter { now < $0.value }.map(\.key)
    }

    /// Ends every pause.
    mutating func removeAll() {
        ends.removeAll()
    }
}
