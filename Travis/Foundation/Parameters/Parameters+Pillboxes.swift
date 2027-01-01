//
//  Parameters+Pillboxes.swift
//  Travis
//
//  The parameters of pillbox attacks.
//

import Foundation

/// The walls for a pillbox attack, and the firing spot behind them.
final class WallParameters {
    /// The tiles from the tank within which a base that can fill it makes shells
    /// cheap: the tank then shoots its way through walls sooner. 0 never does.
    @Parameter var plentifulBaseTiles: Float = 20
    /// The walls that the builder builds for one attack.
    @Parameter var wallCount: Float = 2
    /// True when the brain builds walls for every attack that it can build them
    /// for, not only when one sortie without them cannot kill the pillbox.
    @Parameter var alwaysWalls = true
    /// When the tank stops firing behind walls: 0 when its armour runs low, 1 when
    /// the last wall in the line of fire is damaged, 2 when the last wall is gone.
    @Parameter var exitAtWalls: Float = 2
    /// True when after a sortie behind walls the tank stays near the pillbox, the
    /// builder builds the walls again, and the tank attacks again when the pillbox
    /// is cool enough for the next sortie to kill it.
    @Parameter var walledRetry = true
    /// True when an attack on a damaged pillbox builds only the walls that one
    /// sortie needs to kill it, after the pillbox cools to the interval
    /// `fewerWallsInterval`.
    @Parameter var fewerWalls = true
    @Parameter var fewerWallsInterval: Float = 25
    /// True when the brain takes a pillbox from a lane behind two walls in a row,
    /// as the rec.games.bolo FAQ does, where the layout fits.
    @Parameter var laneTake = true
    /// True when the tank sends no more shells at a wall than it needs.
    @Parameter var countWallShells = true
    /// True when a pillbox attack builds walls when the way out of the range from
    /// the plain firing spot crosses slow ground or water.
    @Parameter var slowExitWalls = true
    /// True when a pillbox without a wall plan on the side of the tank gets a plan
    /// with a firing spot on any side.
    @Parameter var wallSpotsFallback = true
    /// True when the tank keeps the trees for the walls of its next attack while
    /// hostile pillboxes are left.
    @Parameter var wallTreeStock = true
    /// True when a forest tile can be a firing spot: the builder takes its trees
    /// before the tank goes in.
    @Parameter var forestSpots = true
    /// True when the time for the walls of a take doubles while the builder is
    /// out.
    @Parameter var waitForWallBuilder = true
    /// True when a firing spot may be a river tile: the builder lays road on it
    /// first, from the bank.
    @Parameter var riverSpots = true
    /// True when a wall that the builder cannot reach from the tank gets a road
    /// bridge over the river from the tile where the tank stands.
    @Parameter var bridgeToWalls = true
    /// True when a wall plan may be large: it walls off up to 4 other pillboxes,
    /// has a causeway of up to 20 river tiles, and needs up to 80 trees, which the
    /// tank gets in more than one trip. A pillbox with a larger plan costs more as
    /// a target.
    @Parameter var bigWallPlans = true
    /// True when a firing spot in deep forest counts as in the fire of the other
    /// pillboxes in range: the builder clears the forest, and firing shows the
    /// tank.
    @Parameter var coversForestSpots = true
    /// The most walls next to a pillbox tile that the tank shoots so that the
    /// pillbox does not cut a passage, as in a maze. 0 turns this off.
    @Parameter var mazeWalls: Float = 2
    /// True when an attack on a pillbox with a friendly pillbox next to it plans
    /// its walls through that pillbox first, from any side, and may clear a forest
    /// firing spot.
    @Parameter var useBlockers = true
    /// True when the tank waits for the builder on the out-of-range tile nearest
    /// to its next job, when that tile is 2 tiles nearer than the planned one.
    @Parameter var nearStaging = true
    /// True when that tile may lie next to a river, such as on a road that the
    /// builder laid across it.
    @Parameter var stagingNearRivers = true
    /// True when the tank shoots down a blocker pillbox after the attack that used
    /// it, and picks it up again, unless the blocker stands near a friendly base.
    @Parameter var retrieveBlockers = true
    /// Above 0, wall plans may fire through forest that the tank cuts, at most
    /// this many tiles of it, and the forest that stays counts as walls.
    @Parameter var forestLanes: Float = 4
    /// True when the brain plans walls also for a pillbox to which the tank has a
    /// fast, open lane (see `isOpenTakeLane`).
    @Parameter var openLaneWalls = true
    /// The least armour with which the tank goes back in behind walls that the
    /// builder built while the pillbox cooled.
    @Parameter var coolWallArmour: Float = 15
    /// True when a tank without the trees for walls does not attack a pillbox of
    /// another player that one short sortie cannot finish: it gets the trees, also
    /// from far forest, or chooses another goal. Otherwise it attacks without
    /// walls.
    @Parameter var wallTreesRequired = true

