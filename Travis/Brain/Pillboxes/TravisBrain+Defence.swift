//
//  TravisBrain+Defence.swift
//  Travis
//
//  Goes to a defended base or a friendly pillbox that an enemy tank
//  threatens, and fights from there.
//

import Foundation
import BoloKit

/// What the tank defends in the state `defending`: a defended base or a
/// friendly pillbox, and the tile where the tank stands to defend it.
struct Defence {
    enum Asset: Equatable {
        case base(number: Int)
        case pill(number: Int)
    }

    let asset: Asset
    /// The tile of the base or the pillbox.
    let anchor: TilePos
    /// The tile that the tank drives to: the base itself, where the base
    /// refuels the tank, or a free tile next to the pillbox.
    let stand: TilePos
    /// The step count at which the tank last saw an enemy tank near the asset.
    var threatTick: Int
    /// True when the tank goes because of signs of an attack, walls and
    /// roads that enemies built near the pillbox, and no enemy is in sight.
    /// The tank drives there and looks.
    var isSign = false
    /// The step at which the defence started.
    var startTick = 0
}

/// The mines that the brain laid and shot at.
struct MineWork {
    /// The tiles that the builder mined on the routes of enemy tanks.
    var onRoutes: Set<TilePos> = []
    /// The tiles next to each enemy base, by its number, where the builder
    /// laid a mine (`Parameters.forts.mineEnemyBases`).
    var atEnemyBases: [Int: Set<TilePos>] = [:]
    /// The last mine on a path that the tank shot at, for the log.
    var lastShot: TilePos?
}

extension TravisBrain {

    /// The distance in tiles from a friendly base or pillbox within which a
    /// visible enemy tank threatens it. A tank shoots from up to 7 tiles.
    var defendThreatDistance: Float { 9 }
    /// The distance in tiles from the tank within which it goes to defend a
    /// friendly base or pillbox.
    var defendReach: Float { 30 }
    /// The steps after the last sighting of an enemy tank near the asset for
    /// which the defence goes on. A tank in forest is out of sight.
    var defendHoldTicks: Int { 500 }
    /// The least armour with which the tank starts a defence. A base gives the
    /// tank armour while it stands on it.
    var defendMinArmour: Int32 { 15 }

    /// Returns the defended base or the friendly pillbox within
    /// `defendReach` tiles of the tank that a visible enemy tank threatens,
    /// with that enemy. A base without a pillbox falls to any tank with some
    /// shells, so only a defended base (`isDefended`) is worth the trip. A
    /// threatened base comes before any pillbox, and among bases or
    /// pillboxes the nearest to the tank comes first. The player sees enemy
    /// tanks near its own tank and near its pillboxes.
    func threatenedAsset() -> (defence: Defence, enemy: Threat)? {
        let tank = gameState.tankposition
        func nearestEnemy(to tile: TilePos) -> Threat? {
            if let enemy = world.enemyTanks
                .filter({ distance($0.position, tile.vec2f) <= defendThreatDistance })
                .min(by: { distance($0.position, tile.vec2f) < distance($1.position, tile.vec2f) }) {
                return Threat(player: enemy.player, position: enemy.position, isBuilder: false)
            }
            return nearestEnemyBuilder(to: tile)
        }
        let bases = defendedBases
            .filter { distance(tank, $0.pos.vec2f) <= defendReach && !isUnreachable($0.pos) }
            .sorted { distance(tank, $0.pos.vec2f) < distance(tank, $1.pos.vec2f) }
        for base in bases {
            if let enemy = nearestEnemy(to: base.pos) {
                return (Defence(asset: .base(number: base.number), anchor: base.pos, stand: base.pos, threatTick: tickCount), enemy)
            }
        }
        let pills = world.pills
            .filter { $0.ownership == .friendly && $0.armorLevel > 0 && distance(tank, $0.pos.vec2f) <= defendReach
                && !isUnreachable($0.pos) }
            .sorted { distance(tank, $0.pos.vec2f) < distance(tank, $1.pos.vec2f) }
        for pill in pills {
            if let enemy = nearestEnemy(to: pill.pos), let stand = standTile(near: pill.pos) {
                return (Defence(asset: .pill(number: pill.number), anchor: pill.pos, stand: stand, threatTick: tickCount), enemy)
            }
        }
        return signThreat()
    }

    /// The distance in tiles from the tank within which it drives home for
    /// signs of an attack.
    var homeDefenceReach: Float { 60 }
    /// The steps that a drive home for signs of an attack may take: 90
    /// seconds.
    var homeDefenceSteps: Int { 4500 }

