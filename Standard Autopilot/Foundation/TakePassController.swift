//
//  TakePassController.swift
//  Standard Autopilot
//
//  Drives one pass of a pillbox take: in to the pillbox, fire, and out of
//  its range. A small learned network can drive it, on top of a scripted
//  pass.
//

import Foundation
import BoloKit

/// What a player sees or can estimate during one pass at a pillbox, from
/// the tank. The pass happens on fast, open ground (grass or road), so the
/// situation has no terrain apart from the speed of the tile under the tank.
struct TakePassSituation {
    /// The distance in tiles from the tank to the centre of the pillbox.
    var distance: Float
    /// The angle in radians from the tank's heading to the pillbox, from -π
    /// to π. A positive angle is to the left.
    var bearing: Float
    /// The speed of the tank in tiles per second.
    var speed: Float
    /// The turn rate of the tank in radians per second, positive to the left.
    var turnSpeed: Float
    /// The highest speed of the tank on its tile, in tiles per second.
    var groundSpeed: Float
    /// The armour of the pillbox, 0 to 15.
    var pillArmour: Int
    /// The estimated ticks between two shots of the pillbox.
    var fireInterval: Float
    /// The ticks until each shell in flight towards the tank lands on it,
    /// from the nearest.
    var inbound: [Float]
    /// The armour and the shells of the tank.
    var armour: Int
    var shells: Int
    /// The ticks since the last hit on the tank during this pass, or since
    /// the start of the pass.
    var ticksSinceHit: Int
    /// The ticks since the start of the pass.
    var ticksInPass: Int
    /// True when a shell from the gun reaches the pillbox.
    var gunReaches: Bool
    /// True when the gun points at the pillbox, so that a shell now hits it.
    var aimed: Bool
    /// True when the gun has reloaded.
    var gunReady: Bool

    /// Returns the ticks until each shell of `gameState` that flies towards
    /// the tank lands on it, from the nearest. A shell flies towards the tank
    /// when the tank is ahead of it and within `width` tiles of its line.
    static func inboundShells(_ gameState: GSRobotGameState, width: Float = 0.6) -> [Float] {
        guard gameState.shellscount > 0 else { return [] }
        let tank = gameState.tankposition
        let perTick = kShellVelocity / Float(kTicksPerSec)
        var ticks: [Float] = []
        for i in 0..<Int(gameState.shellscount) {
            let shell = gameState.shells[i]
            // The game angle has y up, and the map has y down.
            let dx = cosf(shell.direction), dy = -sinf(shell.direction)
            let rx = tank.x - shell.position.x, ry = tank.y - shell.position.y
            let along = rx * dx + ry * dy
            let across = abs(rx * dy - ry * dx)
            if along > 0.2 && across < width {
                ticks.append(along / perTick)
            }
        }
        return ticks.sorted()
    }
}

/// The keys of one tick of a pass as three choices: the turn, the drive and
/// the shot. The gun range follows the distance to the pillbox by itself.
struct TakePassChoice: Equatable {
    enum Turn: Int, CaseIterable { case left, straight, right }
    enum Drive: Int, CaseIterable { case accelerate, keep, brake }

    var turn: Turn
    var drive: Drive
    /// True when the tank fires.
    var fire: Bool

    /// The number of options of all choices together: the number of scores.
    static let optionCount = Turn.allCases.count + Drive.allCases.count + 2

    init(turn: Turn, drive: Drive, fire: Bool) {
        self.turn = turn
        self.drive = drive
        self.fire = fire
    }

    /// Makes the choice with the highest score of each choice. `scores` has
    /// `optionCount` elements: the turn, the drive and then the shot (no,
    /// yes), each option in the order of its cases.
    init(scores: [Float]) {
        precondition(scores.count == Self.optionCount)
        func best(_ range: Range<Int>) -> Int {
            return range.max { scores[$0] < scores[$1] }! - range.lowerBound
        }
        turn = Turn(rawValue: best(0..<3))!
        drive = Drive(rawValue: best(3..<6))!
        fire = best(6..<8) == 1
    }

