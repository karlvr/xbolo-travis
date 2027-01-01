//
//  HiddenTanks.swift
//  Travis
//
//  Works out where enemy tanks hide in forest.
//

import Foundation

/// The enemy tanks that forest hides. The player does not see such a tank, but
/// sees its builder, which leaves the tank and goes back into it at the place of
/// the tank.
struct HiddenTanks {
    /// The ticks for which a tank counts as still there: 10 seconds.
    private static let memory = 500
    /// The distance in tiles within which the player would see the tank, in
    /// forest too.
    private static let sightDistance: Float = 2

    /// A place where a tank hides, and the tick at which its builder showed it.
    private struct Place {
        let position: Vec2f
        let tick: Int
    }
    /// The places, by player.
    private var places: [Int: Place] = [:]
    /// The builders that walked in sight on the last update, by player.
    private var walking: [Int: Vec2f] = [:]

    /// Updates the places. Returns the hidden tanks.
    /// - Parameter visible: The players whose tank is in sight.
    /// - Parameter tank: The position of the own tank.
    /// - Parameter isForest: Returns true when the tile of a point is forest.
    /// - Parameter isInView: Returns true when the player would see a builder at a
    ///   point, so that it can only come from a tank there.
    mutating func update(builders: [EnemyBuilder], visible: Set<Int>, tank: Vec2f, isForest: (Vec2f) -> Bool,
                         isInView: (Vec2f) -> Bool, at tick: Int) -> [EnemyTank] {
        let now = Dictionary(builders.filter { !$0.isParachute }.map { ($0.player, $0.position) }, uniquingKeysWith: { $1 })
        let came = now.filter { walking[$0.key] == nil }
        let went = walking.filter { now[$0.key] == nil }
        for (player, place) in came.merging(went, uniquingKeysWith: { $1 }) where isForest(place) && isInView(place) {
            places[player] = Place(position: place, tick: tick)
        }
        walking = now
        places = places.filter { player, place in
            !visible.contains(player) && tick - place.tick <= Self.memory && isForest(place.position)
                && distance(place.position, tank) > Self.sightDistance
        }
        return places.map {
            EnemyTank(player: $0.key, position: $0.value.position, velocity: Vec2f(x: 0, y: 0), turnRate: 0, isHidden: true)
        }
    }

    /// Forgets the place of the tank of `player`. Use this when its builder went
    /// out of sight because it died.
    mutating func forget(_ player: Int) {
        places[player] = nil
    }
}