    /// Returns the friendly pillbox nearest to the tank, within
    /// `homeDefenceReach` tiles, near which enemies built enough walls and
    /// roads lately to show that an attack is coming, or nil. The more
    /// friendly pillboxes cover it, and the more slow ground lies round it,
    /// the more signs it takes (`homeDefence`). Signs from before the last
    /// visit of the tank do not count.
    func signThreat() -> (defence: Defence, enemy: Threat)? {
        let weight = Parameters.forts.homeDefence
        guard weight > 0, world.hasOpponents else { return nil }
        let pills = world.pills
            .filter { $0.ownership == .friendly && $0.armorLevel > 0 && $0.pos.floatDistance(to: tankTile) <= homeDefenceReach }
            .sorted { $0.pos.floatDistance(to: tankTile) < $1.pos.floatDistance(to: tankTile) }
        for pill in pills {
            guard let last = attackWatch.lastSign(on: pill.number), last > signVisits[pill.number] ?? -1 else { continue }
            let near = world.pills.filter {
                $0.ownership == .friendly && $0.armorLevel > 0 && $0.pos.floatDistance(to: pill.pos) <= 8
            }.count
            let pressure = attackWatch.pressure(on: pill.number)
            guard pressure >= weight * Float(max(near, 1)) * (1 + slowGroundShare(around: pill.pos)),
                  let stand = standTile(near: pill.pos),
                  let sign = attackWatch.signs.last(where: { $0.pill == pill.number }) else { continue }
            var defence = Defence(asset: .pill(number: pill.number), anchor: pill.pos, stand: stand, threatTick: tickCount)
            defence.isSign = true
            defence.startTick = tickCount
            return (defence, Threat(player: -1, position: sign.tile.vec2f, isBuilder: false, isSign: true))
        }
        return nil
    }

    /// Returns the share of the tiles 4 to 8 tiles from `pos` that slow a
    /// tank down: water, swamp, forest, rubble and walls. An attacker
    /// crosses slow ground slowly, in the fire of the pillbox.
    func slowGroundShare(around pos: TilePos) -> Float {
        var slow = 0, all = 0
        for dy in -8...8 {
            for dx in -8...8 {
                let tile = TilePos(x: pos.x + dx, y: pos.y + dy)
                let d = tile.floatDistance(to: pos)
                guard d >= 4, d <= 8 else { continue }
                all += 1
                if world.isWaterTile(at: tile) || world.tankSpeed(on: tile) < kGrassMaxSpeed { slow += 1 }
            }
        }
        return all > 0 ? Float(slow) / Float(all) : 0
    }

    /// An enemy tank or builder near a friendly base or pillbox.
    struct Threat {
        let player: Int
        let position: Vec2f
        /// True when the threat is a builder. A builder near a friendly base
        /// or pillbox may build walls or a pillbox of its own there.
        let isBuilder: Bool
        /// True when the threat is signs of an attack, with no enemy in
        /// sight: `position` is the latest new wall or road.
        var isSign = false
    }

    /// Returns the enemy builder within `defendThreatDistance` tiles of
    /// `tile` that is nearest to it, when `defendFromBuilders` is on, or nil.
    func nearestEnemyBuilder(to tile: TilePos) -> Threat? {
        guard Parameters.forts.defendFromBuilders else { return nil }
        return world.enemyBuilders
            .filter { !$0.isParachute && distance($0.position, tile.vec2f) <= defendThreatDistance }
            .min { distance($0.position, tile.vec2f) < distance($1.position, tile.vec2f) }
            .map { Threat(player: $0.player, position: $0.position, isBuilder: true) }
    }

    /// Returns the free land tile within 2 tiles of `anchor` that is nearest
    /// to `tankTile`: not water, a wall, forest, a base or a pillbox.
    private func standTile(near anchor: TilePos) -> TilePos? {
        var best: TilePos?
        for dy in -2...2 {
            for dx in -2...2 where dx != 0 || dy != 0 {
                let tile = TilePos(x: anchor.x + dx, y: anchor.y + dy)
                guard !world.isWaterTile(at: tile), !world.isWall(at: tile), !world.isForestTile(at: tile),
                      world.base(at: tile) == nil, !world.pills.contains(where: { $0.pos == tile }) else { continue }
                if best.map({ tile.distance(to: tankTile) < $0.distance(to: tankTile) }) ?? true {
                    best = tile
                }
            }
        }
        return best
    }

