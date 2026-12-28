//
//  SteeredTakePass.swift
//  Standard Autopilot
//
//  A pass of a pillbox take that a small learned network steers: the
//  network sets a heading and a speed, and a fixed driver presses the keys.
//

import Foundation
import BoloKit

/// The path of one shell that passes near the tank, if the tank and the
/// shell keep their velocities.
struct TakePassShell: Equatable {
    /// The ticks until the shell is nearest to the tank.
    var ticks: Float
    /// The distance in tiles from the centre of the tank to the shell when
    /// the shell is nearest, positive when the shell passes to the left of
    /// the tank's heading.
    var miss: Float
}

extension TakePassSituation {
    /// Returns the paths of the shells of `gameState` that come within
    /// `width` tiles of the centre of the tank if the tank keeps its present
    /// velocity, from the nearest in time. The tank's own shells fly away
    /// from it and are not in the list.
    static func shellPaths(_ gameState: GSRobotGameState, width: Float = 1.2) -> [TakePassShell] {
        guard gameState.shellscount > 0 else { return [] }
        let tank = gameState.tankposition
        let shellStep = kShellVelocity / Float(kTicksPerSec)
        let tankStep = gameState.tankspeed / Float(kTicksPerSec)
        // The game angle has y up, and the map has y down.
        let hx = cosf(gameState.tankangle), hy = -sinf(gameState.tankangle)
        var paths: [TakePassShell] = []
        for i in 0..<Int(gameState.shellscount) {
            let shell = gameState.shells[i]
            let px = shell.position.x - tank.x, py = shell.position.y - tank.y
            let vx = cosf(shell.direction) * shellStep - hx * tankStep
            let vy = -sinf(shell.direction) * shellStep - hy * tankStep
            let vv = vx * vx + vy * vy
            guard vv > 0 else { continue }
            let t = -(px * vx + py * vy) / vv
            guard t > 0 else { continue }
            let mx = px + vx * t, my = py + vy * t
            guard mx * mx + my * my < width * width else { continue }
            // The left of the heading (hx, hy) on the map is (hy, -hx).
            paths.append(TakePassShell(ticks: t, miss: mx * hy - my * hx))
        }
        return paths.sorted { $0.ticks < $1.ticks }
    }

    /// Returns the ticks since the newest shell of `gameState` that left the
    /// pillbox at `pill`, or nil when no shell in flight left it. A shell left
    /// the pillbox when it flies away from the pillbox's centre, along the
    /// line from that centre.
    static func pillShotAge(_ gameState: GSRobotGameState, pill: Vec2f) -> Float? {
        guard gameState.shellscount > 0 else { return nil }
        let shellStep = kShellVelocity / Float(kTicksPerSec)
        var newest: Float?
        for i in 0..<Int(gameState.shellscount) {
            let shell = gameState.shells[i]
            let rx = shell.position.x - pill.x, ry = shell.position.y - pill.y
            let distance = (rx * rx + ry * ry).squareRoot()
            guard distance > 0.05 else { return 0 }
            let along = (rx * cosf(shell.direction) - ry * sinf(shell.direction)) / distance
            guard along > 0.98 else { continue }
            let age = distance / shellStep
            newest = min(newest ?? age, age)
        }
        return newest
    }
}

/// A heading and a speed for one tick of a pass, before the driver turns
/// them into keys.
struct TakePassTargets: Equatable {
    /// The bearing of the pillbox from the heading of the tank that the
    /// driver steers to, in radians, positive to the left.
    var bearing: Float
    /// The speed that the driver drives to, in tiles per second.
    var speed: Float
    /// The bearing error in radians within which the driver does not turn.
    var tolerance: Float
}

