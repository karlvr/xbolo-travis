import Foundation

extension BaseCollectorBrain {
    /// True when time counts more than armour on the path of the tank, and
    /// `TakeParameters.hurries` is on: the tank drives to pick up a dead
    /// pillbox, or an enemy tank chases it on its way to refuel. A dead
    /// pillbox goes to the first tank that drives over it.
    var isInHurry: Bool {
        guard TakeParameters.active.hurries > 0 else { return false }
        switch state {
        case .attackingPill:
            return pillAttack.flatMap { world.pill(number: $0.pill) }.map { $0.armorLevel == 0 } ?? false
        case .retreatingToRefuel:
            return fightOrFlight.threat != nil
        default:
            return false
        }
    }
}