    /// Starts to defend a defended base or a friendly pillbox that an enemy
    /// tank threatens, from a state in which the tank works towards a goal of
    /// its own. The tank needs `defendMinArmour` armour and some shells. A tank
    /// that refuels on another base needs the armour to start a fight.
    func considerDefending() {
        switch state {
        case .scanning, .exploring, .navigatingToBase, .attackingBase, .gettingTrees, .buildingBoat:
            break
        case .attackingPill:
            // A pickup of a dead pillbox goes on: it would start again at
            // once, and end the defence.
            guard !state.isUnderPillFire, !isOnSiege, !isAttackingIntruder, pickupBeforeRefuel() == nil else { return }
        case .refueling:
            guard stocks.armour >= fightMinArmour else { return }
        case .retreatingToRefuel, .escaping, .fightingTank, .angeringPill, .fetchingBuilder, .repairingPill, .spiking, .landingWork, .defending:
            return
        case .shootingBuilder:
            // A tank that shoots an enemy builder already defends: a defence
            // from there would hand the tank back and forth.
            return
        }
        guard stocks.armour >= defendMinArmour, stocks.shells > Int32(kLowShellsThreshold),
              let threat = threatenedAsset(),
              !intruderCovers(threat.defence.stand),
              !(state.kind == .refueling && threat.defence.stand == state.refuelBase?.pos),
              planPathToTarget(from: tankTile, to: threat.defence.stand) else { return }
        let what: String
        switch threat.defence.asset {
        case .base: what = "base"
        case .pill(let number): what = "pillbox \(number)"
        }
        if threat.enemy.isSign, case .pill(let number) = threat.defence.asset {
            NSLog("[Brain] Driving home to %@ at (%d, %d): enemies built walls and roads near it, weight %.0f", what,
                  threat.defence.anchor.x, threat.defence.anchor.y, attackWatch.pressure(on: number))
        } else {
            NSLog("[Brain] Defending the %@ at (%d, %d): the %@ of player %d is %.1f tiles from it", what,
                  threat.defence.anchor.x, threat.defence.anchor.y, threat.enemy.isBuilder ? "builder" : "tank",
                  threat.enemy.player,
                  distance(threat.enemy.position, threat.defence.anchor.vec2f))
        }
        state = .defending(threat.defence)
    }

    /// True when the asset of `defence` is still the player's: the base is
    /// friendly, or the pillbox is friendly, alive and on its tile.
    private func stillHolds(_ defence: Defence) -> Bool {
        switch defence.asset {
        case .base:
            return world.base(at: defence.anchor)?.ownership == .friendly
        case .pill(let number):
            guard let pill = world.pill(number: number) else { return false }
            return pill.ownership == .friendly && pill.armorLevel > 0 && pill.pos == defence.anchor
        }
    }

    /// Drives to the stand tile of the defence and stays there while an enemy
    /// tank is near the asset. On a base, the base refuels the tank. The tank
    /// fires at the nearest enemy in range, and a fight with an enemy that
    /// comes near starts as in other states. The defence ends when the asset
    /// is lost, or when no enemy tank has been near it for `defendHoldTicks`
    /// steps.
    func handleDefending(cmd: GSRobotCommandState) {
        guard case .defending(var current) = state, stillHolds(current) else {
            NSLog("[Brain] The defended base or pillbox is lost")
            endDefence()
            return
        }
        if intruderCovers(current.stand) {
            NSLog("[Brain] An enemy pillbox covers (%d, %d) — ending the defence", current.stand.x, current.stand.y)
            endDefence()
            return
        }
        if world.enemyTanks.contains(where: { distance($0.position, current.anchor.vec2f) <= defendThreatDistance })
            || nearestEnemyBuilder(to: current.anchor) != nil {
            current.threatTick = tickCount
            // An enemy in sight turns a drive home into a defence.
            current.isSign = false
            state = .defending(current)
        }
        if current.isSign {
            // A drive home for signs of an attack ends near the pillbox: the
            // tank then shoots the walls that are cover against it.
            if distance(gameState.tankposition, current.stand.vec2f) <= 2.5 || tickCount - current.startTick > homeDefenceSteps {
                if case .pill(let number) = current.asset { signVisits[number] = tickCount }
                NSLog("[Brain] Home at (%d, %d): no enemy in sight", current.anchor.x, current.anchor.y)
                endDefence()
                return
            }
        } else if tickCount - current.threatTick > defendHoldTicks {
            NSLog("[Brain] No enemy tank or builder near (%d, %d) — ending the defence", current.anchor.x, current.anchor.y)
            endDefence()
            return
        }
        if tankTile == current.stand {
            cmd.decelerate = true
            aimAtNearestEnemy(cmd: cmd)
            return
        }
        // Near the stand tile, brake in time to stop on it.
        if distance(gameState.tankposition, current.stand.vec2f) <= stoppingDistance(speed: gameState.tankspeed) + 2.0
            && world.shellPathIsClear(from: gameState.tankposition, to: current.stand)
            && !world.lineCrossesBlockedTile(from: gameState.tankposition, to: current.stand) {
            applySteeringToCmd(steering.steerToward(target: current.stand.vec2f, gameState: gameState, stopAtTarget: true),
                               cmd: cmd)
            return
        }
        if route.needsPlan {
            guard planPathToTarget(from: tankTile, to: current.stand) else {
                NSLog("[Brain] No path to (%d, %d) for the defence", current.stand.x, current.stand.y)
                endDefence()
                return
            }
        }
        if let path = route.path, !path.isEmpty {
            followPathOverRoads(path, cmd: cmd, tolerance: SteeringController.exactPath)
        } else {
            cmd.decelerate = true
        }
    }

    /// Ends the defence and lets the brain choose its goal again.
    private func endDefence() {
        route.path = nil
        state = .scanning
    }
}