extension ClassicalTakePass {
    /// Returns the heading and the speed of the scripted pass in `situation`,
    /// when the tank does not leave. A driver that steers to them presses
    /// the keys of the scripted pass, apart from the shot and from a keep in
    /// place of a press that changes nothing.
    func targets(_ situation: TakePassSituation) -> TakePassTargets {
        if let landing = situation.inbound.first, landing <= dodgeTicks {
            let side: Float = situation.bearing > 0 || (situation.bearing == 0 && situation.turnSpeed < 0) ? 1 : -1
            return TakePassTargets(bearing: side * dodgeAngle, speed: situation.groundSpeed, tolerance: 0.1)
        }
        let tolerance = atanf(0.4 / max(situation.distance, 0.4)) / 2
        let stopping = situation.speed * situation.speed / (2 * kTankAcceleration)
        let speed = situation.distance - stopping > firingDistance ? situation.groundSpeed : 0
        return TakePassTargets(bearing: 0, speed: speed, tolerance: tolerance)
    }

    /// Returns true when the scripted pass dodges a shell in `situation`.
    func dodges(_ situation: TakePassSituation) -> Bool {
        if let landing = situation.inbound.first { return landing <= dodgeTicks }
        return false
    }
}

/// Turns a heading and a speed into the turn and the drive keys of one tick.
enum TakePassDriver {
    /// Returns the keys that steer the tank of `situation` to `targets`, with
    /// the shot `fire`.
    static func keys(to targets: TakePassTargets, in situation: TakePassSituation, fire: Bool) -> TakePassChoice {
        // A turn to the right makes the bearing of the pillbox larger.
        let error = targets.bearing - situation.bearing
        let turn: TakePassChoice.Turn = error > targets.tolerance ? .right
            : error < -targets.tolerance ? .left : .straight
        let margin = 0.05 * max(situation.groundSpeed, 0.1)
        let drive: TakePassChoice.Drive = targets.speed > situation.speed + margin ? .accelerate
            : targets.speed < situation.speed - margin ? .brake : .keep
        return TakePassChoice(turn: turn, drive: drive, fire: fire)
    }
}

/// A pass that a small learned network steers, on top of the scripted pass.
///
/// The network moves the heading and the speed of the scripted pass, and a
/// fixed driver presses the keys. The tank fires and leaves as in the
/// scripted pass. A network whose outputs are all 0 drives as the scripted
/// pass, so a search can start from it, and a small change of the network
/// gives a small change of the path. The controller holds each output of the
/// network for `holdTicks` ticks. A small output does not change the
/// scripted pass, so that a network that is near 0 still aims the gun.
struct SteeredTakePass: TakePassControlling {
    /// The number of outputs: the change of the bearing and of the speed.
    static let outputCount = 2

    let network: FightNetwork
    let classical: ClassicalTakePass
    /// The ticks for which the controller holds an output of the network.
    var holdTicks = max(1, Int(TakeParameters.active.takeSteerHold))
    /// The largest change of the bearing of the scripted pass, in radians.
    var maxTurn = TakeParameters.active.takeSteerTurn * .pi / 180

    /// The output, from 0 to 1, below which the controller does not change
    /// the scripted pass. A small output then keeps the gun aimed.
    var deadZone = TakeParameters.active.takeSteerDeadZone

    /// Returns `value`, from -1 to 1, less `deadZone` towards 0 and scaled
    /// back to -1 to 1.
    func outsideDeadZone(_ value: Float) -> Float {
        let size = abs(value) - deadZone
        return size > 0 ? copysignf(size / (1 - deadZone), value) : 0
    }

    /// Makes a controller, or returns nil when `network` does not have
    /// `SteeredTakePassFeatures.count` inputs and `outputCount` outputs.
    init?(network: FightNetwork, classical: ClassicalTakePass = ClassicalTakePass()) {
        guard network.inputs == SteeredTakePassFeatures.count, network.outputs == Self.outputCount else { return nil }
        self.network = network
        self.classical = classical
    }

    func act(on situation: TakePassSituation, memory: inout TakePassMemory) -> TakePassChoice {
        if classical.leaves(situation) {
            return classical.act(on: situation)
        }
        let base = classical.targets(situation)
        if memory.holdTicks <= 0 || memory.held.count != Self.outputCount {
            let features = SteeredTakePassFeatures.make(situation, base: base, dodges: classical.dodges(situation))
            memory.held = network.evaluate(features).map { tanhf($0) }
            memory.holdTicks = holdTicks
        }
        memory.holdTicks -= 1
        var targets = base
        targets.bearing = normalizeAngle(base.bearing + maxTurn * outsideDeadZone(memory.held[0]))
        targets.speed = min(max(base.speed + situation.groundSpeed * outsideDeadZone(memory.held[1]), 0),
                            situation.groundSpeed)
        var keys = TakePassDriver.keys(to: targets, in: situation, fire: situation.aimed && situation.gunReaches)
        if classical.modelDodge {
            keys.drive = classical.safestDrive(situation, preferred: keys.drive)
        }
        return keys
    }
}

