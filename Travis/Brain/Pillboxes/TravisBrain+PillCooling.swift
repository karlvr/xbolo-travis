//
//  TravisBrain+PillCooling.swift
//  Travis
//
//  The waits for a pillbox to cool between two sorties.
//

import Foundation
import BoloKit

extension TravisBrain {

    /// Returns true when, after a sortie without walls on `pill`, the builder
    /// can build walls for the next sortie while the pillbox cools:
    /// `coolWalls` is on, the tank has a builder, trees for a wall, more
    /// than twice the low shell count, and at least `coolWallArmour` armour,
    /// and the pillbox is still alive.
    func canWallWhileCooling(pill: PillInfo) -> Bool {
        return Parameters.walls.coolWalls && pill.armorLevel > 0 && gameState.builder != .dead
            && stocks.trees >= wallTrees && Float(stocks.armour) >= Parameters.walls.coolWallArmour
            && stocks.shells > 2 * Int32(kLowShellsThreshold)
    }

    /// Returns true when the tank waits near the pillbox for another burst and
    /// does not refuel: it has the armour and the shells for one.
    func canReturnAfterBurst() -> Bool {
        let armour = Parameters.sorties.burstRetryArmour
        return armour > 0 && Float(stocks.armour) >= armour && stocks.shells > 2 * Int32(kLowShellsThreshold)
    }

    /// Returns a cool hostile pillbox within `coolPartnerDistance` tiles of
    /// the tank that the tank can attack while `pill` cools, or nil. A
    /// pillbox in the range of `pill` does not
    /// count, because the tank would fight both.
    func coolPartner(of pill: PillInfo) -> PillInfo? {
        guard Parameters.sorties.coolPartners else { return nil }
        let isReady = Parameters.sorties.partnersAfterBurst && canReturnAfterBurst()
        return pickTargetPill(includeLive: true, isReady: isReady) { other in
            other.number != pill.number && other.armorLevel > 0
                && other.pos.floatDistance(to: tankTile) <= self.coolPartnerDistance
                && other.pos.floatDistance(to: pill.pos) > WorldModel.pillRange + 1
        }
    }

    /// Stands still out of the range of `pill` until it is cool enough for
    /// the next burst, and then starts the way back in. A tank that lost
    /// more armour, or that another pillbox fires at, ends the attack.
    func waitForCooling(_ attack: inout PillAttack, pill: PillInfo, startTick: Int, dist: Float, otherPillFires: Bool,
                        cmd: GSRobotCommandState) {
        cmd.decelerate = true
        let finishes = canFinish(pill, interval: PillHeatTracker.calmInterval)
        guard !otherPillFires, canReturnAfterBurst() || finishes else {
            attack.finishing = false
            attack.phase = .approaching
            state = .scanning
            return
        }
        if dist <= WorldModel.pillRange {
            attack.phase = .ceasing(PillAttack.Cease(tick: gameState.tick, distance: dist, armour: stocks.armour))
            return
        }
        let interval = pillHeat.fireInterval(of: pill.number)
        if canFinish(pill, interval: interval) {
            attack.finishing = true
        } else if finishes {
            // The pillbox is weak enough to finish: wait until it is cool
            // enough for the kill.
            attack.finishing = true
            guard interval >= Parameters.sorties.finishCoolInterval || tickCount - startTick > burstCoolingTimeout else { return }
        } else {
            attack.finishing = false
            guard interval >= Parameters.sorties.burstRetryInterval
                    || tickCount - startTick > burstCoolingTimeout else { return }
        }
        // The builder comes back before the tank goes in, for a while: a
        // builder can be stuck, and a dead one takes long to come back.
        if gameState.builder == .outside, tickCount - startTick <= builderReturnWait { return }
        NSLog("[Brain] Back in for another burst on pillbox %d: the tank has %d armour, the pillbox %d",
              pill.number, stocks.armour, pill.armorLevel)
        attack.returns += 1
        if attack.take != nil || attack.wallsPlanned {
            // The walls of the last sortie are spent, or the builder did not
            // build them: plan the attack again, walls included.
            attack.take = nil
            attack.spot = nil
            attack.wallsPlanned = false
        }
        attack.endedWithBurst = false
        attack.phase = .approaching
        route.restart()
    }
}
