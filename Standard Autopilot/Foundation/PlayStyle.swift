//
//  PlayStyle.swift
//  Standard Autopilot
//
//  A style of play that changes the priorities of the brain, so that tests
//  can play the robot against opponents that play in other ways.
//

import Foundation

/// A style of play for the brain.
///
/// The standard style is the robot as it ships. Other styles change a few
/// priorities, so that a test can play the standard robot against an
/// opponent that plays more like a person. Read the style of the process
/// with `PlayStyle.current`.
enum PlayStyle: String {
    /// The robot as it ships.
    case standard
    /// Fortifies its bases as a careful person does. The brain always builds
    /// forts against opponents, takes pillboxes from further away for its
    /// fort, and sends its builder for trees whenever no enemy tank is in
    /// sight.
    case fortifier
    /// Steals pillboxes. The brain takes a few neutral bases to refuel on,
    /// leaves hostile bases alone, and attacks only the pillboxes that
    /// another tank made weak.
    case thief
    /// Hunts enemy tanks. The brain starts a fight with an enemy tank that it
    /// sees from further away, and it follows the enemy further. It loses an
    /// enemy tank that it cannot see.
    case hunter

    /// The style of this process: the value of the environment variable
    /// `XBSTYLE`, or `standard` when it is not set or not known.
    static let current: PlayStyle = {
        guard let name = ProcessInfo.processInfo.environment["XBSTYLE"], !name.isEmpty else { return .standard }
        guard let style = PlayStyle(rawValue: name) else {
            NSLog("[Brain] Unknown play style %@, using the standard style", name)
            return .standard
        }
        NSLog("[Brain] Play style: %@", name)
        return style
    }()

    /// True when the brain builds forts in every game with opponents.
    var alwaysBuildsForts: Bool { self == .fortifier }

    /// The distance from the fort base within which the brain takes live
    /// pillboxes for the fort.
    var fortPillReach: Float { self == .fortifier ? 25 : 12 }

    /// The most armour of the pillboxes that the brain attacks, when it leaves
    /// the stronger ones to other tanks, or nil when it attacks all.
    var stolenPillArmour: Int? { self == .thief ? 7 : nil }

    /// The number of bases that a brain which steals pillboxes takes.
    var thiefBases: Int { 3 }

    /// The distance within which the brain starts a fight with an enemy tank.
    var fightEngageDistance: Float { self == .hunter ? 20 : 6.5 }

    /// The distance beyond which the brain stops a fight.
    var fightDisengageDistance: Float { self == .hunter ? 24 : 9 }

    /// True when the brain gets trees for its stock in a game with opponents
    /// while no enemy tank is in sight.
    var getsTreesNearOpponents: Bool { self == .fortifier }
}