/// The inputs of the steered pass network, made from a situation and the
/// targets of the scripted pass. Each value is scaled to about -1 to 1.
enum SteeredTakePassFeatures {
    /// The number of inputs.
    static let count = 27

    /// Returns the inputs for `situation`, with `base`, the targets of the
    /// scripted pass, and `dodges`, true when the scripted pass dodges.
    static func make(_ situation: TakePassSituation, base: TakePassTargets, dodges: Bool) -> [Float] {
        let maxSpeed = kRoadMaxSpeed
        func shell(_ k: Int) -> (Float, Float) {
            guard k < situation.shellPaths.count else { return (1, 0) }
            let path = situation.shellPaths[k]
            return (min(path.ticks / 25, 1), path.miss / 1.2)
        }
        let first = shell(0), second = shell(1)
        let sincePillShot = situation.ticksSincePillShot.map { Float($0) } ?? 100
        let untilPillShot = max(0, situation.fireInterval - sincePillShot)
        let x: [Float] = [
            situation.distance / 8,
            sinf(situation.bearing),
            cosf(situation.bearing),
            situation.speed * cosf(situation.bearing) / maxSpeed,
            situation.speed * sinf(situation.bearing) / maxSpeed,
            situation.turnSpeed / kRoadTurnRate,
            situation.groundSpeed / maxSpeed,
            Float(situation.pillArmour) / 15,
            min(situation.fireInterval, 100) / 100,
            min(sincePillShot, 100) / 100,
            min(untilPillShot, 100) / 100,
            first.0, first.1,
            second.0, second.1,
            Float(situation.armour) / Float(kMaxArmor),
            Float(situation.shells) / Float(kMaxShells),
            min(Float(situation.ticksSinceHit), 100) / 100,
            situation.gunReaches ? 1 : 0,
            situation.aimed ? 1 : 0,
            situation.gunReady ? 1 : 0,
            base.bearing / (.pi / 2),
            base.speed / maxSpeed,
            dodges ? 1 : 0,
        ] + situation.driveMisses.map { min($0, 1.2) / 1.2 }
        assert(x.count == count)
        return x
    }
}

/// Loads the learned pass controller of a robot.
enum TakePassNetworks {
    /// Returns the controller of the network in the JSON file that the
    /// environment variable `XBTAKENET` names, in a tuning build (the
    /// compilation condition `FIGHT_TUNING`), or else the network in the
    /// resource `TakePassNetwork.json` of `bundle`. The shape of the network
    /// picks the controller: a `NeuralTakePass` or a `SteeredTakePass`.
    /// Returns nil when neither file exists. A file named by `XBTAKENET` that
    /// does not hold a network of either shape stops the robot, so that a
    /// search does not go on with the scripted pass.
    static func load(bundle: Bundle) -> TakePassControlling? {
        #if FIGHT_TUNING
        if let path = ProcessInfo.processInfo.environment["XBTAKENET"], !path.isEmpty {
            guard let data = FileManager.default.contents(atPath: path), let network = FightNetwork(json: data),
                  let controller = controller(for: network) else {
                fatalError("The file \(path) does not hold a pass network of a known shape")
            }
            return controller
        }
        #endif
        guard let url = bundle.url(forResource: "TakePassNetwork", withExtension: "json"),
              let data = try? Data(contentsOf: url), let network = FightNetwork(json: data) else { return nil }
        return controller(for: network)
    }

    /// Returns the controller that fits the shape of `network`, or nil.
    static func controller(for network: FightNetwork) -> TakePassControlling? {
        if let steered = SteeredTakePass(network: network) { return steered }
        return NeuralTakePass(network: network)
    }
}