    // MARK: Experiments

    /// True when a wall take looks for firing spots all round the pillbox, not
    /// only on the side that faces the tank.
    @Experiment var wallSpotsAllRound = false
    /// True when a wall take may fire from a forest tile, which the builder clears
    /// first.
    @Experiment var forestWallSpots = false
    /// Above 0, a tank with at least 20 armour goes back in behind walls on the
    /// pillbox it last attacked, at most this many times between fill-ups, instead
    /// of refuelling.
    @Experiment var wallReturn: Float = 0
    /// True when the first sortie on an undamaged neutral pillbox fires without
    /// walls, as the Hardliner take does, while no enemy tank is near.
    @Experiment var hardlinerFirst = false
    /// True when after a sortie without walls the builder builds the walls for the
    /// next sortie while the pillbox cools, and the tank goes back in behind them.
    @Experiment var coolWalls = false
}

/// The start and the end of a sortie against a pillbox, and the way out.
final class SortieParameters {
    /// The distance from the pillbox in tiles at which the tank stops and fires,
    /// when its shells reach the pillbox.
    @Parameter var firingDistance: Float = kMaxRange
    /// How much closer than `firingDistance` a firing spot may lie, in tiles.
    @Parameter var spotDepth: Float = 0.7
    /// The least armour at which the tank stops firing.
    @Parameter var ceaseArmour: Float = 15
    /// The most armour at which the tank stops firing.
    @Parameter var ceaseMaxArmour: Float = 30
    /// The least armour with which the tank starts an attack.
    @Parameter var minArmour: Float = 35
    /// True when the tank leaves the range of the pillbox by a turn to the side
    /// while it accelerates, so that the shells of the pillbox miss. Otherwise it
    /// brakes, and the hits push it out.
    @Parameter var dodgeExit = true
    /// The angle in degrees between the way out and the line from the pillbox to
    /// the tank.
    @Parameter var dodgeAngle: Float = 15
    /// True when the tank shoots a hole in a wall behind its firing spot before
    /// the attack, so that it can leave straight away from the pillbox.
    @Parameter var opensWayOut = true
    /// The hits after which a sortie without walls ends, so that the tank leaves
    /// while its shells are still in flight. 0 keeps the tank firing until its
    /// armour runs low.
    @Parameter var burstHits: Float = 3
    /// The angle in degrees between the way out after a burst and the line from
    /// the pillbox to the tank.
    @Parameter var burstDodgeAngle: Float = 60
    /// The tank does not end a burst while this many shells or fewer can kill the
    /// pillbox, and ends it when the shells in flight can kill it. 0 switches both
    /// rules off.
    @Parameter var burstFinishShells: Float = 3
    /// The least armour with which the tank, after a burst, waits out of the
    /// pillbox's range and attacks again. 0 ends the attack after a burst.
    @Parameter var burstRetryArmour: Float = 20
    /// The fire interval in ticks to which the pillbox must cool before the tank
    /// attacks it again after a burst.
    @Parameter var burstRetryInterval: Float = 25
    /// The nearest distance in tiles from which the tank starts to fire at a
    /// pillbox without walls. 0 lets it fire from any distance.
    @Parameter var minFireDistance: Float = 5.5
    /// The armour of a pillbox at or below which the tank fires from any distance:
    /// a drive to a better place takes more hits than the shells that it needs.
    @Parameter var pointBlankArmour: Float = 4
    /// True when a tank that passes a live pillbox on its way to another one
    /// drives on when its armour gets low, instead of turning back there.
    @Parameter var driveOnPastPills = true
    /// True when the tank stays near a weak pillbox and kills it before it
    /// refuels, when its armour covers the hits of the kill.
    @Parameter var finishWeakPills = true
    /// The least armour with which the tank starts an attack on a weak pillbox,
    /// also when it expects almost no hits. With 30 or more, the expected hits
    /// do not count.
    @Parameter var weakPillArmour: Float = 10
    /// The armour that the tank must keep after the hits of that kill.
    @Parameter var finishReserve: Float = 5
    /// True when the tank keeps the heading of its way out of a pillbox's range
    /// until something blocks it, instead of a new choice on each tick.
    @Parameter var keepWayOut = true
    /// True when a tank on fast ground that leaves the range of a pillbox turns on
    /// the spot while slow ground lies ahead of it, instead of driving onto it.
    @Experiment var turnOnFastGround = false
    /// True when the tank attacks a cool pillbox near while the pillbox that it
    /// attacked cools.
    @Parameter var coolPartners = true
    /// True when the tank attacks such a pillbox with the armour and the shells
    /// that a return to the first pillbox needs, and not with those of a new
    /// attack.
    @Parameter var partnersAfterBurst = true
    /// The fire interval in ticks to which a weak pillbox cools before the tank
    /// goes back in to finish it.
    @Parameter var finishCoolInterval: Float = 30
    /// True when the builder gets trees or builds roads while a pillbox cools.
    @Parameter var coolingWork = true
    /// True when a plain firing spot whose retreat to the nearest friendly base
    /// stays out of every hostile pillbox's range comes first.
    @Parameter var safeRetreats = true

