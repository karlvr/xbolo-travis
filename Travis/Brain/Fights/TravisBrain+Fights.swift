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

/// What the brain remembers of the fight with an enemy tank.
struct FightMemory {
    /// The last tick at which the brain had a clear shot at its fight
    /// target.
    var clearTick: Int32 = 0
    /// The tick before which the brain does not start a new fight.
    var cooldownUntil: Int32 = 0
    /// The tick until which the tank goes on with a fight that it must take.
    var committedUntil: Int32 = 0
    /// The last sighting of the fight target, for the shots into forest
    /// after the target goes out of sight.
    var sighting: FightSighting?
    /// The tick of the last hit by an enemy tank, or nil before the first one.
    var lastTankHit: Int32?
}

extension TravisBrain {

    // MARK: - Tank Fights

    /// The distance within which the brain fights an enemy tank.
    var fightEngageDistance: Float {
        let reach = Parameters.fights.huntReach
        return reach > 0 && PlayStyle.current != .hunter ? reach : PlayStyle.current.fightEngageDistance
    }
    /// The distance beyond which the brain stops a fight.
    var fightDisengageDistance: Float {
        let reach = Parameters.fights.huntReach
        return max(fightEngageDistance + 2.5, PlayStyle.current.fightDisengageDistance, reach > 0 ? reach + 2.5 : 0)
    }

