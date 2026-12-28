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
    /// The paths of the shells that pass near the tank if the tank keeps its
    /// velocity, from the nearest in time.
    var shellPaths: [TakePassShell] = []
    /// The ticks since the last shot of the pillbox, or nil when the tank
    /// did not see one in this pass.
    var ticksSincePillShot: Int?
    /// The nearest distance in tiles between the tank and the shells that
    /// fly towards it, if the tank brakes, keeps its speed or accelerates
    /// until the shells pass, in the order of `TakePassChoice.Drive`.
    /// `Float.infinity` when no shell flies towards the tank.
    var driveMisses: [Float] = [.infinity, .infinity, .infinity]
    /// The armour that the pillbox lost in this pass.
    var pillHitsInPass = 0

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
    /// Returns the keys for `situation`. A controller can keep what it needs
    /// from one tick of the pass to the next in `memory`, which starts empty
    /// at the start of each pass.
    func act(on situation: TakePassSituation, memory: inout TakePassMemory) -> TakePassChoice
}

/// What a pass controller keeps from one tick of a pass to the next.
struct TakePassMemory {
    /// The values that a controller holds over several ticks, or empty.
    var held: [Float] = []
    /// The ticks for which the controller still holds `held`.
    var holdTicks = 0
    /// True after the controller decided to leave the pillbox.
    var leaving = false
    /// The ticks for which a leaving tank still swerves, and the side of
    /// the swerve: 1 to the right of the way out, -1 to the left.
    var swerveTicks = 0
    var swerveSide: Float = 0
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
    /// True when the scripted pass changes its drive to the one that makes
    /// the shells miss by the most, when its own drive lets a shell hit.
    var modelDodge = TakeParameters.active.takeDodgeModel > 0
    /// The angle in radians between the heading and the direction to the
    /// pillbox while the tank drives in from beyond `approachDistance`, or 0
    /// when the tank drives straight in.
    var approachAngle = TakeParameters.active.takeApproachAngle * .pi / 180
    /// The distance in tiles beyond which the tank drives in at
    /// `approachAngle`.
    var approachDistance = TakeParameters.active.takeApproachDistance
    /// The hits on the pillbox after which the tank leaves, or 0 when the
    /// tank leaves only on its own armour.
    var burstHits = Int(TakeParameters.active.takePassHits)
    /// The distance in tiles from the pillbox at which a pass that drives
    /// through without stopping turns away, or 0 when the tank stops at
    /// `firingDistance`.
    var turnDistance = TakeParameters.active.takePassTurnDistance
    /// The ticks before a shell lands at which a leaving tank swerves, or 0
    /// when it drives straight away.
    var leaveDodgeTicks = TakeParameters.active.takeLeaveDodgeTicks
    /// The angle in radians of the swerve of a leaving tank.
    var leaveDodgeAngle = TakeParameters.active.takeLeaveDodgeAngle * .pi / 180
    /// The ticks for which a leaving tank holds a swerve once it starts, or
    /// 0 when it swerves only while a shell flies at it.
    var leaveDodgeHold = Int(TakeParameters.active.takeLeaveDodgeHold)
    /// The distance in tiles within which a shell that passes the tank at
    /// its present velocity makes a leaving tank swerve.
    static let swerveMiss: Float = 0.8
    /// The distance in tiles between a shell and the centre of the tank below
    /// which the shell hits.
    static let hitDistance: Float = 0.6

    /// Returns true when the tank leaves the pillbox in `situation`: the
    /// pillbox is dead, the tank has no shells, a hit in this pass left the
    /// tank with `leaveArmour` or less, or the pillbox lost `burstHits` armour
    /// in this pass.
    func leaves(_ situation: TakePassSituation) -> Bool {
        let hit = situation.ticksSinceHit < situation.ticksInPass
        let burstDone = burstHits > 0 && situation.pillHitsInPass >= burstHits
        return situation.pillArmour == 0 || situation.shells == 0 || (hit && situation.armour <= leaveArmour) || burstDone
    }

    func act(on situation: TakePassSituation, memory: inout TakePassMemory) -> TakePassChoice {
        if turnDistance > 0 && situation.distance <= turnDistance {
            memory.leaving = true
        }
        if memory.leaving || (leaveDodgeHold > 0 && leaves(situation)) {
            memory.leaving = true
            return leave(situation, memory: &memory)
        }
        return act(on: situation)
    }

    /// Returns the keys of the scripted pass for `situation`.
    func act(on situation: TakePassSituation) -> TakePassChoice {
        let tolerance = atanf(0.4 / max(situation.distance, 0.4)) / 2
        if leaves(situation) {
            return leave(situation)
        }
        if let landing = situation.inbound.first, landing <= dodgeTicks {
            return dodge(situation)
        }
        if approachAngle > 0 && situation.distance > approachDistance {
            return approach(situation)
        }
        let turn: TakePassChoice.Turn = situation.bearing > tolerance ? .left
            : situation.bearing < -tolerance ? .right : .straight
        let stopping = situation.speed * situation.speed / (2 * kTankAcceleration)
        var drive: TakePassChoice.Drive = turnDistance > 0 || situation.distance - stopping > firingDistance
            ? .accelerate : .brake
        if modelDodge {
            drive = safestDrive(situation, preferred: drive)
        }
        return TakePassChoice(turn: turn, drive: drive, fire: situation.aimed && situation.gunReaches)
    }
}