    /// The scores in which each option of this choice has 1 and each other
    /// option 0, in the order of `init(scores:)`.
    var oneHot: [Float] {
        var result = [Float](repeating: 0, count: Self.optionCount)
        result[turn.rawValue] = 1
        result[3 + drive.rawValue] = 1
        result[fire ? 7 : 6] = 1
        return result
    }

    /// Sets the keys of this choice on `cmd`. Keep leaves both drive keys up.
    func apply(to cmd: GSRobotCommandState) {
        cmd.left = turn == .left
        cmd.right = turn == .right
        cmd.accelerate = drive == .accelerate
        cmd.decelerate = drive == .brake
        cmd.fire = fire
    }
}

/// Something that chooses the keys of each tick of a pass.
protocol TakePassControlling {
    /// Returns the keys for `situation`.
    func act(on situation: TakePassSituation) -> TakePassChoice
}

/// A scripted pass, as the brain drives a pass without walls: drive in to
/// the reach of the gun, stop, turn to the pillbox and fire, and turn away
/// at full speed when the armour of the tank only covers the way out.
struct ClassicalTakePass: TakePassControlling {
    /// The distance in tiles at which the tank stops to fire.
    var firingDistance: Float = 6.8
    /// The armour at which the tank leaves.
    var leaveArmour = Int(TakeParameters.active.takeNetLeave)
    /// The ticks before a shell lands at which the tank dodges it, or 0 when
    /// the tank does not dodge.
    var dodgeTicks = TakeParameters.active.takeDodgeTicks
    /// The angle in radians between the heading of a dodging tank and the
    /// direction to the pillbox.
    var dodgeAngle = TakeParameters.active.takeDodgeAngle * .pi / 180

    /// Returns true when the tank leaves the pillbox in `situation`: the
    /// pillbox is dead, the tank has no shells, or a hit in this pass left
    /// the tank with `leaveArmour` or less.
    func leaves(_ situation: TakePassSituation) -> Bool {
        let hit = situation.ticksSinceHit < situation.ticksInPass
        return situation.pillArmour == 0 || situation.shells == 0 || (hit && situation.armour <= leaveArmour)
    }

    func act(on situation: TakePassSituation) -> TakePassChoice {
        let tolerance = atanf(0.4 / max(situation.distance, 0.4)) / 2
        if leaves(situation) {
            // Put the pillbox behind the tank and drive away.
            let away = normalizeAngle(situation.bearing + .pi)
            let turn: TakePassChoice.Turn = abs(away) < 0.3 ? .straight : (away > 0 ? .left : .right)
            return TakePassChoice(turn: turn, drive: .accelerate, fire: false)
        }
        if let landing = situation.inbound.first, landing <= dodgeTicks {
            return dodge(situation)
        }
        let turn: TakePassChoice.Turn = situation.bearing > tolerance ? .left
            : situation.bearing < -tolerance ? .right : .straight
        let stopping = situation.speed * situation.speed / (2 * kTankAcceleration)
        let drive: TakePassChoice.Drive = situation.distance - stopping > firingDistance ? .accelerate : .brake
        return TakePassChoice(turn: turn, drive: drive, fire: situation.aimed && situation.gunReaches)
    }
}

extension ClassicalTakePass {
    /// Returns the keys that move the tank off the line of a shell: turn
    /// until the pillbox is `dodgeAngle` to one side of the heading, and
    /// accelerate. The tank takes the side that needs the smaller turn, and
    /// it fires when the gun is still aimed.
    func dodge(_ situation: TakePassSituation) -> TakePassChoice {
        // A positive bearing has the pillbox to the left. A turn to the right
        // makes the bearing larger.
        let side: Float = situation.bearing > 0 || (situation.bearing == 0 && situation.turnSpeed < 0) ? 1 : -1
        let error = side * dodgeAngle - situation.bearing
        let turn: TakePassChoice.Turn = error > 0.1 ? .right : error < -0.1 ? .left : .straight
        return TakePassChoice(turn: turn, drive: .accelerate, fire: situation.aimed && situation.gunReaches)
    }
}

/// The inputs of the pass network, made from a situation and the choice of
/// the scripted pass. Each value is scaled to about -1 to 1.
enum TakePassFeatures {
    /// The number of inputs.
    static let count = 18 + TakePassChoice.optionCount