    /// Returns the number of pillboxes that the tank of `player` carries.
    func pillsCarried(by player: Int) -> Int {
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

    /// The ticks for which the tank goes on with a fight that it must take. The
    /// weighing changes from tick to tick, and a tank that turns away and back
    /// takes the hits of both.
    var fightCommitTicks: Int32 { 75 }

    /// True when the tank fights and does not turn away yet.
    var isCommittedToFight: Bool {
        return state.kind == .fightingTank && gameState.tick < fight.committedUntil
    }

    /// The ticks after a hit by an enemy tank for which that tank counts as
    /// shooting at the tank: 3 seconds.
    var tankFireTicks: Int32 { 150 }

    /// True when an enemy tank hit the tank in the last `tankFireTicks` ticks.
    var wasHitByTank: Bool {
        return fight.lastTankHit.map { gameState.tick - $0 <= tankFireTicks } ?? false
    }

    /// True when an enemy tank that hunts the tank hit it a moment ago.
    var isShotByTank: Bool { wasHitByTank && fightOrFlight.isHunted }

    /// The enemy tank that the brain fights now.
    var fightTarget: EnemyTank? {
        guard let player = state.opponent else { return nil }
        return world.enemyTanks.first { $0.player == player }
    }
    /// The ticks without a clear shot after which the brain stops a fight,
    /// and the ticks before it starts the next one.
    var fightBlockedTicks: Int32 { 100 }
    var fightCooldownTicks: Int32 { 250 }

    /// Returns true when the tank can shoot `enemy` now: the line of fire is
    /// clear, and the enemy is not on a base, which would stop the shells.
    func hasClearShot(at enemy: EnemyTank) -> Bool {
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
    func updateChaseWatch() {
        let tank = gameState.tankposition
        let chasers = Set(world.enemyTanks.filter {
            FightOrFlight.isHunter(distance: distance($0.position, tank), approach: approachSpeed(of: $0, toward: tank))
        }.map(\.player))
        huntersRate = chasers.reduce(0) { $0 + chaseWatch.rate(of: $1) }
        opponentsRate = world.opponentPlayers.reduce(0) { $0 + chaseWatch.rate(of: $1) }
        let sources = chaseWatch.update(gameState: gameState, enemies: world.enemyTanks, pillboxes: world.pills,
                                        chasers: chasers, fighting: state.kind == .fightingTank)
        for source in sources {
            switch source {
            case .tank(let player):
                fight.lastTankHit = gameState.tick
                NSLog("[Brain] Hit by the tank of player %d in the state %@: %.1f hits in %.0f seconds of chase, rate %.2f",
                      player, "\(state.kind)", chaseWatch.chaseHits(of: player), chaseWatch.chaseSeconds(of: player),
                      chaseWatch.rate(of: player))
            case .pillbox(let number):
                NSLog("[Brain] Hit by pillbox %d in the state %@", number, "\(state.kind)")
            case .unknown:
                NSLog("[Brain] Hit by an unknown source in the state %@", "\(state.kind)")
            }
        }
    }

    /// Starts a fight when an enemy tank is near and the tank is fit to
    /// fight, or when `fightOrFlight` advises a fight: then the tank also
    /// fights during a retreat and with little armour. A tank that escapes or
    /// stands under a pillbox's fire goes on with that, a weak tank on a base
    /// fires from the base (`defendBase`), and a tank in a boat does not
    /// fight.
    func considerFight() {
        // A fight that the tank can win, or that costs less than the way to a
        // base, starts also during a retreat and with little armour.
        let mustFight = fightOrFlight.advice == .fight
        switch state {
        case .retreatingToRefuel where !mustFight:
            return
        case .escaping, .fightingTank, .angeringPill:
            return
        case .attackingPill where state.isUnderPillFire:
            return
        case .attackingPill where isOnSiege && !mustFight:
            return
        case .refueling where stocks.armour < fightMinArmour:
            // A weak tank on a base stays on it and fires from there
            // (`defendBase`).
            return
        default:
            break
        }
        // With `fightMinShells`, a fight that the tank need not take waits
        // until it has the shells for a pillbox too.
        let fightShells = mustFight ? Int32(kLowShellsThreshold) : max(Int32(kLowShellsThreshold), Int32(Parameters.fights.fightMinShells))
        guard mustFight || stocks.armour >= fightMinArmour, stocks.shells > fightShells,
              gameState.tankhasboat == 0, mustFight || gameState.tick >= fight.cooldownUntil else { return }
        // An enemy tank that carries pillboxes drops them when it dies, so the
        // tank fights it from farther away. A tank drops the pillboxes that it
        // carries when it dies, and they go to the enemy, so a tank with
        // pillboxes fights only when it must, or when it is as strong as an
        // enemy that carries pillboxes too.
        let carrierReach = Parameters.fights.huntCarriers
        let near = world.enemyTanks
            .map { (tank: $0, dist: distance(gameState.tankposition, $0.position),
                    carries: carrierReach > 0 && pillsCarried(by: $0.player) > 0) }
            .filter { $0.dist <= ($0.carries || huntsBuilderless($0.tank.player) ? max(carrierReach, fightEngageDistance) : fightEngageDistance)
                && hasClearShot(at: $0.tank) }
            .filter { mustFight || !posture.carriesPills || ($0.carries && fightOrFlight.isAsStrong) }
            .min { $0.dist < $1.dist }
        guard let enemy = near else { return }
        if Parameters.fights.avoidsFightsInPillFire, !isOutOfPillFire,
           !mustFight || fightOrFlight.isAsStrong { return }
        if !mustFight && !enemy.carries && !huntsBuilderless(enemy.tank.player) && isOutmatched(by: enemy.tank.player) {
            declineFight(with: enemy.tank.player)
            return
        }
        if enemy.carries {
            NSLog("[Brain] The tank of player %d carries %d pillboxes", enemy.tank.player,
                  pillsCarried(by: enemy.tank.player))
        }
        NSLog("[Brain] Fighting the tank of player %d with %d armour against about %.0f (%@)", enemy.tank.player,
              stocks.armour, enemy.tank.player == fightOrFlight.threat?.player ? fightOrFlight.threat?.armour ?? -1 : -1,
              !mustFight ? "enough armour" : (fightOrFlight.isAsStrong ? "as strong as the enemy" : "the flight costs more than the armour lasts"))
        fight.clearTick = gameState.tick
        route.path = nil
        noteRule(mustFight ? "mustFight" : "fight")
        if mustFight { fight.committedUntil = gameState.tick + fightCommitTicks }
        state = .fightingTank(player: enemy.tank.player)
    }

    /// Returns true when the tank of `player` can take at least
    /// `Parameters.fights.declineHits` hits more than the tank.
    func isOutmatched(by player: Int) -> Bool {
        let margin = Parameters.fights.declineHits
        guard margin > 0, fightOrFlight.threat?.player == player else { return false }
        return fightOrFlight.enemyHitsLeft - fightOrFlight.hitsLeft >= margin
    }

    /// Leaves out a fight that the tank would probably lose. With
    /// `Parameters.fights.declineRefuelTiles`, a traveling tank then refuels on a
    /// base within that distance, so that it meets the enemy with full armour.
    private func declineFight(with player: Int) {
        fight.cooldownUntil = gameState.tick + fightCooldownTicks
        let refuelsFor = [.scanning, .navigatingToBase, .exploring, .gettingTrees].contains(state.kind)
            && Parameters.fights.declineRefuelTiles > 0
        let base = refuelsFor ? rankedRefuelBases(near: tankTile).first?.base : nil
        let isNear = base.map { $0.pos.floatDistance(to: tankTile) <= Parameters.fights.declineRefuelTiles } ?? false
        NSLog("[Brain] No fight with the tank of player %d: %d armour against about %.0f%@", player, stocks.armour,
              fightOrFlight.threat?.armour ?? -1, isNear ? " — refuelling first" : "")
        if isNear {
            noteRule("declineFight")
            transitionToRetreat()
        }
    }

    /// Lets `fightController` control the tank in a fight with the enemy tank
    /// of the fight: the controller turns the gun to where a shell meets the
    /// enemy, fires, and keeps a distance. This method ends the fight when the
    /// enemy is far or out of sight, or when the tank has no clear shot for
    /// `fightBlockedTicks` ticks or too few shells.
    func handleFightingTank(cmd: GSRobotCommandState) {
        if let enemy = fightTarget, hasClearShot(at: enemy) {
            fight.clearTick = gameState.tick
        }
        if let enemy = fightTarget {
            fight.sighting = FightSighting(player: enemy.player, position: enemy.position, velocity: enemy.velocity,
                                          tick: gameState.tick)
        } else if shootIntoForest(cmd: cmd) {
            return
        }
        let carries = pillsCarried(by: state.opponent ?? -1) > 0 && Parameters.fights.huntCarriers > 0
        let reach = carries || state.opponent.map(huntsBuilderless) ?? false ? max(fightDisengageDistance, Parameters.fights.huntCarriers + 2.5) : fightDisengageDistance
        guard let enemy = fightTarget,
              distance(gameState.tankposition, enemy.position) <= reach,
              gameState.tick - fight.clearTick < fightBlockedTicks,
              stocks.shells > Int32(kLowShellsThreshold) else {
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
    func shootIntoForest(cmd: GSRobotCommandState) -> Bool {
        let seconds = Parameters.fights.forestShots
        guard seconds > 0, let seen = fight.sighting, seen.player == state.opponent,
              Float(gameState.tick - seen.tick) <= seconds * 50,
              stocks.shells > shellsToKill(player: seen.player) else { return false }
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
    func defendBase(cmd: GSRobotCommandState) {
        guard gameState.tick - lastHitTick < defendBaseTicks else { return }
        aimAtNearestEnemy(cmd: cmd)
    }

    /// Turns the tank to the nearest enemy tank in gun range that it can
    /// shoot, and sets the gun range for it. The tank fires when the gun
    /// points at the enemy (`fireAtEnemyInLine`).
    func aimAtNearestEnemy(cmd: GSRobotCommandState) {
        guard stocks.shells > 0, gameState.tankhasboat == 0 else { return }
        let target = world.enemyTanks
            .filter { distance($0.position, gameState.tankposition) <= kMaxRange && hasClearShot(at: $0) }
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
    func fireAtEnemyInLine(cmd: GSRobotCommandState) {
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
