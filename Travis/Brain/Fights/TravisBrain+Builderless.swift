//
//  TravisBrain+Builderless.swift
//  Travis
//
//  Uses the time in which an enemy has no builder.
//

import Foundation

/// An enemy without a builder cannot repair its pillboxes, build cover or pick
/// its ground. So its pillboxes stay damaged, and its tank is worth a fight from
/// farther away.
extension TravisBrain {
    /// The distance in tiles within which the tank goes for a pillbox of an enemy
    /// without a builder.
    var builderlessPillReach: Float { 35 }
    /// The distance in tiles of a base on which the tank refuels first.
    var builderlessRefuelReach: Float { 15 }
    /// The value of a weak pillbox of an enemy without a builder beyond that of
    /// another weak pillbox, in tiles.
    var builderlessFinishValue: Float { 40 }

    /// Notes the builders that died. Call this once on each game state.
    func observeBuilderDeaths() {
        let before = builderDeaths
        let died = builderDeaths.update(
            builders: world.enemyBuilders, tanks: world.enemyTanks,
            isInView: { self.world.isInPlainView($0, from: self.gameState.tankposition) }, at: tickCount)
            + builderDeaths.note(messages: gameState.messages ?? [], names: gameState.playernames, at: tickCount)
        for player in Set(died) where world.opponentPlayers.contains(player) {
            world.forgetHiddenTank(of: player)
            guard !before.isBuilderless(player, at: tickCount) else { continue }
            NSLog("[Brain] Player %d has no builder for a while", player)
        }
    }

    /// Returns true when `player` is an enemy without a builder, and the brain
    /// uses that (`Parameters.fights.usesBuilderDeaths`).
    func isBuilderless(_ player: Int) -> Bool {
        Parameters.fights.usesBuilderDeaths && world.opponentPlayers.contains(player)
            && builderDeaths.isBuilderless(player, at: tickCount)
    }

    /// Returns true when the tank goes for a fight with the tank of `player` from
    /// farther away: that player has no builder, and the tank has the armour and
    /// the shells to win.
    func huntsBuilderless(_ player: Int) -> Bool {
        isBuilderless(player) && stocks.armour >= 30 && stocks.shells > Int32(kLowShellsThreshold) + shellsToKill(player: player)
    }

    /// Attacks a pillbox of an enemy that has no builder to repair it, or refuels
    /// on a near base first.
    func startBuilderlessPillGoal(_ scan: GoalScan) throws(GoalSkip) {
        guard Parameters.fights.usesBuilderDeaths else { throw .off }
        let players = world.opponentPlayers.filter(isBuilderless)
        guard !players.isEmpty else { throw GoalSkip("no enemy without a builder") }
        func isTarget(_ pill: PillInfo) -> Bool {
            players.contains(pill.owner) && pill.armorLevel > 0 && pill.pos.floatDistance(to: tankTile) <= builderlessPillReach
        }
        if readyToAttackPills {
            guard let pill = pickTargetPill(includeLive: true, where: isTarget) else {
                throw GoalSkip("no near pillbox of the enemy without a builder to take now")
            }
            NSLog("[Brain] Pillbox %d of player %d, which has no builder to repair it", pill.number, pill.owner)
            noteRule("builderless")
            startPillAttack(pill)
            return
        }
        guard world.pills.contains(where: { $0.ownership == .hostile && isTarget($0) }),
              let base = usefulRefuelBase(near: tankTile), base.pos.floatDistance(to: tankTile) <= builderlessRefuelReach else {
            throw GoalSkip("too few stocks for a pillbox of the enemy without a builder")
        }
        NSLog("[Brain] Refuelling for a pillbox of an enemy without a builder: %d armour and %d shells", stocks.armour, stocks.shells)
        noteRule("builderlessRefuel")
        startRefuel(at: base)
    }
}
