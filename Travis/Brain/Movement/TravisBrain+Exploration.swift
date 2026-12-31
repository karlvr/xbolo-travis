//
//  TravisBrain+Exploration.swift
//  Travis
//
//  Explores the map to find the bases and pillboxes that the player has not
//  seen, and visits parts of the map that the player has not seen for a long
//  time.
//

import Foundation
import BoloKit

/// A coarse grid position, for the places that the tank could not reach.
struct ChunkPos: Hashable {
    let cx: Int
    let cy: Int
}

/// The exploration of the map: the place that the tank drives to now, and what
/// the brain remembers of the places that it saw or could not reach.
struct Exploration {
    /// When the tank saw each part of the map, and the chunks where it could
    /// not reach a place to explore.
    var memory = ExplorationMemory()
    var target: TilePos?
    /// True when the explore target is a place that the tank has not seen for
    /// a long time, and not a place with unknown tiles.
    var isRevisit = false
    var failCount = 0
    /// True when a round of exploration with a boat found no place left to
    /// reach. Then the brain stops its search for the unseen bases and
    /// pillboxes, until the tank can reach more of the map.
    var reachableMapSeen = false
    /// True when exploration may take a boat: after a round of exploration
    /// on foot found nothing more to explore, for other islands. Without
    /// this, a tank that boards a boat explores the open sea along the coast.
    var byBoat = false
    /// The place of the last revisit that the brain logged.
    var lastLoggedRevisit: TilePos?
}

extension TravisBrain {

    /// The size of the chunks of the exploration memory, in tiles.
    var chunkSize: Int { 16 }
    /// The failed searches for a path after which the brain gives up a place to
    /// explore.
    var maxExploreFailures: Int { 3 }

    // MARK: - Exploration

    /// The fewest unknown tiles that a place to explore must show.
    var minExploreGain: Int { 40 }
    /// The distance that the tank sees, in tiles, in each direction: the game
    /// shows a square of 29 × 29 tiles around the tank.
    var viewRadius: Int { 14 }
    /// The distance between the places that the brain considers.
    var explorePlaceSpacing: Int { 8 }

    /// The ticks after which a part of the map that the tank has not seen is
    /// old enough to visit again: 5 minutes.
    var revisitAgeTicks: Int { 15000 }
    /// The distance from the tank within which a place is not worth a drive
    /// to revisit.
    var revisitMinDistance: Float { 12 }

    /// Returns the chunk of `pos`. The brain notes chunks where it could not
    /// reach a place to explore.
    func chunkFor(_ pos: TilePos) -> ChunkPos {
        return ChunkPos(cx: pos.x / chunkSize, cy: pos.y / chunkSize)
    }

    func transitionToExploring(tankTile: TilePos) {
        state = .exploring
        exploration.target = nil
        exploration.isRevisit = false
        exploration.failCount = 0
        route.path = nil
    }

    /// True when the brain has a reason to explore for the targets that the
    /// player has not seen: the game lists bases or pillboxes with no position
    /// yet, and no round of exploration with a boat has found the reachable
    /// map explored.
    var hasUnseenTargetsToFind: Bool {
        return world.unseenTargets > 0 && !exploration.reachableMapSeen
    }

    /// Returns true when the tank may go and look at a part of the map that
    /// it has not seen for a long time. This needs opponents, because only
    /// they change the map, and a map that the first round of exploration has
    /// finished. The tank first refuels when it has a base for it.
    func mayRevisit(tankTile: TilePos) -> Bool {
        guard world.hasOpponents, exploration.reachableMapSeen || world.unseenTargets == 0 else { return false }
        guard stocks.armour >= Int32(pillAttackMinArmour) || world.nearestSafeFriendlyBase(to: tankTile) == nil else {
            return false
        }
        return pickRevisitTarget(tankTile: tankTile) != nil
    }

