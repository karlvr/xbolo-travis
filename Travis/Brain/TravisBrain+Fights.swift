//
//  TravisBrain+Fights.swift
//  Travis
//
//  Fights enemy tanks.
//

import Foundation
import BoloKit

/// Where and when the brain last saw the enemy tank of a fight.
struct FightSighting {
    let player: Int
    let position: Vec2f
    /// The velocity of the tank at the sighting, in tiles per second.
    let velocity: Vec2f
    let tick: Int32
}

/// The fight with an enemy tank: the opponent, and when the brain last saw it.
struct FightMemory {
    /// The number of the player whose tank the brain fights.
    var player: Int?
    /// The last tick at which the brain had a clear shot at its fight
    /// target.
    var clearTick: Int32 = 0
    /// The tick before which the brain does not start a new fight.
    var cooldownUntil: Int32 = 0
    /// The last sighting of the fight target, for the shots into forest
    /// after the target goes out of sight.
    var sighting: FightSighting?
}

extension TravisBrain {

    // MARK: - Tank Fights

    /// The distance within which the brain fights an enemy tank.
    var fightEngageDistance: Float {
        let reach = TakeParameters.active.huntReach
        return reach > 0 && PlayStyle.current != .hunter ? reach : PlayStyle.current.fightEngageDistance
    }
    /// The distance beyond which the brain stops a fight.
    var fightDisengageDistance: Float {
        let reach = TakeParameters.active.huntReach
        return max(fightEngageDistance + 2.5, PlayStyle.current.fightDisengageDistance, reach > 0 ? reach + 2.5 : 0)
    }

    /// Returns the number of pillboxes that the tank of `player` carries.
    func pillsCarried(by player: Int, gameState: GSRobotGameState) -> Int {
        return UnsafeBufferPointer(start: gameState.pills, count: Int(gameState.pillscount))
            .filter { $0.carried && !$0.friendly && Int($0.owner) == player }.count
    }

    /// The shells that the tank needs to kill the tank of `player`: 5
    /// armour for each hit, and one shell that misses.
    func shellsToKill(player: Int) -> Int32 {
        let armour = fightOrFlight.threat?.player == player ? fightOrFlight.threat?.armour ?? Float(kMaxArmor) : Float(kMaxArmor)
        return Int32((armour / 5).rounded(.up)) + 1
    }
    /// The armour that the tank needs to start a fight.
    var fightMinArmour: Int32 { 20 }

    /// The enemy tank that the brain fights now.
    var fightTarget: EnemyTank? {
        guard state == .fightingTank, let player = fight.player else { return nil }
        return world.enemyTanks.first { $0.player == player }
    }
    /// The ticks without a clear shot after which the brain stops a fight,
    /// and the ticks before it starts the next one.
    var fightBlockedTicks: Int32 { 100 }
    var fightCooldownTicks: Int32 { 250 }

    /// Returns true when the tank can shoot `enemy` now: the line of fire is
    /// clear, and the enemy is not on a base, which would stop the shells.
    func hasClearShot(at enemy: EnemyTank, gameState: GSRobotGameState) -> Bool {
        let enemyTile = tilePosFromVec2f(enemy.position)
        return world.base(at: enemyTile) == nil
            && world.shellPathIsClear(from: gameState.tankposition, to: enemyTile)
    }

    /// Returns the speed in tiles a second at which `enemy` moves towards
    /// `position`. It is negative when the enemy moves away, and 0 when the
    /// two stand on the same point.
    func approachSpeed(of enemy: EnemyTank, toward position: Vec2f) -> Float {
        let dist = distance(enemy.position, position)
        guard dist > 0.01 else { return 0 }
        return (enemy.velocity.x * (position.x - enemy.position.x) + enemy.velocity.y * (position.y - enemy.position.y)) / dist
    }