extension ClassicalTakePass {
    /// Returns the keys that put the pillbox behind the tank and drive away.
    /// When a shell of the pillbox will pass within `swerveMiss` tiles of the
    /// tank within `leaveDodgeTicks`, the tank swerves by `leaveDodgeAngle`
    /// for `leaveDodgeHold` ticks, away from the side on which the shell
    /// passes.
    func leave(_ situation: TakePassSituation, memory: inout TakePassMemory) -> TakePassChoice {
        guard leaveDodgeHold > 0 else { return leave(situation) }
        if memory.swerveTicks == 0, let shell = situation.shellPaths.first(where: {
            $0.ticks <= leaveDodgeTicks && abs($0.miss) < Self.swerveMiss
        }) {
            memory.swerveTicks = leaveDodgeHold
            memory.swerveSide = shell.miss >= 0 ? 1 : -1
        }
        var away = normalizeAngle(situation.bearing + .pi)
        // The swerve starts only once the pillbox is mostly behind the tank:
        // in the turn to leave, it could flip the side of the turn.
        if memory.swerveTicks > 0 && abs(away) < .pi / 2 {
            memory.swerveTicks -= 1
            away -= memory.swerveSide * leaveDodgeAngle
        }
        let turn: TakePassChoice.Turn = abs(away) < 0.3 ? .straight : (away > 0 ? .left : .right)
        return TakePassChoice(turn: turn, drive: .accelerate, fire: false)
    }

    /// Returns the keys that put the pillbox behind the tank and drive away.
    /// When a shell lands within `leaveDodgeTicks`, the tank turns until the
    /// pillbox is `leaveDodgeAngle` from straight behind it, to the side
    /// that needs the smaller turn.
    func leave(_ situation: TakePassSituation) -> TakePassChoice {
        var away = normalizeAngle(situation.bearing + .pi)
        if let landing = situation.inbound.first, landing <= leaveDodgeTicks {
            let side: Float = away >= 0 ? 1 : -1
            away = normalizeAngle(away - side * leaveDodgeAngle)
        }
        let turn: TakePassChoice.Turn = abs(away) < 0.3 ? .straight : (away > 0 ? .left : .right)
        return TakePassChoice(turn: turn, drive: .accelerate, fire: false)
    }

    /// Returns `preferred` when it lets the shells of `situation` miss, or
    /// else the drive that makes them miss by the most.
    func safestDrive(_ situation: TakePassSituation, preferred: TakePassChoice.Drive) -> TakePassChoice.Drive {
        let misses = situation.driveMisses
        guard misses[preferred.rawValue] < Self.hitDistance else { return preferred }
        let best = TakePassChoice.Drive.allCases.max { misses[$0.rawValue] < misses[$1.rawValue] }!
        return misses[best.rawValue] > misses[preferred.rawValue] ? best : preferred
    }

    /// Returns the keys that drive the tank in at an angle: turn until the
    /// pillbox is `approachAngle` to one side of the heading. The tank takes
    /// the side that needs the smaller turn. It brakes when its speed towards
    /// the pillbox would take it inside the firing distance.
    func approach(_ situation: TakePassSituation) -> TakePassChoice {
        let side: Float = situation.bearing > 0 || (situation.bearing == 0 && situation.turnSpeed < 0) ? 1 : -1
        let error = side * approachAngle - situation.bearing
        let turn: TakePassChoice.Turn = error > 0.1 ? .right : error < -0.1 ? .left : .straight
        let inward = max(0, situation.speed * cosf(situation.bearing))
        let stopping = inward * inward / (2 * kTankAcceleration)
        let drive: TakePassChoice.Drive = situation.distance - stopping > firingDistance ? .accelerate : .brake
        return TakePassChoice(turn: turn, drive: drive, fire: situation.aimed && situation.gunReaches)
    }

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
    var classicalWeight = TakeParameters.active.takeNetScripted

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

    func act(on situation: TakePassSituation, memory: inout TakePassMemory) -> TakePassChoice {
        let classicalChoice = classical.act(on: situation)
        var scores = network.evaluate(TakePassFeatures.make(situation, classical: classicalChoice))
        for (k, value) in classicalChoice.oneHot.enumerated() {
            scores[k] += classicalWeight * value
        }
        return TakePassChoice(scores: scores)
    }
}

/// The progress of one pass that a `TakePassControlling` drives.
struct TakePass {
    /// The tick at which the pass started.
    let startTick: Int32
    /// The tick of the last hit on the tank, and the armour after it.
    var lastHitTick: Int32
    var armour: Int32
    /// The armour of the pillbox at the start of the pass.
    let startPillArmour: Int32
    /// True after the tank entered the range of the pillbox.
    var enteredRange = false
    /// The tick of the last shot of the pillbox that the tank saw, or nil.
    var lastPillShotTick: Int32?
    /// What the pass controller keeps between the ticks of this pass.
    var memory = TakePassMemory()
}
