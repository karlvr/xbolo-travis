//
//  MotionModel.swift
//  Standard Autopilot
//
//  Where an enemy tank goes, as learned from duels.
//

import Foundation

/// Predicts where an enemy tank in a fight is after a short time.
///
/// The prediction starts from a straight line at the measured velocity of
/// the tank, and adds an offset along its heading and to its left. Each
/// offset is a linear function of what the player sees of the tank: its
/// speed and turn rate, the speed of the terrain under it and 1 and 2 tiles
/// ahead, and where the shooter stands. The weights come from
/// `Simulator/train-motion.py --fight-only --base line`, fitted by ridge
/// regression on the motion logs of 96 duels (`MotionLog`). On held-out
/// fights, the prediction was within a tank radius of the true position more
/// often than the arc of `AimingController.lead(from:target:velocity:turnRate:)`
/// up to 0.6 seconds ahead, for example 79.7% against 73.5% after 0.4 seconds.
enum MotionModel {
    /// The times in ticks for which the model has weights.
    static let horizons: [Float] = [10.0000, 20.0000, 30.0000, 40.0000, 50.0000, 60.0000]
    /// The weights for each horizon: the offset along the heading, then the
    /// offset to the left, each with one weight for each feature of
    /// `features(...)`.
    static let weights: [[[Float]]] = [
        [[0.0132, -0.0924, -0.0068, -0.0270, 0.0568, 0.0121, -0.0235, -0.0463, -0.0110, -0.0029, -0.0813, 0.0132, -0.0050, 0.0101, -0.0365, -0.0042, 0.0583],
         [0.0046, -0.0024, -0.0015, 0.0385, 0.0009, -0.0012, -0.0110, 0.0020, 0.0007, 0.0123, -0.0049, 0.0046, 0.0005, -0.0100, -0.0142, 0.0231, -0.0416]],
        [[0.0325, -0.2539, -0.0192, -0.0520, 0.1411, 0.0431, -0.0688, -0.1484, -0.0341, -0.0073, -0.1954, 0.0325, 0.0175, 0.0018, -0.1136, 0.0114, 0.1280],
         [0.0139, -0.0050, 0.0163, 0.1216, 0.0065, -0.0090, -0.0323, -0.0058, 0.0022, 0.0332, -0.0124, 0.0139, -0.0057, -0.0226, -0.0178, 0.0518, -0.1115]],
        [[0.0578, -0.4972, -0.0468, -0.0477, 0.2257, 0.0979, -0.1199, -0.2751, -0.0683, -0.0118, -0.3394, 0.0578, 0.0485, -0.0062, -0.1072, -0.0184, 0.1957],
         [0.0256, -0.0073, 0.0446, 0.2005, 0.0204, -0.0213, -0.0646, -0.0280, 0.0035, 0.0565, -0.0188, 0.0256, -0.0174, -0.0337, 0.0035, 0.0686, -0.1931]],
        [[0.0912, -0.8053, -0.0792, -0.0319, 0.3098, 0.1367, -0.1631, -0.4199, -0.1103, -0.0154, -0.4969, 0.0912, 0.0663, -0.0055, -0.0376, -0.0700, 0.2624],
         [0.0372, -0.0116, 0.0800, 0.2554, 0.0365, -0.0310, -0.1032, -0.0569, 0.0049, 0.0766, -0.0229, 0.0372, -0.0307, -0.0433, 0.0480, 0.0771, -0.2724]],
        [[0.1355, -1.1766, -0.1093, -0.0131, 0.3815, 0.1599, -0.1989, -0.5650, -0.1589, -0.0185, -0.6567, 0.1355, 0.0751, -0.0105, 0.0436, -0.0950, 0.3200],
         [0.0510, -0.0235, 0.1083, 0.2881, 0.0514, -0.0379, -0.1434, -0.0872, 0.0063, 0.0918, -0.0272, 0.0510, -0.0482, -0.0524, 0.1067, 0.0870, -0.3319]],
        [[0.1903, -1.5908, -0.1333, -0.0052, 0.4376, 0.1655, -0.2353, -0.7045, -0.2113, -0.0227, -0.8119, 0.1903, 0.0688, -0.0205, 0.1298, -0.0999, 0.3697],
         [0.0676, -0.0416, 0.1401, 0.2951, 0.0651, -0.0471, -0.1853, -0.1211, 0.0070, 0.1018, -0.0280, 0.0676, -0.0658, -0.0672, 0.1670, 0.1168, -0.3791]],
    ]