    /// Returns the share of the full caution that the tank of `player` earns,
    /// from 0 to 1: the larger of the danger of that tank and the danger of
    /// all the opponents together (`ChaseWatch.danger`). A robot that is the
    /// only opponent earns none, and each further opponent adds its rate, so
    /// that a game with 3 robots earns the full caution. Use it to scale a
    /// rule that costs time to keep away from enemy tanks. For a defenceless
    /// tank (`isDefenceless`), each enemy tank earns the full caution.
    func avoidanceWeight(of player: Int) -> Float {
        if isDefenceless { return 1 }
        return max(chaseWatch.danger(of: player), ChaseWatch.danger(ofRate: opponentsRate))
    }

    /// Records the hits on the tank and the enemy tanks that chase it
    /// (`ChaseWatch`). A tank in the state `fightingTank` fights back, so it
    /// is not chased. Call this once on each game state.
    func updateChaseWatch(gameState: GSRobotGameState) {
        let tank = gameState.tankposition
        let chasers = Set(world.enemyTanks.filter {
            FightOrFlight.isHunter(distance: distance($0.position, tank), approach: approachSpeed(of: $0, toward: tank))
        }.map(\.player))
        huntersRate = chasers.reduce(0) { $0 + chaseWatch.rate(of: $1) }
        opponentsRate = world.opponentPlayers.reduce(0) { $0 + chaseWatch.rate(of: $1) }
        let sources = chaseWatch.update(gameState: gameState, enemies: world.enemyTanks, pillboxes: world.pills,
                                        chasers: chasers, fighting: state == .fightingTank)
        for source in sources {
            switch source {
            case .tank(let player):
                NSLog("[Brain] Hit by the tank of player %d in the state %@: %.1f hits in %.0f seconds of chase, rate %.2f",
                      player, "\(state)", chaseWatch.chaseHits(of: player), chaseWatch.chaseSeconds(of: player),
                      chaseWatch.rate(of: player))
            case .pillbox(let number):
                NSLog("[Brain] Hit by pillbox %d in the state %@", number, "\(state)")
            case .unknown:
                NSLog("[Brain] Hit by an unknown source in the state %@", "\(state)")
            }
        }
    }

    /// Starts a fight when an enemy tank is near and the tank is fit to
    /// fight, or when `fightOrFlight` advises a fight: then the tank also
    /// fights during a retreat and with little armour. A tank that escapes or
    /// stands under a pillbox's fire goes on with that, a weak tank on a base
    /// fires from the base (`defendBase`), and a tank in a boat does not
    /// fight.
    func considerFight(gameState: GSRobotGameState) {
        // A fight that the tank can win, or that costs less than the way to a
        // base, starts also during a retreat and with little armour.
        let mustFight = fightOrFlight.advice == .fight
        switch state {
        case .retreatingToRefuel where !mustFight:
            return
        case .escaping, .fightingTank, .angeringPill:
            return
        case .attackingPill where pillAttack?.underFire ?? false:
            return
        case .attackingPill where isOnSiege && !mustFight:
            return
        case .refueling where gameState.tankarmor < fightMinArmour:
            // A weak tank on a base stays on it and fires from there
            // (`defendBase`).
            return
        default:
            break
        }
        // With `fightMinShells`, a fight that the tank need not take waits
        // until it has the shells for a pillbox too.
        let fightShells = mustFight ? Int32(kLowShellsThreshold) : max(Int32(kLowShellsThreshold), Int32(TakeParameters.active.fightMinShells))
        guard mustFight || gameState.tankarmor >= fightMinArmour, gameState.tankshells > fightShells,
              gameState.tankhasboat == 0, mustFight || gameState.tick >= fight.cooldownUntil else { return }
        // An enemy tank that carries pillboxes drops them when it dies, so the
        // tank fights it from farther away. A tank drops the pillboxes that it
        // carries when it dies, and they go to the enemy, so a tank with
        // pillboxes fights only when it must, or when it is as strong as an
        // enemy that carries pillboxes too.
        let carrierReach = TakeParameters.active.huntCarriers
        let near = world.enemyTanks
            .map { (tank: $0, dist: distance(gameState.tankposition, $0.position),
                    carries: carrierReach > 0 && pillsCarried(by: $0.player, gameState: gameState) > 0) }
            .filter { $0.dist <= ($0.carries ? max(carrierReach, fightEngageDistance) : fightEngageDistance)
                && hasClearShot(at: $0.tank, gameState: gameState) }
            .filter { mustFight || !posture.carriesPills || ($0.carries && fightOrFlight.isAsStrong) }
            .min { $0.dist < $1.dist }
        guard let enemy = near else { return }
        if enemy.carries {
            NSLog("[Brain] The tank of player %d carries %d pillboxes", enemy.tank.player,
                  pillsCarried(by: enemy.tank.player, gameState: gameState))
        }
        NSLog("[Brain] Fighting the tank of player %d with %d armour against about %.0f (%@)", enemy.tank.player,
              gameState.tankarmor, enemy.tank.player == fightOrFlight.threat?.player ? fightOrFlight.threat?.armour ?? -1 : -1,
              !mustFight ? "enough armour" : (fightOrFlight.isAsStrong ? "as strong as the enemy" : "the flight costs more than the armour lasts"))
        fight.player = enemy.tank.player
        fight.clearTick = gameState.tick
        currentPath = nil
        noteRule(mustFight ? "mustFight" : "fight")
        state = .fightingTank
    }

