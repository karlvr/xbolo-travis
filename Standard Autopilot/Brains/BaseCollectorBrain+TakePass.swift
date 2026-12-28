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
/// one (see `TakePassNetworks.load`), or else the scripted pass.
private let takePassController: TakePassControlling =
    TakePassNetworks.load(bundle: Bundle(for: BaseCollectorBrain.self)) ?? ClassicalTakePass()

extension BaseCollectorBrain {

    /// The distance from the pillbox in tiles within which a pass starts.
    var takePassStartDistance: Float { 9.5 }
    /// The longest pass in ticks. After it, the brain drives the tank.
    var takePassTickLimit: Int32 { 40 * Int32(kTicksPerSec) }

    /// Drives the tank for one tick of a pass at `pill` when
    /// `TakeParameters.takeNet` is on and the attack has no walls. A pass
    /// starts on the way in, `takePassStartDistance` tiles from the pillbox,
    /// when the ground from the tank to 5 tiles from the pillbox is fast and
    /// open. Before that, the tank drives to the waiting tile of an open
    /// lane (see `takeLaneWait`) and in along it. It ends when the tank is out of the reach of the pillbox's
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
            driveTakePass(&pass, pill: pill, dist: dist, cmd: cmd, gameState: gameState)
            attack.pass = pass
            return true
        }
        // The armour that the brain needs to go in, as for its own sorties.
        let minArmour = attack.returns == 0 ? pillAttackMinArmour
            : attack.finishing ? 10 : Int(TakeParameters.active.burstRetryArmour)
        guard gameState.tankarmor > Int32(minArmour) - 10 else { return false }
        guard case .approaching = attack.phase, !otherPillFires else { return false }
        let onLane = isOnWaitLane(attack, pill: pill, tank: gameState.tankposition)
            || isOpenTakeLane(to: pill, from: gameState.tankposition)
        if !(onLane && dist <= takePassStartDistance) {
            // Out of the range of the pillbox, the tank drives to an open
            // lane first, also when the way there passes near the range.
            return dist > WorldModel.pillRange + 0.3
                && approachTakeLane(&attack, pill: pill, cmd: cmd, gameState: gameState)
        }
        // A pass starts at the edge of the range, as the controller learnt it.
        guard dist > WorldModel.pillRange - 0.5, gameState.tankarmor >= floor + 10,
              gameState.tankshells > Int32(kLowShellsThreshold), gameState.tankhasboat == 0 else { return false }
        NSLog("[Brain] Pass at pillbox %d starts %.1f tiles out: armour %d, shells %d, pillbox armour %d",
              pill.number, dist, gameState.tankarmor, gameState.tankshells, pill.armorLevel)
        var pass = TakePass(startTick: gameState.tick, lastHitTick: gameState.tick, armour: gameState.tankarmor,
                            startPillArmour: Int32(pill.armorLevel))
        attack.phase = .firing
        attack.firingArmour = gameState.tankarmor
        attack.firingPillArmour = Int(pill.armorLevel)
        attack.firingShells = gameState.tankshells
        driveTakePass(&pass, pill: pill, dist: dist, cmd: cmd, gameState: gameState)
        attack.pass = pass
        return true
    }

    /// Returns true when `pill` has an open lane (see `takeLaneWait`) and
    /// `TakeParameters.openLaneWalls` is 0 or `TakeParameters.takeNet` is
    /// on, so that the attack plans no walls.
    func skipsWallsOnOpenLane(to pill: PillInfo, gameState: GSRobotGameState) -> Bool {
        return (TakeParameters.active.openLaneWalls <= 0 || TakeParameters.active.takeNet > 0)
            && takeLaneWait(for: pill, near: gameState.tankposition) != nil
    }

    /// The distance in tiles from the pillbox to the waiting tile of a lane.
    var takeLaneWaitDistance: Float { 11 }

    /// Returns the waiting tile of the open lane to `pill` nearest to
    /// `from`, or nil when the pillbox has no open lane. A lane is open when
    /// each tile of a strip 3 tiles wide from the waiting tile to 5 tiles
    /// from the pillbox, and of a disc beside the inner end where the tank
    /// turns out at full speed, is grass, road or a base. No other hostile
    /// pillbox may fire at the waiting tile.
    func takeLaneWait(for pill: PillInfo, near from: Vec2f) -> TilePos? {
        let centre = pill.pos.vec2f
        var best: (tile: TilePos, cost: Float)?
        for step in 0..<72 {
            let bearing = Float(step) * Float.pi / 36
            let ux = cosf(bearing), uy = sinf(bearing)
            let wait = TilePos(x: Int(floorf(centre.x + ux * takeLaneWaitDistance)),
                               y: Int(floorf(centre.y + uy * takeLaneWaitDistance)))
            let cost = distance(from, wait.vec2f)
            if let best, best.cost <= cost { continue }
            guard world.tankSpeed(on: wait) >= kGrassMaxSpeed,
                  world.pillsThreatening(wait).allSatisfy({ $0.number == pill.number || $0.ownership != .hostile }),
                  isOpenTakeLane(to: pill, from: wait.vec2f),
                  [Float(1), -1].contains(where: { hasTurnRoom(pill: pill, ux: ux, uy: uy, side: $0) }) else { continue }
            best = (wait, cost)
        }
        return best?.tile
    }

    /// Returns true when the disc beside the inner end of the lane of `pill`
    /// on the direction (`ux`, `uy`), on `side` (+1 or -1), is grass, road or
    /// a base. The tank turns out of the pass there.
    private func hasTurnRoom(pill: PillInfo, ux: Float, uy: Float, side: Float) -> Bool {
        let centre = pill.pos.vec2f
        let turnRadius = kRoadMaxSpeed / kRoadTurnRate
        let cx = centre.x + ux * (5 + turnRadius) - uy * side * turnRadius
        let cy = centre.y + uy * (5 + turnRadius) + ux * side * turnRadius
        let reach = turnRadius + 0.375
        var dy = -reach
        while dy <= reach {
            var dx = -reach
            while dx <= reach {
                if dx * dx + dy * dy <= reach * reach {
                    let tile = TilePos(x: Int(floorf(cx + dx)), y: Int(floorf(cy + dy)))
                    if tile != pill.pos && (world.tankSpeed(on: tile) < kGrassMaxSpeed
                                            || world.pills.contains(where: { $0.pos == tile })) {
                        return false
                    }
                }
                dx += 0.25
            }
            dy += 0.25
        }
        return true
    }

    /// Returns true when the tank at `tank` is within 0.7 tiles of the line
    /// from the waiting tile of `attack` to `pill`, and no further from the
    /// pillbox than the waiting tile.
    private func isOnWaitLane(_ attack: PillAttack, pill: PillInfo, tank: Vec2f) -> Bool {
        guard let wait = attack.passWait?.vec2f else { return false }
        let centre = pill.pos.vec2f
        let length = distance(wait, centre)
        guard length > 0 else { return false }
        let ux = (centre.x - wait.x) / length, uy = (centre.y - wait.y) / length
        let rx = tank.x - wait.x, ry = tank.y - wait.y
        let along = rx * ux + ry * uy
        return along >= -0.7 && along <= length - 5 && abs(rx * uy - ry * ux) <= 0.7
    }

    /// Drives the tank to the waiting tile of an open lane to `pill`, and
    /// from there straight in along the lane, so that a pass can start. Use
    /// this while the tank approaches from beyond `takePassStartDistance`.
    /// Returns true when it drove the tank, and false when the pillbox has
    /// no open lane or the tank has no path to it.
    private func approachTakeLane(_ attack: inout PillAttack, pill: PillInfo, cmd: GSRobotCommandState,
                                  gameState: GSRobotGameState) -> Bool {
        let tank = gameState.tankposition
        if isOnWaitLane(attack, pill: pill, tank: tank)
            || (isOpenTakeLane(to: pill, from: tank) && distance(tank, pill.pos.vec2f) <= takeLaneWaitDistance + 1.5) {
            // On the lane: straight in.
            applySteeringToCmd(steering.steerToward(target: pill.pos.vec2f, gameState: gameState), cmd: cmd)
            return true
        }
        let tankTile = TilePos(x: Int(tank.x), y: Int(tank.y))
        if attack.passWait == nil || replanCounter >= replanInterval || currentPath == nil {
            guard let wait = takeLaneWait(for: pill, near: tank),
                  planPathToTarget(from: tankTile, to: wait) else {
                attack.passWait = nil
                return false
            }
            if attack.passWait != wait {
                NSLog("[Brain] Lane for pillbox %d from (%d, %d)", pill.number, wait.x, wait.y)
            }
            attack.passWait = wait
        }
        guard let path = currentPath, !path.isEmpty else { return false }
        followPathBreakingWalls(path, cmd: cmd, gameState: gameState, tolerance: SteeringController.exactPath)
        return true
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
    private func driveTakePass(_ pass: inout TakePass, pill: PillInfo, dist: Float, cmd: GSRobotCommandState,
                               gameState: GSRobotGameState) {
        let aim = aiming.aimAtSolid(tile: pill.pos, gameState: gameState)
        if let age = TakePassSituation.pillShotAge(gameState, pill: pill.pos.vec2f) {
            pass.lastPillShotTick = max(pass.lastPillShotTick ?? .min, gameState.tick - Int32(age.rounded()))
        }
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
            gunReady: gameState.gunready,
            shellPaths: TakePassSituation.shellPaths(gameState),
            ticksSincePillShot: pass.lastPillShotTick.map { Int(gameState.tick - $0) },
            driveMisses: ShellDodger().closestApproaches(gameState: gameState).reversed(),
            pillHitsInPass: max(0, Int(pass.startPillArmour) - Int(pill.armorLevel)))
        takePassController.act(on: situation, memory: &pass.memory).apply(to: cmd)
        cmd.gunup = aim.gunup
        cmd.gundown = aim.gundown
    }
}