    /// Returns the features of an enemy tank at `position` with `velocity`
    /// and `turnRate`, for a shooter at `shooter`. `terrainSpeed` gives the
    /// top speed of a tank on a tile.
    static func features(position: Vec2f, velocity: Vec2f, turnRate: Float, shooter: Vec2f,
                         terrainSpeed: (TilePos) -> Float) -> (values: [Float], forward: Vec2f, left: Vec2f) {
        let rawSpeed = sqrtf(velocity.x * velocity.x + velocity.y * velocity.y)
        let speed = rawSpeed / kRoadMaxSpeed
        let toShooter = Vec2f(x: shooter.x - position.x, y: shooter.y - position.y)
        let dist = max(sqrtf(toShooter.x * toShooter.x + toShooter.y * toShooter.y), 1e-3)
        let moving = rawSpeed > 0.05
        let forward = moving ? Vec2f(x: velocity.x / rawSpeed, y: velocity.y / rawSpeed)
            : Vec2f(x: toShooter.x / dist, y: toShooter.y / dist)
        let left = Vec2f(x: forward.y, y: -forward.x)
        let direction = moving ? forward : Vec2f(x: 0, y: 0)
        func terrain(ahead tiles: Float) -> Float {
            terrainSpeed(tilePosFromVec2f(Vec2f(x: position.x + direction.x * tiles,
                                                y: position.y + direction.y * tiles))) / kRoadMaxSpeed
        }
        let s0 = terrain(ahead: 0), s1 = terrain(ahead: 1), s2 = terrain(ahead: 2)
        let w = turnRate / 4
        let stop1: Float = s1 <= 0 ? 1 : 0, stop2: Float = s2 <= 0 ? 1 : 0
        let towards = (toShooter.x * forward.x + toShooter.y * forward.y) / dist
        let across = (toShooter.x * left.x + toShooter.y * left.y) / dist
        let values: [Float] = [1, speed, w, w * speed, s0, s1, s2, max(0, s0 - min(s1, s2)), towards, across,
                               max(0, 1 - dist / 10), 1, stop1, stop2, speed * stop1, speed * stop2, w * speed * speed]
        return (values, forward, left)
    }

    /// Returns the predicted position after `seconds`, for the features of
    /// `features(...)`. Between two horizons the offset is in a straight line,
    /// it is 0 at time 0, and it stays at the offset of the last horizon after it.
    static func position(after seconds: Float, from position: Vec2f, velocity: Vec2f,
                         features: (values: [Float], forward: Vec2f, left: Vec2f)) -> Vec2f {
        let ticks = seconds * Float(kTicksPerSec)
        func offset(_ k: Int) -> (Float, Float) {
            let w = weights[k]
            var along: Float = 0, left: Float = 0
            for i in 0..<features.values.count {
                along += w[0][i] * features.values[i]
                left += w[1][i] * features.values[i]
            }
            return (along, left)
        }
        var along: Float = 0, left: Float = 0
        if ticks <= horizons[0] {
            let (a, l) = offset(0)
            let t = max(0, ticks) / horizons[0]
            along = a * t
            left = l * t
        } else if ticks >= horizons[horizons.count - 1] {
            (along, left) = offset(horizons.count - 1)
        } else {
            for k in 0..<(horizons.count - 1) where ticks <= horizons[k + 1] {
                let (a0, l0) = offset(k), (a1, l1) = offset(k + 1)
                let t = (ticks - horizons[k]) / (horizons[k + 1] - horizons[k])
                along = a0 + (a1 - a0) * t
                left = l0 + (l1 - l0) * t
                break
            }
        }
        return Vec2f(x: position.x + velocity.x * seconds + along * features.forward.x + left * features.left.x,
                     y: position.y + velocity.y * seconds + along * features.forward.y + left * features.left.y)
    }
}
