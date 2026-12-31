import Foundation

extension TravisBrain {
    /// True when time counts more than armour on the path of the tank, and
    /// `Parameters.paths.hurries` is on: the tank drives to pick up a dead
    /// pillbox, or an enemy tank chases it on its way to refuel. A dead
    /// pillbox goes to the first tank that drives over it.
    var isInHurry: Bool {
        guard Parameters.paths.hurries else { return false }
        switch state {
        case .attackingPill(let attack):
            return world.pill(number: attack.pill).map { $0.armorLevel == 0 } ?? false
        case .retreatingToRefuel:
            return fightOrFlight.threat != nil
        default:
            return false
        }
    }
}
