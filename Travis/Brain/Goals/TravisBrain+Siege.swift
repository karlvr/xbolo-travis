import Foundation

/// The siege rule: a tank keeps after one pillbox of another player until it
/// falls, so that the owner cannot repair it between short attacks.
extension TravisBrain {
    /// Returns the pillbox under siege: the live pillbox of another player
    /// that the tank attacked last, when the siege rule is on
    /// (`Parameters.goals.besiegePills`), an enemy is in the game, and the tank
    /// may attack the pillbox again now. Throws otherwise.
    func besiegedPill(tankTile: TilePos) throws(GoalSkip) -> PillInfo {
        guard Parameters.goals.besiegePills else { throw .off }
        guard world.hasOpponents,
              let number = pillMemory.lastAttacked, let pill = world.pill(number: number),
              pill.ownership == .hostile, pill.owner >= 0, pill.armorLevel > 0,
              route.unreachable[pill.pos] == nil, (pillMemory.retryAfter[pill.pos] ?? 0) <= tickCount else {
            throw GoalSkip("no pillbox under siege")
        }
        return pill
    }
}

extension TravisBrain {
    /// True when the siege rule is on and the tank attacks a live pillbox of
    /// another player. A tank on a siege does not leave it to defend or for a
    /// fight that it need not take.
    var isOnSiege: Bool {
        guard Parameters.goals.besiegePills, let number = state.pillAttack?.pill,
              let pill = world.pill(number: number) else { return false }
        return pill.ownership == .hostile && pill.owner >= 0 && pill.armorLevel > 0
    }
}
