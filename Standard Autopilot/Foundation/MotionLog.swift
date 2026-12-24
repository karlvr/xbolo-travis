//
//  MotionLog.swift
//  Standard Autopilot
//
//  Writes the motion of the enemy tanks in sight for the training of a
//  motion model.
//

import Foundation

/// Writes one JSON line for each tick on which the player sees an enemy tank:
/// the own tank, and the position, the measured velocity and turn rate of each
/// enemy tank in sight, with the speed of the terrain under it and ahead of
/// it. A training tool reads the later positions of each tank from the later
/// lines, and learns where a tank goes from what the player saw of it before.
///
/// Only a tuning build (the compilation condition `FIGHT_TUNING`) writes the
/// log, to the file that the environment variable `XBMOTIONLOG` names. In
/// other builds, and without the variable, `shared` is nil.
final class MotionLog {
    /// The log of this process, or nil when it writes none.
    static let shared: MotionLog? = LineLog(environment: "XBMOTIONLOG").map(MotionLog.init)

    private let file: LineLog

    private init(file: LineLog) {
        self.file = file
    }

    /// Writes the line of one tick. `fighting` is the player that the tank
    /// fights, or nil.
    func record(tick: Int32, gameState: GSRobotGameState, world: WorldModel, fighting: Int?) {
        let enemies = world.enemyTanks
        guard !enemies.isEmpty else { return }
        var entries: [String] = []
        for enemy in enemies {
            let speed = sqrtf(enemy.velocity.x * enemy.velocity.x + enemy.velocity.y * enemy.velocity.y)
            let direction = speed > 0.05 ? Vec2f(x: enemy.velocity.x / speed, y: enemy.velocity.y / speed) : Vec2f(x: 0, y: 0)
            func terrain(ahead tiles: Float) -> Float {
                let point = Vec2f(x: enemy.position.x + direction.x * tiles, y: enemy.position.y + direction.y * tiles)
                return world.tankSpeed(on: tilePosFromVec2f(point))
            }
            entries.append(String(format: "{\"n\":%d,\"x\":%.3f,\"y\":%.3f,\"vx\":%.3f,\"vy\":%.3f,\"w\":%.3f,"
                                  + "\"s0\":%.3f,\"s1\":%.3f,\"s2\":%.3f,\"f\":%d}",
                                  enemy.player, enemy.position.x, enemy.position.y, enemy.velocity.x, enemy.velocity.y,
                                  enemy.turnRate, terrain(ahead: 0), terrain(ahead: 1), terrain(ahead: 2),
                                  fighting == enemy.player ? 1 : 0))
        }
        let position = gameState.tankposition
        file.append(String(format: "{\"t\":%d,\"x\":%.3f,\"y\":%.3f,\"a\":%.3f,\"v\":%.3f,\"e\":[%@]}\n",
                           tick, position.x, position.y, gameState.tankangle, gameState.tankspeed,
                           entries.joined(separator: ",")))
    }
}