    /// Returns the inputs for `situation` and the scripted choice `classical`.
    static func make(_ situation: TakePassSituation, classical: TakePassChoice) -> [Float] {
        func landing(_ k: Int) -> Float {
            return k < situation.inbound.count ? min(situation.inbound[k] / 25, 1) : 1
        }
        var x: [Float] = [
            situation.distance / 8,
            sinf(situation.bearing),
            cosf(situation.bearing),
            situation.speed / kRoadMaxSpeed,
            situation.turnSpeed / kRoadTurnRate,
            situation.groundSpeed / kRoadMaxSpeed,
            Float(situation.pillArmour) / 15,
            min(situation.fireInterval, 100) / 100,
            min(Float(situation.inbound.count), 4) / 4,
            landing(0),
            landing(1),
            Float(situation.armour) / Float(kMaxArmor),
            Float(situation.shells) / Float(kMaxShells),
            min(Float(situation.ticksSinceHit), 100) / 100,
            min(Float(situation.ticksInPass), 1500) / 1500,
            situation.gunReaches ? 1 : 0,
            situation.aimed ? 1 : 0,
            situation.gunReady ? 1 : 0,
        ]
        x += classical.oneHot
        assert(x.count == count)
        return x
    }
}

/// A pass that a small learned network drives, on top of the scripted pass.
///
/// The network adds its outputs to the scores of the options, and the
/// scripted choice adds `classicalWeight` to its options, so a network whose
/// outputs are all 0 presses the same keys as the scripted pass. A search
/// can then start from the scripted pass.
struct NeuralTakePass: TakePassControlling {
    /// The score that the scripted choice adds to its options.
    static let classicalWeight: Float = 1

    let network: FightNetwork
    let classical: ClassicalTakePass

    /// Makes a controller, or returns nil when `network` does not have
    /// `TakePassFeatures.count` inputs and `TakePassChoice.optionCount`
    /// outputs.
    init?(network: FightNetwork, classical: ClassicalTakePass = ClassicalTakePass()) {
        guard network.inputs == TakePassFeatures.count, network.outputs == TakePassChoice.optionCount else { return nil }
        self.network = network
        self.classical = classical
    }

    func act(on situation: TakePassSituation) -> TakePassChoice {
        let classicalChoice = classical.act(on: situation)
        var scores = network.evaluate(TakePassFeatures.make(situation, classical: classicalChoice))
        for (k, value) in classicalChoice.oneHot.enumerated() {
            scores[k] += Self.classicalWeight * value
        }
        return TakePassChoice(scores: scores)
    }

    /// Returns the controller of the network in the JSON file that the
    /// environment variable `XBTAKENET` names, in a tuning build (the
    /// compilation condition `FIGHT_TUNING`), or else the network in the
    /// resource `TakePassNetwork.json` of `bundle`. Returns nil when neither
    /// exists. A file named by `XBTAKENET` that does not hold a network of
    /// the right shape stops the robot, so that a search does not go on
    /// with the scripted pass.
    static func load(bundle: Bundle) -> NeuralTakePass? {
        #if FIGHT_TUNING
        if let path = ProcessInfo.processInfo.environment["XBTAKENET"], !path.isEmpty {
            guard let data = FileManager.default.contents(atPath: path), let network = FightNetwork(json: data),
                  let controller = NeuralTakePass(network: network) else {
                fatalError("The file \(path) does not hold a pass network with \(TakePassFeatures.count) inputs and \(TakePassChoice.optionCount) outputs")
            }
            return controller
        }
        #endif
        guard let url = bundle.url(forResource: "TakePassNetwork", withExtension: "json"),
              let data = try? Data(contentsOf: url), let network = FightNetwork(json: data) else { return nil }
        return NeuralTakePass(network: network)
    }
}

/// The progress of one pass that a `TakePassControlling` drives.
struct TakePass {
    /// The tick at which the pass started.
    let startTick: Int32
    /// The tick of the last hit on the tank, and the armour after it.
    var lastHitTick: Int32
    var armour: Int32
    /// True after the tank entered the range of the pillbox.
    var enteredRange = false
}
