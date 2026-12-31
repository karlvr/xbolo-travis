//
//  TravisBrain+Thief.swift
//  Travis
//
//  The play style that steals pillboxes, for test opponents.
//

import Foundation
import BoloKit

extension TravisBrain {

    /// Looks for the next goal of a brain that steals pillboxes: a pillbox with
    /// `weak` armour or less, then a few neutral bases to refuel on. Without
    /// a goal, the tank waits on a base.
    func handleThiefScanning(weak: Int, cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        if let pill = nearDeadPill(tankTile: tankTile)
            ?? pickTargetPill(tankTile: tankTile, gameState: gameState, includeLive: true, relaxed: true,
                              where: { Int($0.armorLevel) <= weak }) {
            NSLog("[Brain] Stealing pillbox %d with %d armour", pill.number, pill.armorLevel)
            startPillAttack(pill)
        } else if world.friendlyBases.count < PlayStyle.current.thiefBases,
                  let target = pickTargetBase(tankTile: tankTile), target.ownership == .neutral {
            baseAttack.target = target
            planPathToTarget(from: tankTile, to: target.pos, breakWalls: true)
            state = .navigatingToBase
        } else if let lurk = lurkingTile(tankTile: tankTile) {
            if lurk == tankTile {
                cmd.decelerate = true
            } else {
                escapeTarget = lurk
                planPathToTarget(from: tankTile, to: lurk)
                state = .escaping
            }
        } else if world.friendlyBases.isEmpty, hasUnseenTargetsToFind {
            transitionToExploring(tankTile: tankTile)
        } else {
            park(cmd: cmd, gameState: gameState, tankTile: tankTile)
        }
    }

    /// Returns the tile out of range on the way to the nearest pillbox that
    /// another tank damaged, where the tank waits for it to get weak, or nil
    /// when no hostile pillbox is damaged. It is `tankTile` when the tank is
    /// there.
    func lurkingTile(tankTile: TilePos) -> TilePos? {
        /// Out of the range of the pillbox, with room for the tank to stop.
        let lurkDistance: Float = 12
        let fullArmour = 15
        let damaged = world.pills.filter { $0.ownership == .hostile && $0.armorLevel < fullArmour }
        guard let pill = damaged.min(by: { $0.pos.floatDistance(to: tankTile) < $1.pos.floatDistance(to: tankTile) }),
              let path = pathfinder.findPath(from: tankTile, to: pill.pos, breakWalls: true) else { return nil }
        return path.waypoints.first { $0.floatDistance(to: pill.pos) <= lurkDistance } ?? tankTile
    }
}
