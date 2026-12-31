//
//  TravisBrain+BaseChoice.swift
//  Travis
//
//  The choice of the next base to take.
//

import Foundation
import BoloKit

extension TravisBrain {

    /// The tiles from a held base within which the player takes neutral
    /// bases, once it holds enough defended bases.
    var coreReach: Float { 20 }

    /// The tiles from a held base within which the player shoots down enemy
    /// bases, once it holds enough defended bases.
    var raidReach: Float { 30 }

    /// Pick the best target base to go after, skipping recently-unreachable targets.
    /// The friendly bases that at least `Parameters.bases.corePills` live
    /// friendly pillboxes cover, within 4 tiles.
    var coreBases: [BaseInfo] {
        world.friendlyBases.filter { base in
            world.pills.filter { $0.ownership == .friendly && $0.armorLevel > 0 && $0.pos.floatDistance(to: base.pos) <= 4 }
                .count >= max(1, Int(Parameters.bases.corePills))
        }
    }

    /// Returns true when the base-to-pillbox ratio (`hasBasesAhead`) puts a
    /// pillbox before `base`: a neutral base, or with `ratioHostile` a
    /// hostile one too. A hostile base costs shells to take, and an enemy
    /// takes it back.
    func ratioCovers(_ base: BaseInfo) -> Bool {
        base.ownership == .neutral || (base.ownership == .hostile && Parameters.goals.ratioHostile)
    }

    func pickTargetBase() -> BaseInfo? {
        // Expire old blacklist entries

        func isReachable(_ base: BaseInfo) -> Bool {
            return !isUnreachable(base.pos) && !isContested(base)
        }

        // Prefer neutral bases (easy capture) to hostile bases. Among them,
        // prefer near bases that no pillbox covers: each covering pillbox
        // counts as 40 more tiles, and more when the tank is damaged.
        func cost(_ base: BaseInfo) -> Float {
            return baseTargetCost(base, from: tankTile) + settleCost(of: base)
        }
        // With `holdCore`, a player who holds enough defended bases keeps to
        // the area of those bases: it takes neutral bases near them, and
        // shoots down the enemy bases near them, the nearest first.
        let core = coreBases
        let holdsCore = Parameters.bases.holdCore > 0 && world.hasOpponents
            && Float(core.count) >= Parameters.bases.holdCore
        func nearCore(_ base: BaseInfo, within reach: Float) -> Bool {
            core.contains { $0.pos.floatDistance(to: base.pos) <= reach }
        }
        if holdsCore, posture.attacksBases {
            let canShootCore = stocks.shells > Int32(kLowShellsThreshold)
            func raidArmour(_ base: BaseInfo) -> Float {
                hostileArmour.armour(of: base.number, at: gameTick) ?? BaseArmourEstimates.maxArmour
            }
            let neutral = world.neutralBases.filter { isReachable($0) && nearCore($0, within: coreReach) }
                .map { ($0, cost($0)) }
            let raids = world.hostileBases.filter { base in
                isReachable(base) && nearCore(base, within: raidReach) && world.pillsInRange(base.pos).isEmpty
                    && (canShootCore || raidArmour(base) < BaseArmourEstimates.blockingArmour)
            }.map { ($0, cost($0) + Parameters.bases.baseArmourTiles * raidArmour($0)) }
            if let best = (neutral + raids).min(by: { $0.1 < $1.1 }) {
                if best.0.ownership == .hostile, baseAttack.lastRaid != best.0.number {
                    baseAttack.lastRaid = best.0.number
                    NSLog("[Brain] Raiding the enemy base at (%d, %d) near the held bases", best.0.pos.x, best.0.pos.y)
                }
                return best.0
            }
            return nil
        }
        // A hit on a base heats the pillboxes of its owner near it, so attack
        // a hostile base only when no live hostile pillbox covers it. Take
        // those pillboxes first.
        // A hostile base takes shells, so without them the brain does other
        // things until it can refuel.
        func armour(_ base: BaseInfo) -> Float {
            return hostileArmour.armour(of: base.number, at: gameTick) ?? BaseArmourEstimates.maxArmour
        }
        func hostileCost(_ base: BaseInfo) -> Float {
            return hostileTargetCost(base, from: tankTile)
        }
        let canShoot = stocks.shells > Int32(kLowShellsThreshold)
        // With `Parameters.bases.hostileShellReserve`, a base whose armour
        // would take the shells below that reserve waits while a hostile
        // pillbox is left to attack: the shells go to the pillbox.
        let reserve = Parameters.bases.hostileShellReserve
        let keepsShells = reserve > 0 && world.pills.contains { $0.ownership == .hostile && $0.armorLevel > 0 }
        func affordable(_ base: BaseInfo) -> Bool {
            !keepsShells || armour(base) < BaseArmourEstimates.blockingArmour
                || Float(stocks.shells)
                    - (armour(base) - BaseArmourEstimates.blockingArmour) / BaseArmourEstimates.hitDamage >= reserve
        }
        // The cheapest hostile base to raid, or nil. A tank that carries
        // pillboxes to put down does not attack a base: the pillboxes that
        // it drops when it dies go to the enemy.
        func bestRaid() -> BaseInfo? {
            guard posture.attacksBases else { return nil }
            return world.hostileBases.filter({ base in
                isReachable(base) && world.pillsInRange(base.pos).isEmpty
                    && (canShoot || armour(base) < BaseArmourEstimates.blockingArmour) && affordable(base)
            }).min(by: { hostileCost($0) < hostileCost($1) })
        }
        if let best = world.neutralBases.filter(isReachable).min(by: { cost($0) < cost($1) }) {
            // With the focus on bases (`playFocus`), a raid that costs less
            // than the neutral base with the focus bonus comes first.
            if playFocus == .bases, let raid = bestRaid(), hostileCost(raid) - focusTiles < cost(best) {
                NSLog("[Brain] Focus on bases: raiding the enemy base at (%d, %d) before the neutral base at (%d, %d)",
                      raid.pos.x, raid.pos.y, best.pos.x, best.pos.y)
                return raid
            }
            return best
        }
        // All known bases are blacklisted or none exist, so the brain falls
        // through to exploration mode.
        return bestRaid()
    }

