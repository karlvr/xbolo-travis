//
//  BaseCollectorBrain+TakePass.swift
//  Standard Autopilot
//
//  Gives one pass of a pillbox take without walls to a pass controller, on
//  fast, open ground.
//

import Foundation
import BoloKit

/// The pass controller of this process: the learned network when there is
/// one (see `NeuralTakePass.load`), or else the scripted pass.
private let takePassController: TakePassControlling =
    NeuralTakePass.load(bundle: Bundle(for: BaseCollectorBrain.self)) ?? ClassicalTakePass()

extension BaseCollectorBrain {

    /// The distance from the pillbox in tiles within which a pass starts.
    var takePassStartDistance: Float { 9.5 }
    /// The longest pass in ticks. After it, the brain drives the tank.
    var takePassTickLimit: Int32 { 40 * Int32(kTicksPerSec) }

    /// Drives the tank for one tick of a pass at `pill` when
    /// `TakeParameters.takeNet` is on and the attack has no walls. A pass
    /// starts on the way in, `takePassStartDistance` tiles from the pillbox,
    /// when the ground from the tank to 5 tiles from the pillbox is fast and
    /// open. It ends when the tank is out of the reach of the pillbox's
    /// shells after it was in range, and the attack then goes on as after a
    /// burst. The brain takes the tank back, with the same end, when the
    /// armour of the tank falls below `TakeParameters.takeNetFloor`, when
    /// another pillbox fires at it, or after `takePassTickLimit`.
    ///
    /// Returns true when the pass drove the tank on this tick. Returns false
    /// when there is no pass, and on the tick on which a pass ends.
    func runTakePass(_ attack: inout PillAttack, pill: PillInfo, dist: Float, otherPillFires: Bool,
                     cmd: GSRobotCommandState, gameState: GSRobotGameState) -> Bool {
        guard TakeParameters.active.takeNet > 0, attack.take == nil else {
            attack.pass = nil
            return false
        }
        let floor = Int32(TakeParameters.active.takeNetFloor)
        if var pass = attack.pass {
            if gameState.tankarmor < pass.armour {
                pass.lastHitTick = gameState.tick
            }
            pass.armour = gameState.tankarmor
            if dist <= WorldModel.pillRange {
                pass.enteredRange = true
            }
            let ticks = gameState.tick - pass.startTick
            let out = pass.enteredRange && dist > pillShellReach
            let lost = !pass.enteredRange && dist > takePassStartDistance + 2
            let takeBack = otherPillFires || gameState.tankarmor < floor || ticks > takePassTickLimit
            if out || lost || takeBack || !gameState.tankalive {
                NSLog("[Brain] Pass at pillbox %d ends after %d ticks (%@): armour %d, shells %d, pillbox armour %d",
                      pill.number, ticks, out ? "out of range" : lost ? "never in range" : "brain takes over",
                      gameState.tankarmor, gameState.tankshells, pill.armorLevel)
                attack.pass = nil
                var cease = PillAttack.Cease(tick: gameState.tick, distance: dist, armour: gameState.tankarmor)
                cease.lastHitTick = pass.lastHitTick
                attack.phase = .ceasing(cease)
                attack.endedWithBurst = true
                return false
            }
            attack.pass = pass
            driveTakePass(pass, pill: pill, dist: dist, cmd: cmd, gameState: gameState)
            return true
        }
        guard case .approaching = attack.phase, dist <= takePassStartDistance, !otherPillFires,
              gameState.tankarmor >= floor + 10, gameState.tankshells > Int32(kLowShellsThreshold),
              gameState.tankhasboat == 0, isOpenTakeLane(to: pill, from: gameState.tankposition) else { return false }
        NSLog("[Brain] Pass at pillbox %d starts %.1f tiles out: armour %d, shells %d, pillbox armour %d",
              pill.number, dist, gameState.tankarmor, gameState.tankshells, pill.armorLevel)
        let pass = TakePass(startTick: gameState.tick, lastHitTick: gameState.tick, armour: gameState.tankarmor)
        attack.pass = pass
        attack.phase = .firing
        attack.firingArmour = gameState.tankarmor
        attack.firingPillArmour = Int(pill.armorLevel)
        attack.firingShells = gameState.tankshells
        driveTakePass(pass, pill: pill, dist: dist, cmd: cmd, gameState: gameState)
        return true
    }

    /// Returns true when `TakeParameters.openLaneWalls` is 0 and the tank
    /// has an open lane to `pill` (see `isOpenTakeLane`), so that the attack
    /// plans no walls.
    func skipsWallsOnOpenLane(to pill: PillInfo, gameState: GSRobotGameState) -> Bool {
        return TakeParameters.active.openLaneWalls <= 0 && isOpenTakeLane(to: pill, from: gameState.tankposition)
    }

    /// Returns true when each tile within 1 tile of the line from `from` to
    /// 5 tiles from `pill` is grass, road or a base, and is not a pillbox.
    func isOpenTakeLane(to pill: PillInfo, from: Vec2f) -> Bool {
        let centre = pill.pos.vec2f
        let length = distance(from, centre) - 5
        guard length > 0 else { return true }
        let ux = (centre.x - from.x) / (length + 5), uy = (centre.y - from.y) / (length + 5)
        var step: Float = 0
        while step <= length {
            for side: Float in [-1, 0, 1] {
                let tile = TilePos(x: Int(floorf(from.x + ux * step - uy * side)),
                                   y: Int(floorf(from.y + uy * step + ux * side)))
                if world.tankSpeed(on: tile) < kGrassMaxSpeed || world.pills.contains(where: { $0.pos == tile }) {
                    return false
                }
            }
            step += 0.5
        }
        return true
    }

    /// Sets the keys of one tick of `pass` from the pass controller, and
    /// points the gun range at the pillbox.
    private func driveTakePass(_ pass: TakePass, pill: PillInfo, dist: Float, cmd: GSRobotCommandState,
                               gameState: GSRobotGameState) {
        let aim = aiming.aimAtSolid(tile: pill.pos, gameState: gameState)
        let situation = TakePassSituation(
            distance: dist,
            bearing: normalizeAngle(angleTo(from: gameState.tankposition, to: pill.pos.vec2f) - gameState.tankangle),
            speed: gameState.tankspeed,
            turnSpeed: gameState.tankturnspeed,
            groundSpeed: world.tankSpeed(on: TilePos(x: Int(gameState.tankposition.x), y: Int(gameState.tankposition.y))),
            pillArmour: Int(pill.armorLevel),
            fireInterval: pillHeat.fireInterval(of: pill.number),
            inbound: TakePassSituation.inboundShells(gameState),
            armour: Int(gameState.tankarmor),
            shells: Int(gameState.tankshells),
            ticksSinceHit: Int(gameState.tick - pass.lastHitTick),
            ticksInPass: Int(gameState.tick - pass.startTick),
            gunReaches: aiming.canReach(tile: pill.pos, from: gameState.tankposition),
            aimed: aim.fire,
            gunReady: gameState.gunready)
        takePassController.act(on: situation).apply(to: cmd)
        cmd.gunup = aim.gunup
        cmd.gundown = aim.gundown
    }
}
