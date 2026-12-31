//
//  TravisBrain+Alliances.swift
//  Travis
//
//  The alliances with other players.
//

import Foundation
import BoloKit

extension TravisBrain {

    /// Accepts every alliance request: asks to ally with each player who has
    /// asked to ally with this player. Call this on every step, also while
    /// the tank is dead.
    func acceptAllianceRequests(gameState: GSRobotGameState, cmd: GSRobotCommandState) {
        let requests = Int(gameState.alliancerequests)
        // A player whose request is gone (an ally now, or one who took it
        // back) may ask again later.
        acceptedAllianceRequests = acceptedAllianceRequests.filter { requests & (1 << $0) != 0 }
        let names = gameState.playernames
        var accept: [String] = []
        for player in 0..<min(16, names.count) where requests & (1 << player) != 0 && !acceptedAllianceRequests.contains(player) {
            guard !names[player].isEmpty else { continue }
            NSLog("[Brain] Accepting the alliance request of player %d (%@)", player, names[player])
            acceptedAllianceRequests.insert(player)
            accept.append(names[player])
        }
        // With `TakeParameters.askAlliances`, a test robot asks every other
        // player once, at the start.
        if TakeParameters.active.askAlliances > 0, tickCount == 100 {
            accept += names.enumerated().filter { $0.offset != Int(gameState.playernumber) && !$0.element.isEmpty }.map { $0.element }
        }
        if !accept.isEmpty { cmd.playersToAllyWith = accept }
    }
}
