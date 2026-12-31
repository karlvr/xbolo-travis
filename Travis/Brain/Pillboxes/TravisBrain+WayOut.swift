//
//  TravisBrain+WayOut.swift
//  Travis
//
//  The hole in a wall behind a firing spot, for the way out of an attack.
//

import Foundation
import BoloKit

/// A wall that closes the way out of an attack, and the tile from which the tank
/// shoots it down.
struct WayOutWall: Equatable {
    let wall: TilePos
    /// The last tile before the wall, on the side of the firing spot.
    let stand: TilePos
}

extension WorldModel {

    /// The tiles behind a firing spot within which a wall closes the way out.
    private static let wayOutWallReach = 4

    /// Returns the wall that closes the way straight back from `spot`, away from
    /// `pill`, when a hole in it opens that way: the wall is one tile thick, and
    /// the two tiles behind it are fast land. The way back is north, south, east
    /// or west, whichever points away from `pill` the most. Returns nil when no
    /// wall closes the way, or when a hole would not open it.
    func wallOnWayOut(from spot: TilePos, awayFrom pill: TilePos) -> WayOutWall? {
        let dx = spot.x - pill.x, dy = spot.y - pill.y
        let step = abs(dx) > abs(dy) ? (x: dx.signum(), y: 0) : (x: 0, y: dy.signum())
        func tile(_ n: Int) -> TilePos { TilePos(x: spot.x + step.x * n, y: spot.y + step.y * n) }
        guard let n = (1...Self.wayOutWallReach).first(where: { isWall(at: tile($0)) }) else { return nil }
        let isOpen = [n + 1, n + 2].allSatisfy { !isWaterTile(at: tile($0)) && tankSpeed(on: tile($0)) >= kGrassMaxSpeed }
        return isOpen ? WayOutWall(wall: tile(n), stand: tile(n - 1)) : nil
    }
}

extension TravisBrain {

    /// The shells that the tank keeps for the attack when it shoots a hole in a
    /// wall for its way out.
    private var wayOutShellReserve: Int32 { 25 }

    /// The tiles from its way in that the tank drives aside to open the wall.
    private var wayOutDetour: Int { 2 }

    /// The steps after which the tank gives up a hole for its way out: 10
    /// seconds.
    private var wayOutTimeout: Int { 500 }

    /// Shoots a hole in the wall behind the firing spot `spot`, and lays road on
    /// its rubble, while the tank passes the wall on its way in and `pill` cannot
    /// fire at it. Returns true while the tank works on the hole. An attack from
    /// behind walls needs no hole.
    func opensWayOut(from spot: TilePos, pill: PillInfo, attack: inout PillAttack, cmd: GSRobotCommandState) -> Bool {
        guard Parameters.sorties.opensWayOut, attack.take == nil,
              distance(gameState.tankposition, pill.pos.vec2f) > WorldModel.pillRange, isOutOfPillFire else { return false }
        if let wall = attack.wayOutWall ?? world.wallOnWayOut(from: spot, awayFrom: pill.pos) {
            guard tankTile.distance(to: wall.stand) <= wayOutDetour,
                  world.driveLineIsClear(from: gameState.tankposition, to: wall.stand) else { return false }
            let since = attack.wayOutStep ?? tickCount
            guard tickCount - since <= wayOutTimeout else { return false }
            if attack.wayOutWall == nil {
                NSLog("[Brain] Opening the wall at (%d, %d) for the way out from pillbox %d", wall.wall.x, wall.wall.y, pill.number)
                attack.wayOutWall = wall
                attack.wayOutStep = tickCount
            }
            return worksOnWayOut(wall, cmd: cmd)
        }
        return false
    }

    /// Shoots `hole.wall` down, and then has the builder lay road on it. Returns
    /// false when the hole is ready, or when the tank cannot go on with it.
    private func worksOnWayOut(_ hole: WayOutWall, cmd: GSRobotCommandState) -> Bool {
        if world.isWall(at: hole.wall) {
            guard stocks.shells > wayOutShellReserve else { return false }
            if tankTile != hole.stand || distance(gameState.tankposition, hole.stand.vec2f) > 0.35 {
                applySteeringToCmd(steering.steerToward(target: hole.stand.vec2f, gameState: gameState, stopAtTarget: true), cmd: cmd)
            } else {
                shoot(wall: hole.wall, cmd: cmd)
            }
            return true
        }
        guard world.isSlowRoadSite(hole.wall), !roadFails(at: hole.wall) else { return false }
        if gameState.builder == .outside {
            cmd.decelerate = true
            return true
        }
        guard gameState.builder == .inTank, cmd.buildercommand == .BUILDERNILL, builderJob == nil, hasTrees(2, for: .laneRoad),
              world.builderCanWalk(from: gameState.tankposition, to: hole.wall) else { return false }
        builderJob = .road(tile: hole.wall, before: world.tile(at: hole.wall))
        cmd.sendBuilder(.BUILDERROAD, to: hole.wall)
        cmd.decelerate = true
        return true
    }
}