    /// Returns the cost in tiles of a drive from `tankTile` to take `base`:
    /// its distance, and more tiles for each live hostile pillbox whose
    /// shells reach it, more when the tank is damaged (`WorldModel.armourFactor`).
    func baseTargetCost(_ base: BaseInfo, from tankTile: TilePos) -> Float {
        return base.pos.floatDistance(to: tankTile)
            + Parameters.bases.baseCoverTiles * world.armourFactor * Float(world.pillsExposing(base.pos).count)
            + enemyClaimCost(at: base.pos, from: tankTile)
    }

    /// Returns the cost in tiles of a raid from `tankTile` on the hostile
    /// `base`: its `baseTargetCost`, half a tile for each armour point
    /// that the base has by its estimate, and `nearAreaBonus` tiles less
    /// when it lies near the player's area. A weakened base is an
    /// unfinished target, and a base near the player's area is where the
    /// enemy refuels to attack it.
    func hostileTargetCost(_ base: BaseInfo, from tankTile: TilePos) -> Float {
        let armour = hostileArmour.armour(of: base.number, at: gameTick) ?? BaseArmourEstimates.maxArmour
        return baseTargetCost(base, from: tankTile) + Parameters.bases.baseArmourTiles * armour - (isNearOwnArea(base) ? nearAreaBonus : 0)
    }

    /// The distance in tiles within which the tank takes a neutral base on
    /// its way to another goal.
    var baseOnTheWayTiles: Float { 4 }

    /// True when the tank drives to a neutral base near it that no pillbox
    /// covers, with no enemy tank near. The base refuels the tank, so a tank
    /// that needs to refuel goes on to it.
    var refuelsOnBaseNearWay: Bool {
        guard case .navigatingToBase(let base) = state, world.base(at: base.pos)?.ownership == .neutral else { return false }
        return base.pos.floatDistance(to: tankTile) <= baseOnTheWayTiles + 2
            && world.pillsExposing(base.pos).isEmpty && fightOrFlight.threat == nil
    }

    /// Turns the tank to a neutral base within `baseOnTheWayTiles` tiles that
    /// no shells of a hostile pillbox reach, while it travels, explores, gets trees or
    /// drives to a pillbox that it attacks without walls yet. A base near the
    /// way costs little, and it refuels the tank. Without a path to the base,
    /// the tank goes on with its goal, and leaves the base alone for
    /// `Route.unreachableCooldown` steps.
    func considerBaseOnTheWay() {
        let last = (state.targetBase ?? baseAttack.lastTarget)?.pos
        let near = world.neutralBases.first { $0.pos.floatDistance(to: tankTile) <= baseOnTheWayTiles && $0.pos != last }
        if let near, near.pos != baseAttack.lastPassed {
            // A log line for each neutral base that the tank passes, so that
            // a base left behind can be explained.
            baseAttack.lastPassed = near.pos
            NSLog("[Brain] Passing the neutral base at (%d, %d) in the state %@, threatened by %d pillboxes",
                  near.pos.x, near.pos.y, "\(state.kind)", world.pillsExposing(near.pos).count)
        }
        switch state {
        case .exploring, .gettingTrees, .navigatingToBase:
            break
        case .retreatingToRefuel where fightOrFlight.threat == nil:
            break
        case .attackingPill:
            guard let attack = state.pillAttack, case .approaching = attack.phase, attack.take == nil,
                  world.pillsThreatening(tankTile).isEmpty else { return }
        default:
            return
        }
        guard let base = world.neutralBases.first(where: {
            $0.pos.floatDistance(to: tankTile) <= baseOnTheWayTiles && $0.pos != last
                && world.pillsExposing($0.pos).isEmpty
                && !isUnreachable($0.pos)
                && !baseAttack.failedDetours.isPaused($0.pos, at: tickCount)
        }) else { return }
        let currentRoute = route
        guard planPathToTarget(from: tankTile, to: base.pos) else {
            NSLog("[Brain] Neutral base at (%d, %d) near the way, but no path leads to it — going on", base.pos.x, base.pos.y)
            route = currentRoute
            // Not `route.unreachable`: a drive that shoots walls can still
            // reach the base.
            baseAttack.failedDetours.pause(base.pos, for: Route.unreachableCooldown, at: tickCount)
            return
        }
        NSLog("[Brain] Neutral base at (%d, %d) on the way", base.pos.x, base.pos.y)
        state = .navigatingToBase(base)
    }
}
