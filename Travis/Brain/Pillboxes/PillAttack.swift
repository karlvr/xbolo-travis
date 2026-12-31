//
//  PillAttack.swift
//  Travis
//
//  The attack on a pillbox in progress, and what the brain learned in its attacks.
//

import Foundation
import BoloKit

/// An attack on one pillbox: the pillbox, the tile to shoot it from, and the
/// phase of the attack.
struct PillAttack {
    enum Phase {
        /// The tank waits out of range while the builder builds the walls of
        /// `take`.
        case buildingWalls(startTick: Int)
        /// The tank drives to `spot`.
        case approaching
        /// The tank stands in range and fires.
        case firing
        /// The tank stopped firing and stands still until hits push it out
        /// of the pillbox's range. This costs less armour than a turn away
        /// under fire.
        case ceasing(Cease)
        /// The tank waits out of range after a burst, until the pillbox is
        /// cool enough for the next burst.
        case cooling(startTick: Int)
    }
    /// The progress of the tank out of range after it stopped firing.
    struct Cease {
        /// The tick and the distance from the pillbox when the tank stopped.
        let startTick: Int32
        let startDistance: Float
        /// The tick of the last hit on the tank, and its armour after it.
        var lastHitTick: Int32
        var armour: Int32
        /// The side of the way out: +1 to the left of the line from the
        /// pillbox, -1 to the right, 0 before the brain picks one.
        var side: Float = 0
        /// The angle in degrees between the way out and the line from the
        /// pillbox to the tank.
        var dodgeAngle = Parameters.sorties.dodgeAngle
        /// The heading of the way out in radians, or nil before the brain
        /// picks one. The tank keeps it until something blocks it: a tank
        /// that picks again after each push of a hit turns to and fro, and
        /// stays in the fire.
        var heading: Float?

        init(tick: Int32, distance: Float, armour: Int32) {
            startTick = tick
            startDistance = distance
            lastHitTick = tick
            self.armour = armour
        }
    }
    /// The number of the pillbox.
    let pill: Int
    /// The tile that the tank drives to, to shoot the pillbox.
    var spot: TilePos?
    /// The wall that the tank opens for its way out, and the step at which it
    /// began, or nil when it opens none.
    var wayOutWall: WayOutWall?
    var wayOutStep: Int?
    var phase = Phase.approaching
    /// The walls that stop the pillbox's shells, when the attack uses them.
    var take: WallTake?
    /// True when the armour of the tank is enough only behind walls. The
    /// attack then ends when the tank gets none.
    var countsOnWalls = false
    /// True after the brain planned walls for this attack, with or without
    /// a plan. A plan costs time, so it is made once.
    var wallsPlanned = false
    /// The times that the brain planned the walls again after the builder
    /// built none of them in time.
    var wallReplans = 0
    /// The step at which the brain planned the walls.
    var wallsPlanTick = 0
    /// True after the brain planned a wall for the pickup of the dead
    /// pillbox, with or without a plan.
    var shieldPlanned = false
    /// The tank shells that the cover on the line of fire from `spot` may
    /// take. It is 0 for a spot with a clear line.
    var coverLimit = 0
    /// The steps for which the tank has had no clear line of fire while it
    /// fires, in a row.
    var blockedSteps = 0
    /// The game tick at which the tank, in the fire of the pillbox with no
    /// shells left, started to wait for a death that refuels it, or nil.
    var deathWaitSince: Int32?
    /// The armour of the tank when the present sortie started to fire.
    var firingArmour: Int32 = 0
    /// The armour of the pillbox when the present sortie started to fire.
    var firingPillArmour = 0
    /// The shells of the tank when the present sortie started to fire.
    var firingShells: Int32 = 0
    /// True when the last sortie ended after a burst, so that the tank waits
    /// near the pillbox and attacks again.
    var endedWithBurst = false
    /// The number of times that the tank waited and attacked again.
    var returns = 0
    /// True when the tank spends its armour to kill a weak pillbox.
    var finishing = false
    /// True when the attack plans walls even when one sortie without them
    /// could kill the pillbox.
    var wantsWalls = false
    /// The pass that a pass controller drives, or nil (see `runTakePass`).
    var pass: TakePass?
    /// The waiting tile at the outer end of an open lane, or nil.
    var passWait: TilePos?
    /// True while the tank stands in the pillbox's fire.
    var underFire: Bool {
        switch phase {
        case .approaching, .buildingWalls, .cooling: return false
        case .firing, .ceasing: return true
        }
    }
}

/// How the tank gets a tile from which it shoots a pillbox.
enum PillAttackWay: Equatable {
    /// A tile with a clear line of fire, out of the range of other pillboxes.
    case plain
    /// A tile with forest or walls on the line of fire. The shells of the tank
    /// and of the pillbox clear the cover, in `shells` shells.
    case throughCover(shells: Int)
    /// A tile that the builder covers with walls against the pillboxes that
    /// fire at it, and against the pillbox itself, with `trees` trees.
    case behindWalls(trees: Int)

    /// The cost in tiles that the way adds to the cost of the attack.
    var extraCost: Float {
        switch self {
        case .plain: return 0
        case .throughCover(let shells): return 4 + 2 * Float(shells)
        case .behindWalls(let trees):
            // With `bigWallPlans`, a plan that needs more trees costs more.
            return Parameters.walls.bigWallPlans ? 20 + Float(trees) : 30
        }
    }
}

/// What the brain learned about the pillboxes in its attacks. It stays when an
/// attack ends.
struct PillMemory {
    /// The live pillbox that the tank attacked last, or nil.
    var lastAttacked: Int?
    /// The last firing spot of an attack on each pillbox, by number.
    var lastFiringSpots: [Int: TilePos] = [:]
    /// The walls that the builder built for the last walled attack on each
    /// pillbox, by number.
    var preparedWalls: [Int: [TilePos]] = [:]
    /// The orders that the builder had for each lane road of a pillbox
    /// attack.
    var laneRoadTries: [TilePos: Int] = [:]
    /// The tiles of the pillboxes that the brain could not attack, and leaves
    /// alone for a while.
    var paused = Cooldowns<TilePos>()
    /// The numbers of the pillboxes for which the brain found no walls a short
    /// time ago.
    var withoutWalls = Cooldowns<Int>()
    /// The step until which a carried pillbox is not kept as a blocker,
    /// because the tank found nothing to do with it.
    var idleBlockerUntil = 0
    /// The way to get a firing spot for each pillbox, and the step count at
    /// which the brain found it. Nil means that the brain found no way.
    var attackWays: [Int: (tick: Int, way: PillAttackWay?)] = [:]
    /// The deaths of the tank near each pillbox that it had dropped, by number.
    var pickupDeaths: [Int: Int] = [:]
    /// For each dead pillbox, whether the tank could go for it at the step
    /// count `tick` with `armour` armour (`canPickUp`).
    var pickupChecks: [Int: (tick: Int, armour: Int32, canPickUp: Bool)] = [:]
    /// The numbers of the pillboxes that the tank may shoot through heavy
    /// cover (`pillHeavyCoverShellsLimit`), because it had nothing else to do.
    var heavyCover: Set<Int> = []
    /// The attacks on each pillbox, by number, that went back in behind walls
    /// since the tank last filled up.
    var wallReturns: [Int: Int] = [:]
}