    /// Returns the place that the tank saw longest ago, at least
    /// `revisitAgeTicks`, for its distance, or nil when there is none. The
    /// place must be land that the tank can drive to, or water when it has a
    /// boat, and no hostile pillbox may cover it. A place whose chunk the tank
    /// could not reach lately does not count.
    func pickRevisitTarget(tankTile: TilePos) -> TilePos? {
        var best: TilePos?
        var bestScore: Float = 0
        let spacing = ExplorationMemory.placeSpacing
        for y in stride(from: spacing / 2, to: kWorldHeight, by: spacing) {
            for x in stride(from: spacing / 2, to: kWorldWidth, by: spacing) {
                let place = TilePos(x: x, y: y)
                guard let age = exploration.memory.ticksSinceSeen(place, at: tickCount), age >= revisitAgeTicks else { continue }
                let distance = place.floatDistance(to: tankTile)
                guard distance >= revisitMinDistance, !exploration.memory.hasFailed(chunkFor(place), at: tickCount),
                      world.tile(at: place) != .unknownTile, world.pillsThreatening(place).isEmpty else { continue }
                let byWater = world.isWaterTile(at: place) && world.hasBoat
                let onLand = !world.isWaterTile(at: place) && world.movementCost(at: place, inBoat: false) != nil
                guard byWater || onLand else { continue }
                let score = Float(age) / (distance + 20)
                if score > bestScore {
                    best = place
                    bestScore = score
                }
            }
        }
        return best
    }

    /// Returns the place to explore that shows the most unknown tiles for
    /// its distance from the tank, or nil when no place shows enough. The
    /// places are on a grid. A place from which the tank sees no known land
    /// counts less, because it is likely open sea. A place on water counts
    /// only when the tank may take a boat.
    func pickExploreTarget(tankTile: TilePos) -> TilePos? {
        let counter = world.unknownTileCounter()
        var best: TilePos?
        var bestScore: Float = 0
        let half = explorePlaceSpacing / 2
        for y in stride(from: half, to: kWorldHeight, by: explorePlaceSpacing) {
            for x in stride(from: half, to: kWorldWidth, by: explorePlaceSpacing) {
                let place = TilePos(x: x, y: y)
                guard !exploration.memory.hasFailed(chunkFor(place), at: tickCount) else { continue }
                let gain = counter.unknown(around: place, radius: viewRadius)
                guard gain >= minExploreGain else { continue }
                if world.tile(at: place) != .unknownTile {
                    let byWater = world.isWaterTile(at: place) && (exploration.byBoat || world.hasBoat)
                    let onLand = !world.isWaterTile(at: place) && world.movementCost(at: place, inBoat: false) != nil
                    guard byWater || onLand else { continue }
                }
                var score = Float(gain) / (place.floatDistance(to: tankTile) + 10)
                if counter.knownLand(around: place, radius: viewRadius + 2) == 0 {
                    score *= 0.3
                }
                if score > bestScore {
                    best = place
                    bestScore = score
                }
            }
        }
        return best
    }

    /// Returns true when the tank no longer needs to go to `target`. A place
    /// that the tank explores for unknown tiles is done when it shows few of
    /// them now. A place that the tank revisits is done when it is in view.
    func exploreTargetIsDone(_ target: TilePos) -> Bool {
        if exploration.isRevisit {
            return (exploration.memory.ticksSinceSeen(target, at: tickCount) ?? Int.max) < Route.planInterval
        }
        return world.unknownTileCounter().unknown(around: target, radius: viewRadius) < minExploreGain
    }