    // MARK: Experiments

    /// True when a burst ends as soon as a shell in flight will hit the tank,
    /// instead of after the hits of `burstHits`.
    @Experiment var burstEarlyExit = false
    /// The armour at or below which a sortie without walls ends, whatever the
    /// count of hits (`burstHits`). A hot pillbox has shells in the air. 0 turns
    /// this off.
    @Experiment var burstMinArmour: Float = 0
    /// True when the way out of a pillbox's range after a sortie avoids slow
    /// ground, such as swamp, when the tank can.
    @Experiment var fastWayOut = false
}

/// The passes of a take on fast, open ground.
final class TakePassParameters {
    /// True when a pass controller drives each pass of a take on fast, open
    /// ground (see `NeuralTakePass`), and the brain plans no walls for a pillbox
    /// with an open lane.
    @Parameter var takeNet = true
    /// True when a tank with the trees for walls plans them before a pass, also for
    /// a pillbox with an open lane. Without the trees, or without a plan, the pass
    /// comes first.
    @Parameter var wallsBeforePass = true
    /// The armour below which the brain takes the tank back from the pass
    /// controller.
    @Parameter var takeNetFloor: Float = 10
    /// The armour at which the scripted pass leaves the pillbox.
    @Parameter var takeNetLeave: Float = 35
    /// The ticks before a shell lands on the tank at which the scripted pass turns
    /// aside and accelerates, to leave the line of the shell. When 0, the scripted
    /// pass does not dodge.
    @Parameter var takeDodgeTicks: Float = 10
    /// The angle in degrees between the heading of a dodging tank and the
    /// direction to the pillbox.
    @Parameter var takeDodgeAngle: Float = 90
    /// The score that the scripted choice adds to its options in a pass that a
    /// network drives. A lower value gives the network more control of the keys.
    @Parameter var takeNetScripted: Float = 1
    /// The ticks for which a steered pass holds each output of its network.
    @Parameter var takeSteerHold: Float = 5
    /// The largest change in degrees that a steered pass network makes to the
    /// bearing of the scripted pass.
    @Parameter var takeSteerTurn: Float = 90
    /// The output of a steered pass network, from 0 to 1, below which it does not
    /// change the scripted pass.
    @Parameter var takeSteerDeadZone: Float = 0.1
    /// The angle in degrees between the heading of the scripted pass and the
    /// direction to the pillbox while the tank drives in from beyond
    /// `takeApproachDistance`, or 0 when the tank drives straight in.
    @Parameter var takeApproachAngle: Float = 0
    /// The distance in tiles from the pillbox beyond which the scripted pass
    /// drives in at `takeApproachAngle`.
    @Parameter var takeApproachDistance: Float = 7.2
    /// The angle in degrees by which a leaving scripted pass swerves from the line
    /// away from the pillbox.
    @Parameter var takeLeaveDodgeAngle: Float = 60

    // MARK: Experiments

    /// True when the scripted pass changes its drive to the one that makes the
    /// shells in flight miss by the most, when its own drive lets a shell hit.
    @Experiment var takeDodgeModel = false
    /// The hits on the pillbox after which the scripted pass leaves, or 0 when it
    /// leaves only on the armour of the tank.
    @Experiment var takePassHits: Float = 0
    /// The distance in tiles from the pillbox at which the scripted pass turns
    /// away when it drives through without stopping, or 0 when it stops to fire.
    @Experiment var takePassTurnDistance: Float = 0
    /// The ticks before a shell lands at which a leaving scripted pass swerves, or
    /// 0 when it drives straight away.
    @Experiment var takeLeaveDodgeTicks: Float = 0
    /// The ticks for which a leaving scripted pass holds a swerve once it starts,
    /// or 0 when it swerves only while a shell flies at it.
    @Experiment var takeLeaveDodgeHold: Float = 0
}

