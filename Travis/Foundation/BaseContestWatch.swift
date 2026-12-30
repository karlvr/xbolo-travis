import Foundation

/// Counts how often each base changed hands between players lately. Use the
/// count to leave a base that no player can keep.
struct BaseContestWatch {
    /// The ticks for which a change counts: 5 minutes.
    static let memory: Int32 = 15_000

    /// The owner of each base when the player last saw it, by number.
    private var owners: [Int: BaseInfo.Ownership] = [:]
    /// The ticks of the recent changes, by the number of the base.
    private var changes: [Int: [Int32]] = [:]

    /// Compares the owners of `bases` with the last update. The first capture
    /// of a neutral base does not count.
    mutating func update(bases: [BaseInfo], tick: Int32) {
        for base in bases {
            defer { owners[base.number] = base.ownership }
            guard let old = owners[base.number], old != .neutral, base.ownership != .neutral,
                  old != base.ownership else { continue }
            changes[base.number, default: []].append(tick)
        }
    }

    /// Returns how often the base `number` changed hands in the last `memory`
    /// ticks before `tick`.
    func recentChanges(of number: Int, at tick: Int32) -> Int {
        (changes[number] ?? []).filter { tick - $0 <= Self.memory }.count
    }
}
