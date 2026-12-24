//
//  BaseCollectorBrain+Territory.swift
//  Standard Autopilot
//
//  The defended area: the friendly bases that live friendly pillboxes cover.
//

import Foundation
import BoloKit

extension BaseCollectorBrain {

    /// The distance in tiles from the player's area within which a hostile
    /// base is near it. An enemy refuels there to attack the area.
    var ownAreaReach: Float { 20 }
    /// The tiles that a hostile base near the player's area saves in the
    /// choice of the next base.
    var nearAreaBonus: Float { TakeParameters.active.nearAreaTiles }

    /// Returns true when a live friendly pillbox covers `base`. A base without
    /// one falls to any tank with some shells.
    func isDefended(_ base: BaseInfo) -> Bool {
        return world.pills.contains {
            $0.ownership == .friendly && $0.armorLevel > 0 && $0.pos.floatDistance(to: base.pos) <= WorldModel.pillRange
        }
    }

    /// The friendly bases that a live friendly pillbox covers.
    var defendedBases: [BaseInfo] { world.friendlyBases.filter(isDefended) }

    /// Returns true when `base` lies within `ownAreaReach` tiles of the
    /// player's area: its defended bases, or all its bases while none is
    /// defended.
    func isNearOwnArea(_ base: BaseInfo) -> Bool {
        let area = defendedBases.isEmpty ? world.friendlyBases : defendedBases
        return area.contains { $0.pos.floatDistance(to: base.pos) <= ownAreaReach }
    }
}