/// The pickup of dead pillboxes, and the place for carried ones.
final class PickupParameters {
    /// True when the tank picks up a dead pillbox in the reach of a calm live
    /// pillbox from behind a wall that the builder builds on the line of fire,
    /// while no enemy tank is near. With an enemy tank near, it drives in at once.
    @Parameter var shieldPickup = true
    /// The distance in tiles within which a tank with low armour picks up a dead
    /// pillbox before it refuels. 0 makes it refuel first.
    @Parameter var pickupReach: Float = 15
    /// The longest drive in tiles of grass to a dead pillbox that comes before
    /// other goals.
    @Parameter var pickupDrive: Float = 30
    /// The armour at or below which a tank in danger puts a carried pillbox down
    /// at once. Below 0, it never does.
    @Parameter var urgentPlaceArmour: Float = 10
    /// Above 0, a tank that carries this many pillboxes or more puts them down at
    /// a base before it attacks another pillbox.
    @Parameter var placeCarriedPills: Float = 2
    /// True when a tank that carries a pillbox attacks a live one only when it
    /// expects little damage, and otherwise puts its pillboxes down first.
    @Parameter var protectCarriedPills = true
    /// The carried pillboxes that the tank keeps as cover for its next attacks. It
    /// takes the others to a base before it attacks again, because a death drops
    /// them all. 0 keeps every pillbox while an attack can use one.
    @Parameter var keptBlockers: Float = 1

    // MARK: Experiments

    /// True when the tank also goes for a dead pillbox when it will likely die
    /// there, if it can put the pillbox down first and be back in time.
    @Experiment var riskyPickup = false
}

/// The choice of the next pillbox to attack.
final class PillChoiceParameters {
    /// The extra cost in tiles of a pillbox near which an enemy tank was seen a
    /// short time ago. 0 turns this off.
    @Parameter var nearEnemyTiles: Float = 40
    /// The distance in tiles from a pillbox within which a sighting counts.
    @Parameter var nearEnemyReach: Float = 22
    /// The distance in tiles from a live pillbox at which the way to another
    /// pillbox counts as past it, so that the tank takes it first. 0 switches the
    /// rule off.
    @Parameter var gateDistance: Float = 7
    /// The distance in tiles by which a live pillbox that covers a friendly base
    /// may be farther than the nearest other goal, and still come first. Below 0,
    /// it always comes first.
    @Parameter var guardLead: Float = 0
    /// The share of the detour that counts in the choice of the next pillbox: the
    /// cost of the path to it, in tiles of grass, less the straight distance. 0
    /// counts the straight distance only.
    @Parameter var targetPathWeight: Float = 1
    /// The most tank shells of cover that the tank shoots through to a pillbox
    /// when it has nothing else to do. 0 turns this off.
    @Parameter var heavyCoverShells: Float = 16
    /// True when the tank goes back to a damaged hostile pillbox near it before
    /// other goals.
    @Parameter var damagedPillsFirst = true
    /// The tiles that each armour point of a pillbox adds to its cost in the
    /// choice of a pillbox to take.
    @Parameter var pillArmourTiles: Float = 2
    /// The tiles that each other live hostile pillbox that covers a pillbox adds
    /// to its cost in the choice of a pillbox to take.
    @Parameter var pillCoverTiles: Float = 40
    /// The tiles by which the weakened pillbox of the last attack counts as nearer
    /// in the choice of a pillbox to take.
    @Parameter var unfinishedPillTiles: Float = 30
    /// The tiles that a pillbox counts nearer while walls from an attack on it
    /// still stand. 0 gives such a pillbox no preference.
    @Parameter var preparedPillTiles: Float = 25
    /// The tiles by which a neutral pillbox that covers a friendly base counts as
    /// nearer in the choice of a pillbox to take, in games with opponents. Its
    /// capture opens the base for refuelling and gives a pillbox that can cover
    /// it. 0 is off.
    @Parameter var opensBaseTiles: Float = 40
    /// The tiles that each recent repair by its owner adds to the cost of a live
    /// pillbox of another player. An owner who repairs a pillbox undoes the shots
    /// on it. 0 is off.
    @Parameter var repairedPillTiles: Float = 40

    /// The minutes for which the tank leaves a weak or dead pillbox alone after
    /// it died near it, when other pillboxes cover it. 0 lets it go back at once.
    @Parameter var deadlyPillMinutes: Float = 3

    // MARK: Experiments

    /// True when the tank does not attack a pillbox near which an
    /// enemy tank was seen a short time ago (`nearEnemyReach`).
    @Experiment var skipsNearEnemy = false
    /// True when a pillbox that covers the way in to the target and is no stronger
    /// becomes the target.
    @Experiment var shooterFirst = false
    /// True when a tank that lacks the armour or the shells to attack a live
    /// hostile pillbox refuels before it looks at old places.
    @Experiment var refuelForPills = false
    /// The tiles by which a live pillbox that another player owns counts as nearer
    /// in the choice of a pillbox to take. 0 treats it as a neutral pillbox.
    @Experiment var enemyPillTiles: Float = 0
}