    /// Lets `fightController` control the tank in a fight with the enemy tank
    /// of the fight: the controller turns the gun to where a shell meets the
    /// enemy, fires, and keeps a distance. This method ends the fight when the
    /// enemy is far or out of sight, or when the tank has no clear shot for
    /// `fightBlockedTicks` ticks or too few shells.
    func handleFightingTank(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        if let enemy = fightTarget, hasClearShot(at: enemy, gameState: gameState) {
            fight.clearTick = gameState.tick
        }
        if let enemy = fightTarget {
            fight.sighting = FightSighting(player: enemy.player, position: enemy.position, velocity: enemy.velocity,
                                          tick: gameState.tick)
        } else if shootIntoForest(cmd: cmd, gameState: gameState) {
            return
        }
        let carries = pillsCarried(by: fight.player ?? -1, gameState: gameState) > 0 && TakeParameters.active.huntCarriers > 0
        let reach = carries ? max(fightDisengageDistance, TakeParameters.active.huntCarriers + 2.5) : fightDisengageDistance
        guard let enemy = fightTarget,
              distance(gameState.tankposition, enemy.position) <= reach,
              gameState.tick - fight.clearTick < fightBlockedTicks,
              gameState.tankshells > Int32(kLowShellsThreshold) else {
            fight.player = nil
            fight.sighting = nil
            fight.cooldownUntil = gameState.tick + fightCooldownTicks
            state = .scanning
            return
        }
        let world = self.world
        let situation = FightSituation(
            tank: OwnTank(gameState: gameState), target: enemy, enemies: world.enemyTanks,
            shells: Array(UnsafeBufferPointer(start: gameState.shells, count: Int(gameState.shellscount))),
            shellPathIsClear: { from, to in world.shellPathIsClear(from: from, to: tilePosFromVec2f(to)) },
            terrainSpeed: { world.tankSpeed(on: $0) })
        fightController.act(on: situation).apply(to: cmd)
    }

