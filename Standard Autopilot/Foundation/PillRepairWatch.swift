import Foundation

/// Counts the recent repairs of the live pillboxes of other players, from the
/// armour that the map shows. Use the count to leave a pillbox whose owner
/// undoes each attack on it.
struct PillRepairWatch {
    /// The ticks for which a repair counts: 5 minutes.
    static let memory: Int32 = 15_000
    /// The ticks within which more armour belongs to the same repair.
    static let sameRepair: Int32 = 500

    /// The armour of each pillbox when the player last saw it, by number.
    private var armour: [Int: Int] = [:]
    /// The ticks of the recent repairs, by the number of the pillbox.
    private var repairs: [Int: [Int32]] = [:]

    /// Compares the armour of `pills` with the last update. A live pillbox of
    /// another player that gained armour counts as repaired. A dead pillbox
    /// that its owner puts down again does not.
    mutating func update(pills: [PillInfo], tick: Int32) {
        for pill in pills {
            defer { armour[pill.number] = pill.armorLevel }
            guard pill.ownership == .hostile, pill.owner >= 0 else {
                repairs[pill.number] = nil
                continue
            }
            guard let old = armour[pill.number], old > 0, pill.armorLevel > old else { continue }
            if let last = repairs[pill.number]?.last, tick - last <= Self.sameRepair { continue }
            repairs[pill.number, default: []].append(tick)
        }
    }

    /// Returns the number of repairs of the pillbox `number` in the last
    /// `memory` ticks before `tick`.
    func recentRepairs(of number: Int, at tick: Int32) -> Int {
        (repairs[number] ?? []).filter { tick - $0 <= Self.memory }.count
    }
}
