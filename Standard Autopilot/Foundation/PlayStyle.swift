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
    /// fort, refuels at the bases that its pillboxes cover, and sends its
    /// builder for trees whenever no enemy tank is in sight.
    case fortifier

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

    /// The tiles of drive that each friendly pillbox that covers a base saves
    /// in the choice of a base to refuel at, for at most two pillboxes.
    var coveredRefuelBonusTiles: Float { self == .fortifier ? 15 : 0 }

    /// True when the brain gets trees for its stock in a game with opponents
    /// while no enemy tank is in sight.
    var getsTreesNearOpponents: Bool { self == .fortifier }
}
