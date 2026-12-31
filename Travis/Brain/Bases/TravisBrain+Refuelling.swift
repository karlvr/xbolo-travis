//
//  TravisBrain+Refuelling.swift
//  Travis
//
//  The stay on a base to refuel, and the parking of a tank without a goal.
//

import Foundation
import BoloKit

extension TravisBrain {

    /// The armour below which a base counts as empty. A base refills slowly,
    /// 1 armour each 1000/n ticks for n connected players, so 1 each 500
    /// ticks with 2 players. A base with less than this gives a
    /// damaged tank its armour too slowly.
    var emptyBaseArmour: Int32 { 20 }

    /// The armour or shells below which a tank on a friendly base fills up.
    var topUpBelow: Float { 30 }

    /// The least stock of a base for a fill-up on it.
    var topUpBaseMinimum: Float { 10 }

    /// The steps before the tank fills up on the same base again: 20 seconds.
    var topUpRepeatSteps: Int { 1000 }

    /// The steps after a refuel for a pillbox before another base during
    /// which the tank does not start another: 60 seconds. A drained base
    /// sends the tank on at once, and the tank would come back.
    var ratioRefuelPause: Int { 3000 }

    /// The numbers of the friendly bases that are nearly out of armour, by the
    /// estimate of their stocks.
    var emptyBases: Set<Int> {
        Set(world.friendlyBases.filter { base in
            friendlyStocks.estimate(of: base.number, at: gameTick).map { $0.armour < Float(emptyBaseArmour) } ?? false
        }.map(\.number))
    }

    /// Returns the safe friendly base to refuel on: the base for the carried
    /// pillboxes when it has armour, else the base with the lowest refuel
    /// cost (see `rankedRefuelBases`).
    func refuelBaseCandidate(near tankTile: TilePos) -> BaseInfo? {
        if let delivery = pillDeliveryBase(tankTile: tankTile), !emptyBases.contains(delivery.number) {
            return delivery
        }
        return rankedRefuelBases(near: tankTile).first?.base
    }

    /// Returns the base to refuel on, as `refuelBaseCandidate` does, but
    /// not the base under the tank when it has nothing to give.
    func usefulRefuelBase(near tankTile: TilePos) -> BaseInfo? {
        guard let base = refuelBaseCandidate(near: tankTile) else { return nil }
        guard base.pos == tankTile,
              stocksOf(base, at: gameTick).given(to: refuelPlanner().needs).isEmpty else { return base }
        return rankedRefuelBases(near: tankTile, excluding: [base.number]).first?.base
    }

    /// Returns true when the tank has too few shells to attack and can get
    /// shells on a friendly base. Then exploration waits: a neutral base needs
    /// no shells, but every other target does. A tank whose bases have no
    /// shells to give goes on without them.
    func needsShellsFirst(tankTile: TilePos) -> Bool {
        return stocks.shells <= Int32(kLowShellsThreshold) && world.neutralBases.isEmpty
            && (shellsAvailable(near: tankTile) >= RefuelPlanner.goOnShells || baseUnderCalmFire(near: tankTile) != nil)
    }

    /// Returns the nearest friendly base, not empty, that only one calm
    /// hostile pillbox can fire at, or nil when there is none. A calm
    /// pillbox takes 5 armour each 100 ticks, and a base gives 5 armour each
    /// 50 ticks, so the tank can refuel there.
    func baseUnderCalmFire(near tankTile: TilePos) -> BaseInfo? {
        let candidates = world.friendlyBases.filter { base in
            let threats = world.pillsThreatening(base.pos)
            return !emptyBases.contains(base.number) && threats.count == 1 && !isDeadly(base)
                && pillHeat.fireInterval(of: threats[0].number) >= PillHeatTracker.calmInterval
        }
        return candidates.min { $0.pos.floatDistance(to: tankTile) < $1.pos.floatDistance(to: tankTile) }
    }

