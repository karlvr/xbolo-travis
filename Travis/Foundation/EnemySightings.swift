//
//  EnemySightings.swift
//  Travis
//
//  Remembers where the player last saw each enemy tank.
//

import Foundation

/// Remembers where and when the player last saw each enemy tank. A player sees
/// only the tanks near its own tank, so an enemy that went out of sight is
/// probably still near the place where it was seen.
///
/// Call `update` once for each game state. Use `wasSeen(near:)` to keep away from
/// places where an enemy tank can soon interfere.
struct EnemySightings {
    private struct Sighting {
        let position: Vec2f
        let step: Int
    }

    /// The last sighting of each enemy tank, by player.
    private var last: [Int: Sighting] = [:]

    /// Records the enemy tanks that the player sees at the step `step`.
    mutating func update(enemies: [EnemyTank], step: Int) {
        for enemy in enemies {
            last[enemy.player] = Sighting(position: enemy.position, step: step)
        }
    }

    /// Returns true when an enemy tank was seen within `reach` tiles of `tile` in
    /// the last `steps` steps before `step`.
    func wasSeen(near tile: TilePos, within reach: Float, inLast steps: Int, at step: Int) -> Bool {
        last.values.contains { step - $0.step <= steps && distance($0.position, tile.vec2f) <= reach }
    }
}