    /// Fires at the point where the fight target went out of sight, when that
    /// point is in forest, for `forestShots` seconds after the last sighting.
    /// Forest stops a shell, and the shell cuts the forest tile, so the shots
    /// clear the forest round the hidden tank or hit it. The tank keeps the
    /// shells to kill the target. Returns true while the tank shoots.
    func shootIntoForest(cmd: GSRobotCommandState, gameState: GSRobotGameState) -> Bool {
        let seconds = TakeParameters.active.forestShots
        guard seconds > 0, let seen = fight.sighting, seen.player == fight.player,
              Float(gameState.tick - seen.tick) <= seconds * 50,
              gameState.tankshells > shellsToKill(player: seen.player) else { return false }
        // The hidden tank went on for about half a second into the forest.
        // The shots cut the forest where they land, so forest next to the
        // point counts too.
        let ahead = seen.velocity * 0.5
        let length = sqrtf(ahead.x * ahead.x + ahead.y * ahead.y)
        let target = seen.position + (length > 1.5 ? ahead * (1.5 / length) : ahead)
        let tile = tilePosFromVec2f(target)
        guard (-1...1).contains(where: { dx in (-1...1).contains { dy in
            world.isForestTile(at: TilePos(x: tile.x + dx, y: tile.y + dy)) } }) else { return false }
        if gameState.tick == seen.tick + 1 {
            NSLog("[Brain] The tank of player %d went into the forest at (%.1f, %.1f) — shooting there", seen.player,
                  seen.position.x, seen.position.y)
        }
        let dist = distance(gameState.tankposition, target)
        guard dist <= 7, world.shellPathIsClear(from: gameState.tankposition, to: tile, throughForest: true) else { return false }
        let desired = angleTo(from: gameState.tankposition, to: target)
        let turn = normalizeAngle(desired - gameState.tankangle)
        let pointsAtIt = abs(turn) <= atanf(0.5 / max(dist, 1))
        if !pointsAtIt {
            if turn > 0 { cmd.left = true } else { cmd.right = true }
        }
        cmd.decelerate = true
        if gameState.gunrange < dist { cmd.gunup = true } else if gameState.gunrange > dist + 1 { cmd.gundown = true }
        cmd.fire = pointsAtIt && gameState.gunrange >= dist - 0.5
        return true
    }

    /// The ticks after a hit in which a tank on a base fires back: 3 seconds. A
    /// tank that is not hit does not spend the shells that its base refills
    /// slowly.
    var defendBaseTicks: Int32 { 150 }

    /// Turns the tank on a base to the nearest enemy tank that it can shoot, so
    /// that it fires back while the base refuels it. The tank does this only
    /// for `defendBaseTicks` ticks after a hit. It stays on the base: the base
    /// gives 5 armour each 50 ticks, and a tank that leaves it gets none. Use
    /// this in a state where the tank waits on a base.
    func defendBase(cmd: GSRobotCommandState, gameState: GSRobotGameState) {
        guard gameState.tick - lastHitTick < defendBaseTicks else { return }
        aimAtNearestEnemy(cmd: cmd, gameState: gameState)
    }

    /// Turns the tank to the nearest enemy tank in gun range that it can
    /// shoot, and sets the gun range for it. The tank fires when the gun
    /// points at the enemy (`fireAtEnemyInLine`).
    func aimAtNearestEnemy(cmd: GSRobotCommandState, gameState: GSRobotGameState) {
        guard gameState.tankshells > 0, gameState.tankhasboat == 0 else { return }
        let target = world.enemyTanks
            .filter { distance($0.position, gameState.tankposition) <= kMaxRange && hasClearShot(at: $0, gameState: gameState) }
            .min { distance($0.position, gameState.tankposition) < distance($1.position, gameState.tankposition) }
        guard let enemy = target else { return }
        var action = FightAction()
        let world = self.world
        classicalFighter.aim(at: enemy, tank: OwnTank(gameState: gameState), into: &action,
                             terrainSpeed: { world.tankSpeed(on: $0) })
        action.apply(to: cmd)
    }

    /// Fires when a shell from the gun as it points now meets an enemy tank,
    /// and sets the gun range for the nearest enemy in reach.
    func fireAtEnemyInLine(cmd: GSRobotCommandState, gameState: GSRobotGameState) {
        guard !cmd.fire, gameState.gunready, gameState.tankhasboat == 0, !world.enemyTanks.isEmpty else { return }
        var action = FightAction(gunDown: cmd.gundown)
        let world = self.world
        classicalFighter.fire(from: OwnTank(gameState: gameState), at: world.enemyTanks,
                              shellPathIsClear: { from, to in world.shellPathIsClear(from: from, to: tilePosFromVec2f(to)) },
                              into: &action, terrainSpeed: { world.tankSpeed(on: $0) })
        action.gunDown = false
        action.apply(to: cmd)
    }

}
