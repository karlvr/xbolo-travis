//
//  BrainState.swift
//  Travis
//
//  The states of the brain, each with the data of its work.
//

import Foundation

/// What the tank does now. Each state carries the data of its work, so a state
/// always has what it needs, and the data goes away with the state.
///
/// Compare `kind` to find out which state it is, and match the case to get the
/// data. To change the data, set the state again: this does not count as a
/// change of state.
indirect enum BrainState {
    /// Looking for a goal.
    case scanning
    /// Driving toward a base to take it.
    case navigatingToBase(BaseInfo)
    /// Shooting at a hostile base.
    case attackingBase(BaseInfo)
    /// Driving to a friendly base, or nil while the brain knows none.
    case retreatingToRefuel(to: BaseInfo?)
    /// Standing on a friendly base to restock.
    case refueling(at: BaseInfo)
    /// Driving to a place to see the map there, or nil before the brain picks one.
    case exploring(ExplorePlace?)
    /// Leaving the range of hostile pillboxes, or a line of fire.
    case escaping(to: TilePos)
    /// Shooting a pillbox to armour 0, and then picking it up.
    case attackingPill(PillAttack)
    /// Shooting the tank of an enemy player.
    case fightingTank(player: Int)
    /// Building a boat on a river, to reach other islands.
    case buildingBoat(BoatSite)
    /// Shooting a friendly pillbox so that it fires fast at an enemy tank.
    case angeringPill(number: Int, startTick: Int)
    /// Driving to the builder, which cannot walk back to the tank.
    case fetchingBuilder
    /// Working at the landing tile of a builder, or at the cover near a
    /// friendly pillbox.
    case landingWork(LandingWork)
    /// Driving near a damaged friendly pillbox, so that the builder repairs it.
    case repairingPill(number: Int, startTick: Int)
    /// Driving near a spike tile, so that the builder puts a pillbox there.
    case spiking(SpikePlan)
    /// Driving to forest and sending the builder for trees.
    case gettingTrees(TreeTrip)
    /// Driving to a base or a pillbox that an enemy threatens, and fighting
    /// from there.
    case defending(Defence)
    /// Standing and shooting an enemy builder that is out of its tank.
    case shootingBuilder(BuilderShot)

    /// The states without their data. The names go to the log and the trace.
    enum Kind {
        case scanning, navigatingToBase, attackingBase, retreatingToRefuel, refueling, exploring, escaping,
             attackingPill, fightingTank, buildingBoat, angeringPill, fetchingBuilder, landingWork, repairingPill,
             spiking, gettingTrees, defending, shootingBuilder
    }

    /// Which state this is, without its data.
    var kind: Kind {
        switch self {
        case .scanning: return .scanning
        case .navigatingToBase: return .navigatingToBase
        case .attackingBase: return .attackingBase
        case .retreatingToRefuel: return .retreatingToRefuel
        case .refueling: return .refueling
        case .exploring: return .exploring
        case .escaping: return .escaping
        case .attackingPill: return .attackingPill
        case .fightingTank: return .fightingTank
        case .buildingBoat: return .buildingBoat
        case .angeringPill: return .angeringPill
        case .fetchingBuilder: return .fetchingBuilder
        case .landingWork: return .landingWork
        case .repairingPill: return .repairingPill
        case .spiking: return .spiking
        case .gettingTrees: return .gettingTrees
        case .defending: return .defending
        case .shootingBuilder: return .shootingBuilder
        }
    }

    /// The base that the tank takes, or nil in other states.
    var targetBase: BaseInfo? {
        switch self {
        case .navigatingToBase(let base), .attackingBase(let base): return base
        default: return nil
        }
    }

    /// The base for the refuel, or nil in other states and while the brain
    /// knows none.
    var refuelBase: BaseInfo? {
        switch self {
        case .retreatingToRefuel(let base): return base
        case .refueling(let base): return base
        default: return nil
        }
    }

    /// The place that the tank explores, or nil in other states and before the
    /// brain picks one.
    var explorePlace: ExplorePlace? {
        if case .exploring(let place) = self { return place }
        return nil
    }

    /// The attack on a pillbox, or nil in other states.
    var pillAttack: PillAttack? {
        if case .attackingPill(let attack) = self { return attack }
        return nil
    }

    /// True when the tank attacks a pillbox and is under its fire.
    var isUnderPillFire: Bool { pillAttack?.underFire ?? false }

    /// The number of the player whose tank the tank fights, or nil in other
    /// states.
    var opponent: Int? {
        if case .fightingTank(let player) = self { return player }
        return nil
    }

    /// The work at a landing tile, or nil in other states.
    var landingWork: LandingWork? {
        if case .landingWork(let work) = self { return work }
        return nil
    }
}
