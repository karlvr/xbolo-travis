//
//  BuilderDeaths.swift
//  Travis
//
//  Keeps track of the players whose builder is dead.
//

import Foundation
import BoloKit

/// The players that have no builder at the moment. Such a player cannot repair,
/// build or place a pillbox until the new builder has come down by parachute and
/// walked back. A builder is dead when it comes down by parachute, when it goes
/// out of sight in plain view away from its tank, or when a message of the game
/// says so.
struct BuilderDeaths {
    /// The ticks after a death for which a player counts as without a builder,
    /// when no one sees the new builder earlier: 100 seconds. A parachute takes
    /// about 2.7 seconds for each tile from a random start point.
    static let absence = 5000

    /// The least distance in tiles from its tank at which a builder that goes out
    /// of sight is dead. Nearer, it went back into the tank.
    private static let tankDistance: Float = 1.5

    /// The end of the message of the game about the death of a builder. The name
    /// of the player comes before it.
    private static let deathMessage = " just lost their builder"

    /// The tick of the last death of a builder, by player.
    private var deaths: [Int: Int] = [:]
    /// The places of the builders that walked in sight on the last update, by
    /// player.
    private var walking: [Int: Vec2f] = [:]

    /// Returns true when the builder of `player` died lately and is not back.
    func isBuilderless(_ player: Int, at tick: Int) -> Bool {
        deaths[player].map { tick - $0 <= Self.absence } ?? false
    }

    /// Updates the watch. Returns the players whose builder died since the last
    /// update.
    /// - Parameter builders: The enemy builders in sight.
    /// - Parameter tanks: The enemy tanks in sight.
    /// - Parameter isInView: Returns true when the player would see a builder at
    ///   the point.
    mutating func update(builders: [EnemyBuilder], tanks: [EnemyTank], isInView: (Vec2f) -> Bool, at tick: Int) -> [Int] {
        var died: [Int] = []
        for (player, place) in walking where !builders.contains(where: { $0.player == player }) {
            guard isInView(place), let tank = tanks.first(where: { $0.player == player }),
                  distance(place, tank.position) > Self.tankDistance else { continue }
            died.append(player)
        }
        for builder in builders {
            if !builder.isParachute {
                deaths[builder.player] = nil
            } else if !isBuilderless(builder.player, at: tick) {
                died.append(builder.player)
            }
        }
        for player in died { deaths[player] = tick }
        walking = Dictionary(builders.filter { !$0.isParachute }.map { ($0.player, $0.position) }, uniquingKeysWith: { $1 })
        return died
    }

    /// Notes the deaths in the `messages` of the game. Returns their players.
    /// - Parameter names: The names of the players, in the order of their numbers.
    mutating func note(messages: [String], names: [String], at tick: Int) -> [Int] {
        var died: [Int] = []
        for message in messages where message.hasSuffix(Self.deathMessage) {
            let name = message.dropLast(Self.deathMessage.count)
            died += names.indices.filter { !names[$0].isEmpty && names[$0] == name }
        }
        for player in died { deaths[player] = tick }
        return died
    }
}
