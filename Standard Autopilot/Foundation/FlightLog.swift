//
//  FlightLog.swift
//  Standard Autopilot
//
//  Writes the choices between a fight and a retreat, for the training of a
//  model of their outcome.
//

import Foundation

/// Writes one JSON line for each tick on which an enemy tank hunts the tank
/// (`FightOrFlight.isHunted`): what the player sees of the two tanks, the
/// advice of the rules and the advice that the tank follows. It also writes a
/// line for each death of the tank. A training tool reads the deaths of both
/// players of a game from their logs and learns the outcome of each choice.
///
/// The rules choose the same advice in the same situation, so the logs alone
/// do not show what the other choice does there. With the environment
/// variable `XBFLIGHTEXPLORE`, a share of the choices swaps a retreat for a
/// fight or a fight for a retreat, and the swap holds for `overrideTicks`.
///
/// Only a tuning build (the compilation condition `FIGHT_TUNING`) writes the
/// log, to the file that the environment variable `XBFLIGHTLOG` names. In
/// other builds, and without the variable, `shared` is nil.
final class FlightLog {
    /// An advice that replaces the advice of the rules until a tick.
    struct Override {
        let advice: TankAdvice
        let until: Int32
    }

    /// The ticks for which a swapped advice holds: 3 seconds.
    static let overrideTicks: Int32 = 150

    /// The log of this process, or nil when it writes none.
    static let shared: FlightLog? = LineLog(environment: "XBFLIGHTLOG").map(FlightLog.init)

    private let file: LineLog
    /// The share of the choices that swap.
    let exploreShare: Float
    /// The advice of the rules on the last hunted tick, so that a swap is
    /// drawn once for each new choice.
    private var lastRuleAdvice: TankAdvice = .carryOn
    /// The draw of this tick: 0 for none, 1 for a draw that keeps the advice
    /// of the rules, 2 for a draw that swaps it.
    private var draw = 0

    private init(file: LineLog) {
        self.file = file
        exploreShare = Float(ProcessInfo.processInfo.environment["XBFLIGHTEXPLORE"] ?? "") ?? 0
    }

    /// Sets the forced advice of `flight` from `override`, or draws a new
    /// swap when the rules make a new choice of a fight or a retreat. The draw
    /// depends only on `tick` and `player`, so a game with the same seed
    /// swaps the same choices.
    func explore(_ flight: inout FightOrFlight, override: inout Override?, tick: Int32, player: Int) {
        draw = 0
        guard exploreShare > 0, flight.isHunted else {
            lastRuleAdvice = .carryOn
            return
        }
        let rules = flight.ruleAdvice
        defer { lastRuleAdvice = rules }
        if let current = override, tick < current.until {
            flight.forcedAdvice = current.advice
            return
        }
        override = nil
        guard rules != lastRuleAdvice, rules != .carryOn else { return }
        var x = UInt64(bitPattern: Int64(tick)) &* 0x9E37_79B9_7F4A_7C15 ^ UInt64(player) &* 0xBF58_476D_1CE4_E5B9
        x ^= x >> 31
        x = x &* 0x94D0_49BB_1331_11EB
        x ^= x >> 29
        draw = 1
        guard Float(x % 10_000) / 10_000 < exploreShare else { return }
        draw = 2
        let swapped: TankAdvice = rules == .fight ? .retreat : .fight
        override = Override(advice: swapped, until: tick + Self.overrideTicks)
        flight.forcedAdvice = swapped
    }

    /// Writes the line of one tick on which an enemy tank hunts the tank. Its
    /// field `draw` is 1 on a tick on which a draw kept the advice of the
    /// rules, 2 when it swapped it, and 0 on other ticks.
    func record(_ flight: FightOrFlight, tick: Int32, player: Int, state: String) {
        guard flight.isHunted, let threat = flight.threat else { return }
        file.append(String(format: "{\"t\":%d,\"me\":%d,\"en\":%d,\"arm\":%.0f,\"sh\":%.0f,\"d\":%.2f,\"ap\":%.2f,"
                           + "\"earm\":%.1f,\"rate\":%.3f,\"shoot\":%d,\"base\":%.1f,\"ret\":%.1f,\"rule\":\"%@\","
                           + "\"adv\":\"%@\",\"draw\":%d,\"s\":\"%@\"}\n",
                           tick, player, threat.player, flight.armour, flight.shells, threat.distance, threat.approach,
                           threat.armour, threat.chaseRate, threat.canShoot ? 1 : 0, flight.baseTiles ?? -1,
                           flight.retreatArmour, "\(flight.ruleAdvice)", "\(flight.advice)", draw, state))
    }

    /// Writes the line of a death of the tank.
    func recordDeath(tick: Int32, player: Int) {
        file.append(String(format: "{\"t\":%d,\"me\":%d,\"death\":1}\n", tick, player))
        file.flush()
    }
}
