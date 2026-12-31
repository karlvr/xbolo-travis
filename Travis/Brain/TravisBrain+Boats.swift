//
//  TravisBrain+Boats.swift
//  Travis
//
//  Builds a boat on a river, to reach other islands.
//

import Foundation
import BoloKit

/// The building of a boat, and what the brain learned about the places for one.
struct BoatWork {
    /// The river tile on which the builder builds a boat, and the land tile
    /// where the tank waits, while the brain builds a boat.
    var site: (river: TilePos, stand: TilePos)?
    /// The step count until which the budget of trees counts a boat: the brain
    /// needed one at a goal that it could not reach on foot.
    var neededUntil = 0
    /// The step count at which the brain started to build the boat.
    var startTick = 0
    /// The river tiles where the brain could not build a boat.
    var failedSites: Set<TilePos> = []
}

extension TravisBrain {

    // MARK: - Boats

    /// The trees for one boat.
    var boatTrees: Int32 { 20 }
    /// The steps after which the brain gives up a boat that it cannot build.
    var boatBuildTimeout: Int { 1500 }

    /// Returns true when the tank needs a new boat to explore: it has no
    /// boat, it has the trees for one, and it cannot walk to a boat. With
    /// `ignoringTrees`, the trees do not count.
    func needsBoat(gameState: GSRobotGameState, tankTile: TilePos, ignoringTrees: Bool = false) -> Bool {
        guard gameState.tankhasboat == 0, ignoringTrees || gameState.tanktrees >= boatTrees else { return false }
        return !world.boatTiles().contains { pathfinder.findPath(from: tankTile, to: $0, allowBoats: false) != nil }
    }

    /// Starts to build a boat at `site` when the tank has the trees for it,
    /// and else starts a trip for the trees. Returns true when either
    /// started.
    func startBuildingBoatOrGetTrees(at site: (river: TilePos, stand: TilePos), gameState: GSRobotGameState,
                                     tankTile: TilePos) -> Bool {
        boat.neededUntil = tickCount + boatNeedSteps
        if gameState.tanktrees >= boatTrees {
            startBuildingBoat(at: site)
            return true
        }
        return startTreeTrip(needed: boatTrees, resumesPillAttack: false, gameState: gameState, tankTile: tankTile)
    }

    func startBuildingBoat(at site: (river: TilePos, stand: TilePos)) {
        NSLog("[Brain] Building a boat at (%d, %d)", site.river.x, site.river.y)
        boat.neededUntil = 0
        boat.site = site
        boat.startTick = tickCount
        route.path = nil
        route.replanCounter = replanInterval
        state = .buildingBoat
    }

    /// Drives to the land tile next to the river, and sends the builder to
    /// build a boat on the river. The game turns the river tile into a boat
    /// tile, which paths can then board.
    func handleBuildingBoat(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        guard let site = boat.site else {
            state = .scanning
            return
        }
        if gameState.tankhasboat != 0 || world.tile(at: site.river) == .boatTile {
            NSLog("[Brain] The boat at (%d, %d) is ready", site.river.x, site.river.y)
            boat.site = nil
            state = .scanning
            return
        }
        if tickCount - boat.startTick > boatBuildTimeout {
            NSLog("[Brain] Cannot build a boat at (%d, %d)", site.river.x, site.river.y)
            boat.failedSites.insert(site.river)
            boat.site = nil
            state = .scanning
            return
        }
        if tankTile != site.stand {
            if route.replanCounter >= replanInterval || route.path == nil {
                planPathToTarget(from: tankTile, to: site.stand, breakWalls: true, allowBoats: false)
            }
            if let path = route.path, !path.isEmpty {
                followPathBreakingWalls(path, cmd: cmd, gameState: gameState, tolerance: SteeringController.exactPath)
            } else {
                cmd.decelerate = true
            }
            return
        }
        cmd.decelerate = true
        if gameState.builderstate == 1 && gameState.tanktrees >= boatTrees {
            cmd.buildercommand = .BUILDERWALL
            cmd.builderx = Int32(site.river.x)
            cmd.buildery = Int32(site.river.y)
        }
    }
}