    func handleExploring(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        if needsShellsFirst(tankTile: tankTile) {
            NSLog("[Brain] Out of shells — refuelling before exploring")
            exploration.target = nil
            state = .scanning
            return
        }
        // Check if a base target has appeared while exploring
        if let target = pickTargetBase(tankTile: tankTile) {
            baseAttack.target = target
            planPathToTarget(from: tankTile, to: target.pos, breakWalls: true)
            state = .navigatingToBase
            return
        }

        // Check if we can already see the explore target chunk (no need to walk right up to it)
        if let target = exploration.target {
            if exploreTargetIsDone(target) {
                // We can see it from here — pick a new target
                exploration.target = nil
                exploration.failCount = 0
            }
        }

        if exploration.target == nil {
            if hasUnseenTargetsToFind, let target = pickExploreTarget(tankTile: tankTile) {
                exploration.target = target
                exploration.isRevisit = false
                exploration.failCount = 0
                NSLog("[Brain] Explore target: (%d, %d)", target.x, target.y)
                if !planPathToTarget(from: tankTile, to: target, breakWalls: true, allowBoats: exploration.byBoat) {
                    // Can't reach this place — note its chunk and try another
                    exploration.memory.noteFailure(of: chunkFor(target), at: tickCount)
                    exploration.target = nil
                    return
                }
            } else if hasUnseenTargetsToFind {
                // Every place is explored or unreachable. A round on foot is
                // followed by a round with a boat, which may reach more. After
                // that round, the tank stops looking for unseen targets.
                if exploration.byBoat {
                    NSLog("[Brain] The reachable map has been seen — no more exploring for unseen targets")
                    exploration.reachableMapSeen = true
                } else {
                    NSLog("[Brain] Nothing more to explore on foot — exploring with a boat")
                    exploration.byBoat = true
                    exploration.memory.forgetFailures()
                }
                state = .scanning
                return
            } else if mayRevisit(tankTile: tankTile), let target = pickRevisitTarget(tankTile: tankTile) {
                exploration.target = target
                exploration.isRevisit = true
                exploration.failCount = 0
                // The brain chooses its goal again each second, so the same
                // revisit starts again and again: it logs only a new place.
                if exploration.lastLoggedRevisit != target {
                    NSLog("[Brain] Revisiting (%d, %d), not seen for %d seconds", target.x, target.y,
                          (exploration.memory.ticksSinceSeen(target, at: tickCount) ?? 0) / kTicksPerSec)
                    exploration.lastLoggedRevisit = target
                }
                if !planPathToTarget(from: tankTile, to: target, breakWalls: true, allowBoats: exploration.byBoat) {
                    exploration.memory.noteFailure(of: chunkFor(target), at: tickCount)
                    exploration.target = nil
                    exploration.isRevisit = false
                    return
                }
            } else {
                state = .scanning
                return
            }
        }

        // A visit to a place that the tank has not seen for a long time has
        // the lowest priority: the brain chooses its goal again each second.
        if exploration.isRevisit && route.planIsOld {
            exploration.target = nil
            exploration.isRevisit = false
            state = .scanning
            return
        }

        // Replan periodically
        if route.planIsOld, let target = exploration.target {
            // Also re-check for bases each replan
            if let base = pickTargetBase(tankTile: tankTile) {
                baseAttack.target = base
                planPathToTarget(from: tankTile, to: base.pos, breakWalls: true)
                state = .navigatingToBase
                return
            }
            if !planPathToTarget(from: tankTile, to: target, breakWalls: true, allowBoats: exploration.byBoat) {
                exploration.failCount += 1
            }
        }

        // Follow the path
        if let path = route.path, !path.isEmpty {
            followPathBreakingWalls(path, cmd: cmd, gameState: gameState, tolerance: SteeringController.travelTolerance)
        } else {
            // Can't reach explore target — wait for replan. exploreFailCount
            // is incremented in planPathToTarget when pathfinding fails.
            cmd.decelerate = true
            if exploration.failCount >= maxExploreFailures {
                // Mark this chunk as explored (even though we couldn't reach it)
                // so we don't keep trying
                if let target = exploration.target {
                    exploration.memory.noteFailure(of: chunkFor(target), at: tickCount)
                }
                exploration.target = nil
                exploration.isRevisit = false
                exploration.failCount = 0
            }
        }
    }
}