    func handleRefueling(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        // Stay on the base - brake
        cmd.decelerate = true
        defendBase(cmd: cmd, gameState: gameState)

        // Make sure we're on the base tile: a base refuels a tank on its
        // tile only.
        if let base = refuel.base {
            if tankTile == base.pos, standsForRefuel { holdParking(on: base, cmd: cmd, gameState: gameState) }
            if tankTile != base.pos {
                if refuel.offBaseSince == nil {
                    NSLog("[Brain] Off the base at (%d, %d) on (%d, %d) at %.2f tiles a second", base.pos.x, base.pos.y,
                          tankTile.x, tankTile.y, gameState.tankspeed)
                }
                refuel.offBaseSince = refuel.offBaseSince ?? tickCount
                // Drifted off the base, steer back
                cmd.decelerate = false
                let steer = steering.steerToward(target: parkingPoint(on: base), gameState: gameState, stopAtTarget: true)
                applySteeringToCmd(steer, cmd: cmd)
                return
            }
            refuel.offBaseSince = nil

            // Check if base is still friendly
            if world.base(at: base.pos)?.ownership != .friendly {
                // Base was captured from us!
                state = .scanning
                return
            }

            if leavesFire(at: base) {
                state = .scanning
                return
            }

            // A live pillbox that covers this base fires at the tank each time
            // that it comes. As soon as the tank can fight, it goes to take
            // that pillbox, and does not wait for a full stock under its fire.
            if !world.pillsInRange(base.pos).isEmpty,
               let pill = guardPillTarget(tankTile: tankTile, gameState: gameState) {
                NSLog("[Brain] The base at (%d, %d) is under the pillbox %d — going to take it", base.pos.x, base.pos.y, pill.number)
                state = .scanning
                return
            }

            // When the base has nothing more to give, do not wait for the
            // slow refill: go on when the tank has enough, else refuel on a
            // base that serves it better. While the builder puts carried
            // pillboxes down here, stay.
            let waitsForPill = waitsForHomePill(on: base, tankTile: tankTile)
            if !waitsForPill, !isPlacingPill(on: base, tankTile: tankTile) {
                switch decision(onBase: base, tankTile: tankTile) {
                case .stay:
                    if needsShelter(tankTile: tankTile), startShelterRefuel(gameState: gameState, tankTile: tankTile) { return }
                case .goOn:
                    NSLog("[Brain] Base at (%d, %d) has nothing more to give and the tank has enough — going on", base.pos.x, base.pos.y)
                    state = .scanning
                    return
                case .moveTo(let other):
                    logRefuelChoice("The base at (\(base.pos.x), \(base.pos.y)) has nothing more to give — refuelling at", base: other)
                    refuel.base = other
                    route.restart()
                    state = .retreatingToRefuel
                    return
                }
            }
        }

        // Shoot the wall that the builder needs for the next pillbox.
        if let base = refuel.base {
            shootPillWall(on: base, cmd: cmd, gameState: gameState, tankTile: tankTile)
            shootMoatMine(near: base, cmd: cmd, gameState: gameState, tankTile: tankTile)
        }

        // Wait until fully restocked — especially armor, since we
        // retreated because we were damaged. Don't leave early.
        let margin: Int32 = TakeParameters.active.fillToMax > 0 && !isInRefuelHurry ? 0 : 2
        let fullyStocked = gameState.tankshells >= Int32(kMaxShells) - margin
            && gameState.tankarmor >= Int32(kMaxArmor) - margin
            && gameState.tankmines >= Int32(kMaxMines / 2)

        // Stay while the builder can put a carried pillbox down here.
        let placing = refuel.base.map { isPlacingPill(on: $0, tankTile: tankTile) } ?? false
            || phasePlan.placementWait != nil
        if fullyStocked && !placing {
            state = .scanning
        }
    }

    /// Waits safely when the brain has nothing to do: it refuels on a friendly
    /// base that no pillbox covers, or leaves pillbox range, or stops.
    func park(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        // A tank with nothing to do gets the trees that its next goals need.
        if startTreeTripForStock(gameState: gameState, tankTile: tankTile) {
            return
        }
        if let base = refuelBaseCandidate(near: tankTile) {
            if tankTile != base.pos && world.isOnFireLine(base.pos.vec2f) {
                // A friendly pillbox fires along this base. Wait until the
                // enemy tank moves.
                cmd.decelerate = true
                return
            }
            refuel.base = base
            if tankTile == base.pos {
                // Already parked on the base, which refuels the tank. Stay in
                // this state, so that the brain sees a new target at once.
                cmd.decelerate = true
            } else {
                state = .retreatingToRefuel
                route.planSoon()
            }
        } else if stocks.shells <= Int32(kLowShellsThreshold) || coveredBaseNeedsStock,
                  let base = baseUnderCalmFire(near: tankTile) {
            // Without shells the tank can do little, so it refuels under the
            // fire of one calm pillbox. The same holds when a pillbox covers
            // a friendly base and the tank lacks what it needs to take it: the
            // tank refuels there, and then takes the pillbox.
            refuel.base = base
            if tankTile == base.pos {
                cmd.decelerate = true
            } else {
                NSLog("[Brain] No safe base — refuelling under a calm pillbox at (%d, %d)", base.pos.x, base.pos.y)
                state = .retreatingToRefuel
                route.planSoon()
            }
        } else if !world.pillsThreatening(tankTile).isEmpty, let safe = world.nearestSafeTile(from: tankTile) {
            escapeTarget = safe
            planPathToTarget(from: tankTile, to: safe)
            state = .escaping
        } else {
            cmd.decelerate = true
        }
    }
}
