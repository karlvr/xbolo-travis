//
//  BaseCollectorBrain+Focus.swift
//  Standard Autopilot
//
//  Samhain's focus rule: a player who leads in one kind of holding and
//  trails in the other weights the goals of the kind in which it leads.
//

import Foundation

/// The kind of goal that the brain weights more, from its holdings against
/// the enemy's (`BaseCollectorBrain.playFocus`).
enum PlayFocus {
    /// No kind of goal counts more.
    case none
    /// Raids on enemy bases count more: the player leads in bases and
    /// trails in pillboxes.
    case bases
    /// Attacks on pillboxes count more: the player leads in pillboxes and
    /// trails in bases.
    case pills
}

extension BaseCollectorBrain {

    /// The tiles by which a goal of the focused kind counts as nearer
    /// (`TakeParameters.focusTiles`), or 0 when the focus rule is off.
    var focusTiles: Float { TakeParameters.active.focusTiles }

    /// The kind of goal that the brain weights more now. With the focus rule
    /// on and an enemy in the game, the player compares the bases and the
    /// pillboxes that it holds (with the pillboxes that the tank carries)
    /// with those of the enemy players. A lead in bases with fewer pillboxes
    /// gives `.bases`, a lead in pillboxes with fewer bases gives `.pills`.
    /// Neutral pillboxes do not count.
    var playFocus: PlayFocus {
        guard focusTiles > 0, world.hasOpponents else { return .none }
        let ownBases = world.friendlyBases.count
        let enemyBases = world.hostileBases.count
        let enemyPills = world.pills.filter { $0.ownership == .hostile && $0.owner >= 0 }.count
        if ownBases > enemyBases && ownPillCount < enemyPills { return .bases }
        if ownPillCount > enemyPills && ownBases < enemyBases { return .pills }
        return .none
    }

    /// Returns the live pillbox that the tank attacks before the hostile base
    /// `base` while the focus is on pillboxes, or nil. The pillbox is the
    /// choice of `pickTargetPill`, and it comes first when its cost less
    /// `focusTiles` is below the cost of the raid (`hostileTargetCost`). The
    /// cost of a pillbox is its distance, 2 tiles for each armour point and
    /// 40 tiles for each other live hostile pillbox that covers it.
    func focusPill(before base: BaseInfo, tankTile: TilePos, gameState: GSRobotGameState) -> PillInfo? {
        guard playFocus == .pills, base.ownership == .hostile,
              let pill = pickTargetPill(tankTile: tankTile, gameState: gameState, includeLive: true),
              pill.armorLevel > 0 else { return nil }
        let covering = world.pills.filter { other in
            other.number != pill.number && other.ownership == .hostile && other.armorLevel > 0
                && other.pos.floatDistance(to: pill.pos) <= WorldModel.pillRange
        }.count
        let pillCost = pill.pos.floatDistance(to: tankTile) + 2.0 * Float(pill.armorLevel) + 40.0 * Float(covering)
        return pillCost - focusTiles < hostileTargetCost(base, from: tankTile) ? pill : nil
    }
}
