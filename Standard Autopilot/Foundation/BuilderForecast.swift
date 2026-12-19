//
//  BuilderForecast.swift
//  Standard Autopilot
//
//  Predicts where an enemy builder goes, for a shot at it.
//

import Foundation
import BoloKit

/// Predicts the path of an enemy builder, for a shot at it.
///
/// A builder walks in a straight line to the tile of a job, works there for
/// `workTicks` ticks, and walks in a straight line back to its tank. A shell
/// flies only twice as fast as a builder walks, so a shot must aim where the
/// builder will be: a builder that works now will soon walk back. The player
/// does not see the tile of a job, but sees a builder stand still and sees
/// the tank that it goes back to. Make a forecast from the visible builder and
/// the tank of its owner, then ask it for a shot.
struct BuilderForecast {
    /// The ticks for which a builder works on a tile (BUILDERBUILDTIME).
    static let workTicks = 20
    /// The speed of a builder in tiles per second on grass and road
    /// (BUILDERMAXSPEED).
    static let walkSpeed: Float = 3.125
    /// The cosine of the largest angle between the motion of a builder and the
    /// direction to its tank for which the builder walks back to its tank.
    static let homeCosine: Float = 0.94
    /// The distance in tiles from its tank at which a builder goes into it.
    static let homeRadius: Float = 0.5
    /// The longest flight in seconds that a shot plans for.
    static let maxFlight: Float = 1.5

    let position: Vec2f
    let velocity: Vec2f
    /// The ticks for which the builder has stood still, or nil while it walks.
    let stillTicks: Int?
    /// The position of the tank that the builder goes back to, when the player
    /// sees that tank.
    let home: Vec2f?
    /// Returns the speed in tiles per second at which the builder walks at a
    /// point: it depends on the terrain.
    let speed: (Vec2f) -> Float

    /// True when the builder walks to a job: its next stop is unknown.
    var walksToJob: Bool {
        return stillTicks == nil && !walksHome
    }

    /// True when the builder walks back to its tank.
    private var walksHome: Bool {
        guard stillTicks == nil, let home else { return false }
        let toHome = Vec2f(x: home.x - position.x, y: home.y - position.y)
        let speed = sqrtf(velocity.x * velocity.x + velocity.y * velocity.y)
        let gap = sqrtf(toHome.x * toHome.x + toHome.y * toHome.y)
        guard speed > 0.2, gap > 0.01 else { return false }
        return (velocity.x * toHome.x + velocity.y * toHome.y) / (speed * gap) >= Self.homeCosine
    }

    /// Returns the positions of the builder on each of the next `ticks`
    /// ticks, from now on. An element is nil from the tick on which the
    /// builder is back in its tank. A builder that walks to a job keeps its
    /// velocity, and a builder on its way back walks at the speed of the
    /// terrain under it.
    func positions(ticks: Int) -> [Vec2f?] {
        var result: [Vec2f?] = []
        result.reserveCapacity(ticks + 1)
        let perTick = 1 / Float(kTicksPerSec)
        var point = position
        var rest = stillTicks.map { max(0, Self.workTicks - $0) } ?? 0
        let goesHome = (stillTicks != nil || walksHome) && home != nil
        for tick in 0...ticks {
            if tick > 0 {
                if !goesHome {
                    point = Vec2f(x: point.x + velocity.x * perTick, y: point.y + velocity.y * perTick)
                } else if rest > 0 {
                    rest -= 1
                } else if let home {
                    let gap = distance(point, home)
                    let step = speed(point) * perTick
                    if gap - step <= Self.homeRadius {
                        result.append(contentsOf: [Vec2f?](repeating: nil, count: ticks + 1 - tick))
                        return result
                    }
                    point = Vec2f(x: point.x + (home.x - point.x) * step / gap,
                                  y: point.y + (home.y - point.y) * step / gap)
                }
            }
            result.append(point)
        }
        return result
    }

    /// Returns the shot from `shooter` whose shell meets the builder, with the
    /// distance at which they meet, or nil when the builder is back in its
    /// tank first or no shell catches it within `maxFlight` seconds. A shell
    /// starts half a tile in front of the tank.
    func shot(from shooter: Vec2f) -> AimingController.LeadSolution? {
        let path = positions(ticks: Int(Self.maxFlight * Float(kTicksPerSec)))
        for (tick, point) in path.enumerated() {
            guard let point else { return nil }
            let gap = distance(shooter, point)
            if 0.5 + kShellVelocity * Float(tick) / Float(kTicksPerSec) >= gap {
                return AimingController.LeadSolution(angle: angleTo(from: shooter, to: point), distance: gap)
            }
        }
        return nil
    }
}
