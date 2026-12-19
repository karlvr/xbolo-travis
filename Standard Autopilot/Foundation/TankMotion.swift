//
//  TankMotion.swift
//  Standard Autopilot
//
//  Measures how other tanks move, from the positions that the player sees.
//

import Foundation
import BoloKit

/// Measures the velocity and the turn rate of each enemy tank from the
/// positions that the player sees on each tick.
///
/// A player sees the heading of a tank only in 16 steps, as its picture
/// shows it, but sees its position exactly. The change of the position over a
/// few ticks gives a better velocity than the heading, and the change of the
/// velocity gives the turn rate, which an aim at a turning tank needs. Only a
/// lasting turn counts: a brief change of direction, as at a wall, in a
/// zigzag or from the knockback of a hit, gives a turn rate of 0. Call
/// `observe` for each visible tank on each tick, then `forget` with the tanks
/// of the tick.
struct TankMotionTracker {
    /// The ticks between the two positions of a velocity.
    static let span: Int32 = 4
    /// The most ticks of positions that the tracker keeps for each tank.
    static let history: Int32 = 3 * span + 2
    /// The most that the turn rates of two windows in a row may differ, as a
    /// part of the larger one, for a lasting turn.
    static let turnAgreement: Float = 1
    /// The longest gap in ticks between two sightings of one track.
    static let maxGap: Int32 = 3
    /// The least speed in tiles per second at which the tracker measures a
    /// turn rate.
    static let minTurnSpeed: Float = 0.3
    /// The largest turn rate in radians per second that the tracker gives.
    static let maxTurnRate: Float = 4

    private var tracks: [Int: [(tick: Int32, position: Vec2f)]] = [:]

    /// Records the position of the tank of `player` on `tick`. After a gap of
    /// more than `maxGap` ticks, a new track starts.
    mutating func observe(player: Int, position: Vec2f, tick: Int32) {
        var track = tracks[player] ?? []
        if let last = track.last, tick - last.tick > Self.maxGap || tick <= last.tick {
            track.removeAll()
        }
        track.append((tick, position))
        track.removeAll { tick - $0.tick > Self.history }
        tracks[player] = track
    }

    /// Forgets the tanks of the players that are not in `players`.
    mutating func forget(except players: Set<Int>) {
        tracks = tracks.filter { players.contains($0.key) }
    }

    /// Returns the velocity in tiles per second and the turn rate in radians
    /// per second (positive when the heading angle grows) of the tank of
    /// `player`, or nil when its track is shorter than `span` ticks. The turn
    /// rate is 0 unless the turns of the last two windows of `span` ticks
    /// agree within `turnAgreement`.
    func motion(of player: Int) -> (velocity: Vec2f, turnRate: Float)? {
        guard let track = tracks[player], let now = track.last else { return nil }
        func sample(atOrBefore tick: Int32) -> (tick: Int32, position: Vec2f)? {
            return track.last { $0.tick <= tick }
        }
        func velocity(from a: (tick: Int32, position: Vec2f), to b: (tick: Int32, position: Vec2f)) -> Vec2f? {
            guard a.tick < b.tick else { return nil }
            let dt = Float(b.tick - a.tick) / Float(kTicksPerSec)
            return Vec2f(x: (b.position.x - a.position.x) / dt, y: (b.position.y - a.position.y) / dt)
        }
        // The turn rate between two velocities, or nil when a tank that
        // stands still has no direction.
        func turn(from v0: Vec2f, to v1: Vec2f, seconds: Float) -> Float? {
            guard sqrtf(v0.x * v0.x + v0.y * v0.y) >= Self.minTurnSpeed,
                  sqrtf(v1.x * v1.x + v1.y * v1.y) >= Self.minTurnSpeed else { return nil }
            return normalizeAngle(atan2f(-v1.y, v1.x) - atan2f(-v0.y, v0.x)) / seconds
        }
        guard let t1 = sample(atOrBefore: now.tick - Self.span), let v = velocity(from: t1, to: now) else { return nil }
        let seconds = Float(Self.span) / Float(kTicksPerSec)
        var turnRate: Float = 0
        if let t2 = sample(atOrBefore: t1.tick - Self.span), let v1 = velocity(from: t2, to: t1),
           let t3 = sample(atOrBefore: t2.tick - Self.span), let v2 = velocity(from: t3, to: t2),
           let recent = turn(from: v1, to: v, seconds: seconds), let older = turn(from: v2, to: v1, seconds: seconds),
           recent * older > 0, abs(recent - older) <= Self.turnAgreement * max(abs(recent), abs(older)) {
            turnRate = max(-Self.maxTurnRate, min(Self.maxTurnRate, recent))
        }
        return (v, turnRate)
    }
}
