//
//  TravisBrain+EmergencyPills.swift
//  Travis
//
//  The carried pillboxes that the builder puts down at once, because an enemy tank is near.
//

import Foundation
import BoloKit

extension TravisBrain {

    /// The distance of an enemy tank within which a weak tank is in danger.
    var urgentEnemyDistance: Float { 12 }

    /// Returns the tile where the builder puts a carried pillbox down at once
    /// because the tank will likely die, or nil when it will not. A pillbox
    /// that stands stays ours, and one that the tank drops goes to the first
    /// tank that comes. The tank has at most `Parameters.pickup.urgentPlaceArmour`
    /// armour, and an enemy tank is near. Any free
    /// tile next to the tank out of the range of hostile pillboxes does, and
    /// the nearest is the best.
    func urgentPillSpot() -> TilePos? {
        guard Float(stocks.armour) <= Parameters.pickup.urgentPlaceArmour,
              stocks.pills > 0, gameState.tankhasboat == 0 else { return nil }
        let tank = gameState.tankposition
        // Only an enemy tank takes a pillbox that the tank drops. A pillbox
        // does not follow the tank, and the tank can leave its range.
        guard world.enemyTanks.contains(where: { distance($0.position, tank) <= urgentEnemyDistance }),
              hasTrees(pillTrees, for: .urgentPill) else { return nil }
        var best: TilePos?
        var bestWalk = Float.greatestFiniteMagnitude
        for dy in -2...2 {
            for dx in -2...2 {
                let spot = TilePos(x: tankTile.x + dx, y: tankTile.y + dy)
                let walk = distance(spot.vec2f, tank)
                // In the range of a hostile pillbox, the builder dies on
                // the way and the new pillbox falls at once.
                guard nearEnemyPillDistance.contains(walk), walk < bestWalk, world.canPlacePill(at: spot),
                      world.pillsThreatening(spot).isEmpty, isOutOfPillFire || walk < 1.5,
                      !fortWork.failedPlacements.contains(spot), world.builderCanWalk(from: tank, to: spot),
                      world.pillKeepsWayOpen(at: spot, around: tankTile) else { continue }
                best = spot
                bestWalk = walk
            }
        }
        return best
    }

    /// The distances from the tank between which an enemy tank makes the
    /// brain put a carried pillbox down at once. The enemy tank can shoot
    /// the builder within the range of its gun, so the builder stays in the
    /// tank when the enemy tank is nearer.
    var nearEnemyDistance: ClosedRange<Float> { (kMaxRange + 0.5)...12 }

    /// The distances from the tank, in tiles, between which the builder puts
    /// a pillbox down when an enemy tank is near. A short walk keeps the
    /// builder safe.
    var nearEnemyPillDistance: ClosedRange<Float> { 1.0...2.3 }

    /// The distance from the new pillbox within which the enemy tank must be:
    /// a little less than the range of a pillbox, so that the pillbox fires.
    var nearEnemyPillReach: Float { WorldModel.pillRange - 0.5 }

    /// The speed of the tank, in tiles per second, above which the builder
    /// stays in the tank. The builder walks back to the tank wherever it is,
    /// and a tank that drives away leaves it among the enemy.
    var nearEnemyMaxSpeed: Float { 1.5 }

    /// The number of friendly pillboxes within 4 tiles of the tank after
    /// which the brain puts no more down for an enemy tank.
    var nearEnemyPillLimit: Int { 4 }

    /// Returns the tile where the builder puts a carried pillbox down now
    /// because an enemy tank is near, or nil when it should not. The tank
    /// must carry a pillbox and have the trees for it, with its builder in
    /// it, and it must be nearly still. The enemy tank must be
    /// `nearEnemyDistance` away. A pillbox that stands is ours also when the
    /// tank dies, but one that the tank drops when it dies goes to the
    /// enemy.
    ///
    /// The tile is 1 to 2 tiles from the tank, so the builder walks a short
    /// way. The enemy tank is in the range of a pillbox there, nothing stops
    /// its shells, and the tank is not on its line of fire. Of such tiles,
    /// the tile farthest from the enemy tank is the best.
    func nearEnemyPillSpot() -> TilePos? {
        guard stocks.pills > 0, gameState.tankhasboat == 0,
              gameState.tankspeed <= nearEnemyMaxSpeed,
              let enemy = world.enemyTanks.min(by: { distance($0.position, gameState.tankposition)
                                                        < distance($1.position, gameState.tankposition) }),
              nearEnemyDistance.contains(distance(enemy.position, gameState.tankposition)),
              world.pills.filter({ $0.ownership == .friendly && $0.armorLevel > 0
                                    && $0.pos.floatDistance(to: tankTile) <= 4 }).count < nearEnemyPillLimit,
              hasTrees(pillTrees, for: .nearEnemyPill) else { return nil }
        let tank = gameState.tankposition
        let enemyDistance = distance(enemy.position, tank)
        var best: TilePos?
        var bestScore = -Float.greatestFiniteMagnitude
        for dy in -2...2 {
            for dx in -2...2 {
                let spot = TilePos(x: tankTile.x + dx, y: tankTile.y + dy)
                let walk = distance(spot.vec2f, tank)
                guard nearEnemyPillDistance.contains(walk), world.canPlacePill(at: spot), !fortWork.failedPlacements.contains(spot),
                      distance(enemy.position, spot.vec2f) <= nearEnemyPillReach,
                      world.pillsThreatening(spot).isEmpty,
                      world.pillCanShoot(from: spot, at: enemy.position),
                      FireLine(pill: -1, start: spot.vec2f, end: enemy.position).distance(to: tank)
                        >= WorldModel.fireLineHalfWidth + WorldModel.fireLineClearance,
                      !world.routeCrossesFireLine(from: tank, to: spot.vec2f),
                      world.builderCanWalk(from: tank, to: spot),
                      world.pillKeepsWayOpen(at: spot, around: tankTile) else { continue }
                let busy: Float = traffic.count(at: spot) >= busyTileCrossings ? 1 : 0
                let score = distance(enemy.position, spot.vec2f) - enemyDistance - 0.3 * walk - busy
                if score > bestScore {
                    best = spot
                    bestScore = score
                }
            }
        }
        return best
    }
}
