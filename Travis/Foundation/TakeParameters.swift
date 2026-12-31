import Foundation

/// The values that shape how the brain attacks and takes a pillbox: the walls
/// that it builds, where it fires from, and when a sortie ends.
///
/// Use `active` for the values of this process. A tuning build reads changes
/// from a JSON file, so that a search can measure other values on the take
/// range without a new build.
struct TakeParameters: Equatable {
    /// The walls that the builder builds for one attack.
    var wallCount: Float
    /// The distance from the pillbox in tiles at which the tank stops and
    /// fires, when its shells reach the pillbox.
    var firingDistance: Float
    /// How much closer than `firingDistance` a firing spot may lie, in tiles.
    var spotDepth: Float
    /// The least armour at which the tank stops firing.
    var ceaseArmour: Float
    /// The most armour at which the tank stops firing.
    var ceaseMaxArmour: Float
    /// When 1, the brain builds walls for every attack that it can build
    /// them for, not only when one sortie without them cannot kill the
    /// pillbox.
    var alwaysWalls: Float
    /// The least armour with which the tank starts an attack.
    var minArmour: Float
    /// When 1, the tank leaves the range of the pillbox by a turn to the
    /// side while it accelerates, so that the shells of the pillbox miss.
    /// When 0, it brakes and the hits push it out.
    var dodgeExit: Float
    /// The angle in degrees between the way out and the line from the
    /// pillbox to the tank.
    var dodgeAngle: Float
    /// When the tank stops firing behind walls: 0 when its armour runs low,
    /// 1 when the last wall in the line of fire is damaged, 2 when the last
    /// wall is gone.
    var exitAtWalls: Float
    /// When 1, after a sortie behind walls the tank stays near the pillbox,
    /// the builder builds the walls again, and the tank attacks again when
    /// the pillbox is cool enough for the next sortie to kill it.
    var walledRetry: Float
    /// When 1, an attack on a damaged pillbox builds only the walls that
    /// one sortie needs to kill it, after the pillbox cools to the
    /// interval `fewerWallsInterval`.
    var fewerWalls: Float
    var fewerWallsInterval: Float
    /// When 1, the builder first lays road on the slow tiles of the lane
    /// from the firing spot to the waiting tile, so that the tank drives in
    /// and out fast.
    var laneRoads: Float
    /// When 1, the tank picks up a dead pillbox in the reach of a calm live
    /// pillbox from behind a wall that the builder builds on the line of
    /// fire, while no enemy tank is near. With an enemy tank near, it drives
    /// in at once.
    var shieldPickup: Float
    /// When 1, the brain takes a pillbox from a lane behind two walls in a
    /// row, as the rec.games.bolo FAQ does, where the layout fits.
    var laneTake: Float
    /// The hits after which a sortie without walls ends, so that the tank
    /// leaves while its shells are still in flight. 0 keeps the tank firing
    /// until its armour runs low.
    var burstHits: Float
    /// The angle in degrees between the way out after a burst and the line
    /// from the pillbox to the tank.
    var burstDodgeAngle: Float
    /// 1 ends a burst as soon as a shell in flight will hit the tank; 0 waits
    /// for the hits of `burstHits`.
    var burstEarlyExit: Float
    /// The tank does not end a burst while this many shells or fewer can
    /// kill the pillbox, and ends it when the shells in flight can kill it.
    /// 0 switches both rules off.
    var burstFinishShells: Float
    /// The least armour with which the tank, after a burst, waits out of the
    /// pillbox's range and attacks again. 0 ends the attack after a burst.
    var burstRetryArmour: Float
    /// The fire interval in ticks to which the pillbox must cool before the
    /// tank attacks it again after a burst.
    var burstRetryInterval: Float
    /// The nearest distance in tiles from which the tank starts to fire at a
    /// pillbox without walls. 0 lets it fire from any distance.
    var minFireDistance: Float
    /// 1 makes a tank that passes a live pillbox on its way to another one
    /// drive on when its armour gets low; 0 lets it turn back there.
    var driveOnPastPills: Float
    /// The distance in tiles within which a tank with low armour picks up a
    /// dead pillbox before it refuels. 0 makes it refuel first.
    var pickupReach: Float
    /// 1 makes the tank stay near a weak pillbox and kill it before it
    /// refuels, when its armour covers the hits of the kill.
    var finishWeakPills: Float
    /// The armour that the tank must keep after the hits of that kill.
    var finishReserve: Float
    /// The distance in tiles from a live pillbox at which the way to another
    /// pillbox counts as past it, so that the tank takes it first. 0 switches
    /// the rule off.
    var gateDistance: Float
    /// 1 keeps the heading of the way out of a pillbox's range until
    /// something blocks it; 0 picks the way out again on each tick.
    var keepWayOut: Float
    /// 1 keeps the gun at its longest range for walls, pillboxes and bases,
    /// which stop a shell on the way; 0 sets it one tile past the target.
    var fullRange: Float
    /// 1 lets the tank drive on while it shoots a wall on its path; 0 stops
    /// the tank to shoot it.
    var driveThroughWalls: Float
    /// 1 makes the shell dodger prefer, of the speed changes that make the
    /// shells miss, the one that keeps the most speed.
    var dodgeKeepsSpeed: Float
    /// 1 makes the builder lay road on a river tile on the path ahead.
    var riverRoads: Float
    /// 1 makes the tank send no more shells at a wall than it needs.
    var countWallShells: Float
    /// 1 makes the builder lay road on a rubble tile on the path ahead while
    /// the tank drives on; 2 also makes the tank wait for the road; 0 lays
    /// no road on rubble.
    var rubbleRoads: Float
    /// 1 prices pillbox fire on paths by the expected hits and their cost:
    /// the fire rate of each pillbox, the chance that a shot hits at its
    /// distance, and the armour that the tank has left. 0 uses a fixed
    /// weight for each pillbox.
    var hitCostPaths: Float
    /// The cost of a death on a path, in the time units of a road tile.
    var deathCost: Float
    /// 1 lets a dodge of shells turn the tank when no change of speed makes
    /// the shells miss. 0 dodges with changes of speed only.
    var dodgeTurns: Float

    /// The distance in tiles by which a live pillbox that covers a friendly
    /// base may be farther than the nearest other goal, and still come first.
    /// Below 0, it always comes first.
    var guardLead: Float
    /// The share of the detour that counts in the choice of the next
    /// pillbox: the cost of the path to it, in tiles of grass, less the
    /// straight distance. 0 counts the straight distance only.
    var targetPathWeight: Float
    /// The most tank shells of cover that the tank shoots through to a
    /// pillbox when it has nothing else to do. 0 turns this off.
    var heavyCoverShells: Float
    /// The longest drive in tiles of grass to a dead pillbox that comes before
    /// other goals.
    var pickupDrive: Float
    /// Above 0, the tank also goes for a dead pillbox when it will likely die
    /// there, if it can put the pillbox down first and be back in time.
    var riskyPickup: Float
    /// The armour at or below which a tank in danger puts a carried pillbox
    /// down at once. Below 0, it never does.
    var urgentPlaceArmour: Float
    /// The armour at or below which a hunted tank hides in forest also when
    /// it does not retreat to a far base. Below 0, it does not.
    var hideArmour: Float
    /// Above 0, a pillbox attack builds walls when the way out of the range
    /// from the plain firing spot crosses slow ground or water.
    var slowExitWalls: Float
    /// The bases that the player takes before its first pillbox.
    var basesFirst: Float
    /// The bases that the player may take for each pillbox that it holds.
    /// Below 0, bases always come before pillboxes.
    var basesPerPill: Float
    /// Above 0, the ratio of bases to pillboxes holds also in games with
    /// opponents.
    var ratioWithOpponents: Float
    /// Above 0, the steering follows the path closely where it runs next to
    /// much slower ground.
    var slowEdgePrecision: Float
    /// Above 0, a wall take looks for firing spots all round the pillbox,
    /// not only on the side that faces the tank.
    var wallSpotsAllRound: Float
    /// Above 0, the tank attacks a cool pillbox near while the pillbox that
    /// it attacked cools.
    var coolPartners: Float
    /// The fire interval in ticks to which a weak pillbox cools before the
    /// tank goes back in to finish it.
    var finishCoolInterval: Float
    /// Above 0, a slow tank on a river tile has the builder lay a road on its
    /// own tile.
    var roadUnderTank: Float
    /// Above 0, the builder lays roads in the range of a pillbox while the
    /// tank is not under fire.
    var roadInPillRange: Float
    /// Above 0, the builder gets trees on the way to a pillbox.
    var treesInAttacks: Float
    /// Above 0, the builder gets trees or builds roads while a pillbox cools.
    var coolingWork: Float
    /// Above 0, the tank drives to a new builder that lands by parachute.
    var fetchLandedBuilder: Float
    /// Above 0, the builder lays road on a firing spot on slow ground.
    var paveSpots: Float
    /// Above 0, a pillbox that covers the way in to the target and is no
    /// stronger becomes the target.
    var shooterFirst: Float
    /// Above 0, a diagonal step of a path costs part of the speed of the two
    /// tiles at its corners.
    var diagonalCorners: Float
    /// Above 0, a pillbox without a wall plan on the side of the tank gets
    /// a plan with a firing spot on any side.
    var wallSpotsFallback: Float
    /// Above 0, the tank goes back to a damaged hostile pillbox near it
    /// before other goals.
    var damagedPillsFirst: Float
    /// Above 0, a tank on a friendly base with stocks fills up before it
    /// drives on.
    var topUpOnBase: Float
    /// Above 0, the tank keeps the trees for the walls of its next attack
    /// while hostile pillboxes are left.
    var wallTreeStock: Float
    /// Above 0, a forest tile can be a firing spot: the builder takes its
    /// trees before the tank goes in.
    var forestSpots: Float
    /// Above 0, a tank that carries this many pillboxes or more puts them
    /// down at a base before it attacks another pillbox.
    var placeCarriedPills: Float
    /// Above 0, the time for the walls of a take doubles while the builder
    /// is out.
    var waitForWallBuilder: Float
    /// Above 0, the tank brakes for a corner of its path next to slower
    /// ground or water as it does near walls.
    var slowCornerBrake: Float
    /// Above 0, the tank drives near a badly damaged friendly pillbox within
    /// this many tiles so that the builder can repair it.
    var repairTrips: Float
    /// Above 0, an enemy builder near a friendly pillbox or a defended base
    /// is a threat to defend against, as an enemy tank is.
    var defendFromBuilders: Float
    /// Above 0, a trip for trees for the walls of a pillbox attack may go to
    /// forest near the pillbox, which is on the way.
    var treeStops: Float
    /// Above 0, a wall take may fire from a forest tile, which the builder
    /// clears first.
    var forestWallSpots: Float
    /// Above 0, a firing spot may be a river tile: the builder lays road
    /// on it first, from the bank.
    var riverSpots: Float
    /// Above 0, a wall that the builder cannot reach from the tank gets a
    /// road bridge over the river from the tile where the tank stands.
    var bridgeToWalls: Float
    /// Above 0, river tiles behind a firing spot do not rule it out: the
    /// builder lays road on them, so that the tank can back away over land.
    var roadBehind: Float
    /// Above 0, a wall plan may be large: it walls off up to 4 other
    /// pillboxes, has a causeway of up to 20 river tiles, and needs up to 80
    /// trees, which the tank gets in more than one trip. A pillbox with a
    /// larger plan costs more as a target.
    var bigWallPlans: Float
    /// Above 0, before a plain attack the builder lays road on the slow and
    /// river tiles of the path in the pillbox's range, so that the tank
    /// drives in and out fast.
    var paveLane: Float
    /// Above 0, the road ahead goes on rubble and swamp only when the tile
    /// is in a pillbox's range, or when the tank crossed it at least this
    /// many times before. River tiles always get the road.
    var frequentRoads: Float
    /// Above 0, a path counts a river tile as a road with a wait while the
    /// builder can lay road on it: the tank has the trees, or forest is near
    /// to get them on the way. The tank then does not drive far round water.
    var bridgePaths: Float
    /// Above 0, a path counts a tile with a mine that the player sees as
    /// costly, so that the tank drives round it.
    var avoidMines: Float
    /// The most mines that the builder lays round a fort base, on tiles
    /// that the tank does not use, while the tank waits there and other
    /// players are in the game: first on the tiles from which an attacker
    /// shoots or walls the pillboxes of the fort. 0 turns this off.
    var fortMines: Float
    /// The most tiles next to water that the tank digs to river round a fort
    /// base, while it waits there and other players are in the game: the
    /// builder lays a mine, the tank shoots it to a crater, and the water
    /// floods the crater. 0 turns this off.
    var fortMoat: Float
    /// The distance in tiles within which the tank drives toward an enemy
    /// builder to shoot it, from travel. A builder that works near a
    /// friendly pillbox comes first. 0 turns this off: the tank then shoots
    /// only a builder that comes within 8 tiles.
    var huntBuilders: Float
    /// Above 0, the fort mines also go on forest near the fort. Off: a
    /// builder that takes the trees of a mined forest gets them, and the
    /// mine stays on the grass, without a blast.
    var forestMines: Float
    /// Above 0, the tank opens a way to the landing tile of its own builder
    /// after a death, when walls close it in, and the builder walls in the
    /// landing tile of an enemy builder that the tank killed.
    var landingWork: Float
    /// The number of the nearest forest tiles that a trip for trees plans
    /// paths to.
    var treeTripCandidates: Float
    /// The highest path cost of a trip for trees, except a trip of a tank
    /// with nothing else to do.
    var treeTripMaxCost: Float
    /// The distance in tiles within which a hunted tank looks for deep forest.
    var hidingReach: Float
    /// The steps after which a hiding tank leaves its place whatever the
    /// enemy does.
    var hidingLimit: Float

    /// The fewest friendly pillboxes that the builder puts round a base.
    var basePills: Float

    /// The friendly pillboxes that the builder puts round two friendly bases
    /// within `pairBaseDistance` tiles of each other, counted together. 0 turns
    /// this off.
    var pairPills: Float

    /// The most walls next to a pillbox tile that the tank shoots so that the
    /// pillbox does not cut a passage, as in a maze. 0 turns this off.
    var mazeWalls: Float

    /// Above 0, the seconds after an enemy tank in a fight goes out of sight in
    /// forest in which the tank fires at the point where it went, while it keeps
    /// the shells to kill that tank. 0 turns this off.
    var forestShots: Float

    /// Above 0, the distance in tiles within which the tank fights an enemy
    /// tank that carries pillboxes. 0 turns this off.
    var huntCarriers: Float

    /// Above 0, the distance in tiles within which the tank of the standard
    /// play style fights an enemy tank, in place of the distance of the style.
    var huntReach: Float

    /// Above 0, the distance in tiles within which the tank shoots a wall that
    /// an attacker could fire from behind at a friendly pillbox, while other
    /// players are in the game, and the builder lays a mine on the rubble. 0
    /// turns this off.
    var clearCover: Float

    /// The armour at or below which a sortie without walls ends, whatever the
    /// count of hits (`burstHits`). A hot pillbox has shells in the air. 0 turns
    /// this off.
    var burstMinArmour: Float

    /// Above 0, the way out of a pillbox's range after a sortie avoids slow
    /// ground, such as swamp, when the tank can.
    var fastWayOut: Float

    /// Above 0, the weight of pillbox fire on a path while one more hit kills
    /// the tank (less than 5 armour), in place of the weight from the armour.
    /// 0 turns this off.
    var lastHitDanger: Float

    /// Above 0, a tank that one more hit kills waits out of range before it
    /// drives through the range of a hot pillbox on its way to a base, until the
    /// pillbox is calm.
    var calmCrossing: Float

    /// The most mines that the builder lays on tiles that enemy tanks cross
    /// often and the tank does not cross, in games with other players. 0 turns
    /// this off.
    var routeMines: Float

    /// Above 0, the tank drives to a tile from which it can shoot a wall that
    /// is cover against a friendly pillbox, when it cannot shoot the wall from
    /// where it is.
    var coverDrives: Float

    /// Above 0, the tank drives home to a friendly pillbox when enemies build
    /// walls and roads near it: a wall counts 2 and a road 1, and the tank goes
    /// when they come to this value times the friendly pillboxes near it, times
    /// 1 plus the part of slow ground round it. 0 turns this off.
    var homeDefence: Float

    /// Above 0, the builder gets trees on the way while the path ahead enters
    /// the range of a pillbox, as long as the tank and the forest tile are out of
    /// pillbox fire. The tank stops at the edge of the range until the builder
    /// is back.
    var treesNearRange: Float

    /// Above 0, the builder lays road before an attack on the slow and river
    /// tiles of the way out, up to this many tiles behind the firing spot: on the
    /// line away from the pillbox, where its shells push the tank, and on the two
    /// dodge headings. 0 turns this off.
    var retreatRoads: Float

    /// Above 0, an attack on a pillbox with a friendly pillbox next to it plans
    /// its walls through that pillbox first, from any side, and may clear a forest
    /// firing spot.
    var useBlockers: Float

    /// Above 0, the tank waits for the builder on the out-of-range tile nearest
    /// to its next job, when that tile is 2 tiles nearer than the planned one.
    var nearStaging: Float

    /// Above 0, the tank shoots down a blocker pillbox after the attack that
    /// used it, and picks it up again, unless the blocker stands near a friendly
    /// base.
    var retrieveBlockers: Float

    /// Above 0, a plain firing spot whose retreat to the nearest friendly base
    /// stays out of every hostile pillbox's range comes first.
    var safeRetreats: Float

    /// Above 0, the base-to-pillbox ratio puts a pillbox before a hostile base
    /// too, not only before a neutral one.
    var ratioHostile: Float

    /// Above 0, a tank that the base-to-pillbox ratio holds back from a base,
    /// and that lacks the armour or the shells for a pillbox, refuels first. At 0
    /// it goes on to the base.
    var ratioRefuel: Float

    /// Above 0, the shells that the tank keeps after it takes a hostile base,
    /// while a live hostile pillbox is left. A base that would take more waits.
    var hostileShellReserve: Float

    /// Above 0, the base-to-pillbox ratio counts the most bases that the player
    /// has held, not the bases that it holds now.
    var ratioPeak: Float

    /// The number of shells with which a tank can leave a base that has nothing
    /// more to give and act on its next goal.
    var goOnShells: Float

    /// Above 0, a tank on a base fills up to the maximum armour and shells,
    /// unless a damaged or dead pillbox waits for it.
    var fillToMax: Float

    /// Above 0, a tank with fewer trees than this makes a short trip to fill up
    /// with trees before its next goal, in games with opponents too.
    var treeRefill: Float

    /// Above 0, the robot asks every other player for an alliance at the start.
    /// Use this only in tests of alliances.
    var askAlliances: Float

    /// Above 0, wall plans may fire through forest that the tank cuts, at most this many
    /// tiles of it, and the forest that stays counts as walls.
    var forestLanes: Float

    /// Above 0, a tank with at least 20 armour goes back in behind walls on the pillbox
    /// it last attacked, at most this many times between fill-ups, instead of refuelling.
    var wallReturn: Float

    /// Above 0, a player who holds this many bases that 2 of its pillboxes cover keeps
    /// to their area: it takes only neutral bases near them, and shoots down enemy bases near them.
    var holdCore: Float

    /// The live friendly pillboxes within 4 tiles of a base that make it a held base
    /// for `holdCore`.
    var corePills: Float

    /// Above 10, a tank with an enemy in the game shoots walls on its path only with
    /// at least this many shells.
    var duelWallShells: Float

    /// Above the low-shell mark, a fight that the tank need not take starts only with
    /// more shells than this.
    var fightMinShells: Float

    /// The cost in ticks of 1 shell that a refuel base cannot give.
    var missedShellTicks: Float

    /// The cost in ticks of 1 armour that a refuel base cannot give.
    var missedArmourTicks: Float

    /// The extra tiles that a defended base costs in the choice of a refuel base, while
    /// the tank does not need a safe refuel.
    var reserveBaseTiles: Float

    /// The tiles by which a defended base counts as nearer in the choice of a refuel
    /// base, for a tank that needs a safe refuel while an enemy tank is near.
    var safeBaseBonus: Float

    /// When above 0, a pass controller drives each pass of a take on fast,
    /// open ground (see `NeuralTakePass`), and the brain plans no walls for a
    /// pillbox with an open lane. The default is 1.
    var takeNet: Float
    /// The armour below which the brain takes the tank back from the pass
    /// controller.
    var takeNetFloor: Float
    /// When 0, the brain plans no walls for a pillbox to which the tank has
    /// a fast, open lane (see `isOpenTakeLane`). The default is 1.
    var openLaneWalls: Float
    /// The armour at which the scripted pass leaves the pillbox.
    var takeNetLeave: Float
    /// The ticks before a shell lands on the tank at which the scripted pass
    /// turns aside and accelerates, to leave the line of the shell. When 0,
    /// the scripted pass does not dodge. The default is 10.
    var takeDodgeTicks: Float
    /// The angle in degrees between the heading of a dodging tank and the
    /// direction to the pillbox.
    var takeDodgeAngle: Float
    /// The score that the scripted choice adds to its options in a pass that
    /// a network drives. A lower value gives the network more control of the
    /// keys. The default is 1.
    var takeNetScripted: Float
    /// The ticks for which a steered pass holds each output of its network.
    /// The default is 5.
    var takeSteerHold: Float
    /// The largest change in degrees that a steered pass network makes to the
    /// bearing of the scripted pass. The default is 90.
    var takeSteerTurn: Float
    /// The output of a steered pass network, from 0 to 1, below which it does
    /// not change the scripted pass. The default is 0.1.
    var takeSteerDeadZone: Float
    /// When above 0, the scripted pass changes its drive to the one that
    /// makes the shells in flight miss by the most, when its own drive lets
    /// a shell hit. The default is 0.
    var takeDodgeModel: Float
    /// The angle in degrees between the heading of the scripted pass and the
    /// direction to the pillbox while the tank drives in from beyond
    /// `takeApproachDistance`, or 0 when the tank drives straight in. The
    /// default is 0.
    var takeApproachAngle: Float
    /// The distance in tiles from the pillbox beyond which the scripted pass
    /// drives in at `takeApproachAngle`. The default is 7.2.
    var takeApproachDistance: Float
    /// The hits on the pillbox after which the scripted pass leaves, or 0
    /// when it leaves only on the armour of the tank. The default is 0.
    var takePassHits: Float
    /// The distance in tiles from the pillbox at which the scripted pass
    /// turns away when it drives through without stopping, or 0 when it
    /// stops to fire. The default is 0.
    var takePassTurnDistance: Float
    /// The ticks before a shell lands at which a leaving scripted pass
    /// swerves, or 0 when it drives straight away. The default is 0.
    var takeLeaveDodgeTicks: Float
    /// The angle in degrees by which a leaving scripted pass swerves from
    /// the line away from the pillbox. The default is 60.
    var takeLeaveDodgeAngle: Float
    /// The ticks for which a leaving scripted pass holds a swerve once it
    /// starts, or 0 when it swerves only while a shell flies at it. The
    /// default is 0.
    var takeLeaveDodgeHold: Float
    /// When 1, the first sortie on an undamaged neutral pillbox fires without walls, as the
    /// Hardliner take does, while no enemy tank is near.
    var hardlinerFirst: Float

    /// When 1, after a sortie without walls the builder builds the walls for the next sortie
    /// while the pillbox cools, and the tank goes back in behind them.
    var coolWalls: Float

    /// The least armour with which the tank goes back in behind walls that the builder built
    /// while the pillbox cooled.
    var coolWallArmour: Float

    /// Above 0, Samhain's focus rule: a player who leads in bases and trails in pillboxes
    /// counts a raid on an enemy base as this many tiles nearer than a neutral base, and
    /// a player who leads in pillboxes and trails in bases counts a pillbox as this many
    /// tiles nearer than an enemy base.
    var focusTiles: Float

    /// The use of the learned chance of a pillbox hit (`PillHitModel`) in the
    /// danger of paths: 0 not at all, 1 in the expected cost of hits (with
    /// `hitCostPaths`), 2 for the fall of the danger with the distance.
    var learnedHits: Float

    /// The tiles that each pillbox that covers a base adds to the cost of the
    /// base in the choice of a base to take, for a tank with full armour.
    var baseCoverTiles: Float
    /// The tiles that each armour point of a hostile base adds to its cost in
    /// the choice of a base to take.
    var baseArmourTiles: Float
    /// The tiles by which a hostile base near the own area counts as nearer
    /// in the choice of a base to take.
    var nearAreaTiles: Float
    /// The tiles that each armour point of a pillbox adds to its cost in the
    /// choice of a pillbox to take.
    var pillArmourTiles: Float
    /// The tiles that each other live hostile pillbox that covers a pillbox
    /// adds to its cost in the choice of a pillbox to take.
    var pillCoverTiles: Float
    /// The tiles by which the weakened pillbox of the last attack counts as
    /// nearer in the choice of a pillbox to take.
    var unfinishedPillTiles: Float

    /// When 1, a tank that lacks the armour or the shells to attack a live hostile pillbox
    /// refuels before it looks at old places.
    var refuelForPills: Float

    /// The tiles by which a live pillbox that another player owns counts as
    /// nearer in the choice of a pillbox to take. 0 treats it as a neutral
    /// pillbox.
    var enemyPillTiles: Float

    /// When 1, a tank with an enemy in the game goes back to the live pillbox
    /// of another player that it attacked last, before bases and other
    /// pillboxes, until the pillbox falls. It refuels for it when it lacks the
    /// stock, and it does not leave the attack to defend or for a fight that it
    /// need not take. 0 turns this off.
    var besiegePills: Float

    /// When 1, a tank with an enemy in the game, a defended base and a spare
    /// carried pillbox puts the pillbox where a pillbox of the enemy stands
    /// between it and an enemy base, and makes it angry when an enemy tank
    /// comes near. 0 turns this off.
    var spikePills: Float

    /// The extra cost of a path tile next to a live hostile pillbox, in road
    /// tiles, for a tank with full armour. The cost falls toward the edge of
    /// the range, and it rises with the square of the armour that the tank
    /// lacks.
    var fireDanger: Float

    /// When 1, a tank in a hurry prices the fire on its path as a tank with
    /// full armour: when it drives to pick up a dead pillbox, or when an
    /// enemy tank chases it on its way to refuel. 0 turns this off.
    var hurries: Float

    /// When 1, dead, weak and damaged pillboxes come before every other goal
    /// of a free tank, by their value less the drive to them: a dead pillbox
    /// to pick up, a weak pillbox to finish, more so when it covers a dead
    /// one, and a damaged friendly pillbox to repair. 0 turns this off.
    var agenda: Float

    /// Above 0, a player with opponents plays in phases: it takes this many
    /// home bases near each other, covers them with pillboxes, and then
    /// expands. When a home base loses its cover, it covers the home again.
    var homeBases: Float
    /// The home bases that a live friendly pillbox must cover before the
    /// player expands.
    var homeCover: Float
    /// Above 0, the player stops covering the home after this many minutes,
    /// and expands for as long before it tries again.
    var secureMinutes: Float
    /// The minutes at the start of a game in phases in which every neutral
    /// base in reach comes before the pillboxes, also when the player holds
    /// `homeBases` bases already. 0 ends the settle phase at `homeBases`.
    var raceMinutes: Float
    /// The estimated armour of an enemy base at or below which the tank
    /// takes it while it covers the home, when no enemy tank is near the
    /// base. 0 is off.
    var cheapRaidArmour: Float
    /// The tiles within which the tank drives to such a base.
    var cheapRaidTiles: Float
    /// Above 0, the home grows by one base each time enough of it is
    /// covered, up to all the bases that the player holds. The player then
    /// goes on to cover the bases that it takes, and never stops.
    var growHome: Float
    /// The tiles that each tile of distance between an enemy base and the
    /// nearest home base adds to the cost of a quick raid, so that the border
    /// of the home moves outward base by base.
    var frontierTiles: Float
    /// The covered bases with which the player takes a carried pillbox
    /// forward: the builder puts it down beside an enemy base, and then the
    /// tank takes that base under its cover. 0 is off.
    var forwardPills: Float
    /// Above 0, a tank with the stocks for a pillbox attack takes a pillbox
    /// before a quick raid while it covers the home.
    var readyPillsFirst: Float
    /// Above 0, a tank that covers the home and lacks the stocks for a pillbox
    /// attack refuels only on a base that can fill it to those stocks, while such
    /// a base exists. 0 lets it go on from an empty base.
    var readyRefuel: Float
    /// A tank with fewer shells than this keeps away from the enemy tanks in its
    /// paths and in its choice of a base, and refuels before its other goals. A new
    /// tank has no shells in a tournament game. 0 is off.
    var emptyCare: Float
    /// The minutes in which the tank does not refuel under the fire of a pillbox at
    /// a base near which such fire killed it. 0 is off.
    var deadlyBaseMinutes: Float
    /// A tank that an enemy tank hunts retreats when the enemy can take this many
    /// hits more than the tank, and the way to a base costs less than its armour.
    /// 0 keeps it in the fight until its armour is low.
    var breakOffHits: Float
    /// A tank with few shells and much armour refuels at a friendly base that one
    /// calm pillbox covers, within this many tiles, when no safe base has shells for
    /// it. 0 is off.
    var calmRefuelTiles: Float
    /// The walls that the builder puts between a pillbox and a friendly base with
    /// stocks, so that a weak tank can refuel there. The tank does this when no
    /// safe base has stocks for it. 0 is off.
    var shelterWalls: Float
    /// The tiles by which a neutral pillbox that covers a friendly base counts as
    /// nearer in the choice of a pillbox to take, in games with opponents. Its
    /// capture opens the base for refuelling and gives a pillbox that can cover
    /// it. 0 is off.
    var opensBaseTiles: Float
    /// The tiles that each recent repair by its owner adds to the cost of a live
    /// pillbox of another player. An owner who repairs a pillbox undoes the shots
    /// on it. 0 is off.
    var repairedPillTiles: Float
    /// When 1, the race for bases (`raceMinutes`) ends when the player has seen
    /// every base and no neutral base is in reach. 0 also waits for unseen
    /// pillboxes.
    var raceEndsWithBases: Float
    /// When 1, a trip for trees goes on while the tank only crosses the range of a
    /// pillbox. 0 ends the trip there.
    var treeTripCrossing: Float
    /// When 1, a tank without the trees for walls does not attack a pillbox of
    /// another player that one short sortie cannot finish: it gets the trees, also
    /// from far forest, or chooses another goal. 0 attacks without walls.
    var wallTreesRequired: Float
    /// When 1, a tank with the stocks for a pillbox attack takes a neutral pillbox
    /// that covers a friendly base before a quick raid.
    var openingPillsFirst: Float
    /// When above 0, a tank that refuels under the fire of one calm pillbox stays
    /// on the base while the base gives armour faster than the pillbox takes it,
    /// whatever its armour is.
    var staysWhileGaining: Float
    /// When above 0, a tank that refuels under the fire of a pillbox stands still
    /// and does not dodge the shells: a base refuels only a tank that stands.
    var holdsBaseUnderFire: Float
    /// The shells below which the tank refuels before it raids a hostile base,
    /// when one of its bases has shells for it, or 0 for no such rule.
    var raidShells: Float
    /// The changes of owner in the last 5 minutes after which the tank leaves an
    /// enemy base alone, or 0 for no such rule.
    var contestedChanges: Float
    /// The extra cost in tiles of a base or a pillbox that an enemy tank is
    /// nearer to. A weak or dead pillbox does not cost more: the tank steals it.
    var enemyClaimTiles: Float

    /// Above 0, a live pillbox comes before an enemy base in the choice of a goal. A tank
    /// without the armour or the shells for a pillbox refuels for it, and does not raid.
    var pillsFirst: Float

    /// Above 0, the builder lays up to this many mines next to each enemy base that the
    /// tank passes, so that the enemy drives onto them when it refuels there.
    var mineEnemyBases: Float

    /// Above 0, the builder gets trees from forest next to the tank on the way until the
    /// tank has a full stock, and not only up to the tree budget.
    var greedyTrees: Float

    /// Above 0, a tank with fewer trees than this makes a trip for trees before it
    /// starts an attack on a live pillbox.
    var pillTreeStock: Float

    /// Above 0, a tank on a base that has nothing more to give drives to a base that can
    /// give, and waits only when no other base can.
    var leaveDrainedBases: Float

    /// Above 0, a live pillbox within this many tiles of a friendly base comes before an
    /// enemy base: it protects the base.
    var homePillTiles: Float

    /// Above 0, the trip for trees before a pillbox (`pillTreeStock`) goes only to forest
    /// that adds at most this many tiles to the drive to the pillbox, out of the range of
    /// hostile pillboxes. Without such forest the attack starts without the trip.
    var treeDetourTiles: Float

    /// Above 0, a refuel base with safe forest in the reach of the builder counts as this many tiles
    /// nearer while the tank has fewer trees than it gets on the way.
    var forestBaseTiles: Float

    /// Above 0, every attack on a live pillbox that the brain chooses from its scan first
    /// gets trees up to `pillTreeStock`, not only the attacks of the pillbox-first rules.
    /// After the trip the attack goes on.
    var treesBeforeAllPills: Float

    /// Above 0, the paths of a tank with few trees lead past forest in games with
    /// opponents too, so that the builder gets trees on the way.
    var pastTreesWithOpponents: Float

    /// Above 0, the trees that the tank keeps in stock before it knows what
    /// they are for (at least the tree budget). The builder gets trees on the
    /// way up to the stock, and the tank makes short trips to near forest.
    var treeStock: Float

    /// The greatest distance in tiles of the forest of a trip for the tree
    /// stock. With 0, the stock makes no trips.
    var treeStockTiles: Float

    /// Above 0, the builder chooses the forest for its harvest on the way by time: forest
    /// within this many tiles of the tank that it can cut while the tank drives on, without
    /// a wait of the tank.
    var aheadTreeReach: Float

    /// Above 0, the builder gets trees up to the most that the tank carries while the tank
    /// waits on a friendly base.
    var baseTreeFill: Float

    /// Above 0, the builder cuts forest within this many tiles of a friendly base only where
    /// the forest grows back soon, and cuts lone forest and edges near hostile bases first.
    var baseForestTiles: Float

    /// Above 0, the builder cuts the forest within this many tiles of a hostile base, and within
    /// half as many of forest that an enemy builder used, when the tank passes, whatever trees
    /// the tank has, so that the enemy has fewer trees there.
    var deforestTiles: Float

    /// The most mines that the builder lays to deny the enemy in a game: on the grass of
    /// forest that it cut near hostile bases, and on rubble next to hostile pillboxes, where
    /// an enemy builder may build. 0 turns this off.
    var denyMines: Float

    /// Above 0, the builder cuts the forest of the enemy and lays the mines that deny it only
    /// while the tank waits anyway: on a refuel, while a pillbox cools, and in the other
    /// waits of the tank.
    var deforestLulls: Float

    /// The values that the robot ships with.
    static let initial = TakeParameters(
        wallCount: 2, firingDistance: kMaxRange, spotDepth: 0.7, ceaseArmour: 15, ceaseMaxArmour: 30,
        alwaysWalls: 1, minArmour: 35, dodgeExit: 1, dodgeAngle: 15, exitAtWalls: 2,
        walledRetry: 1, fewerWalls: 1, fewerWallsInterval: 25, laneRoads: 1, shieldPickup: 1, laneTake: 1,
        burstHits: 3, burstDodgeAngle: 60, burstEarlyExit: 0, burstFinishShells: 3, burstRetryArmour: 20,
        burstRetryInterval: 25, minFireDistance: 5.5, driveOnPastPills: 1, pickupReach: 15, finishWeakPills: 1,
        finishReserve: 5, gateDistance: 7, keepWayOut: 1, fullRange: 1, driveThroughWalls: 1, dodgeKeepsSpeed: 0,
        riverRoads: 1, countWallShells: 1, rubbleRoads: 1, hitCostPaths: 0, deathCost: 150, dodgeTurns: 1,
        guardLead: 0, targetPathWeight: 1, heavyCoverShells: 16, pickupDrive: 30, riskyPickup: 0,
        urgentPlaceArmour: 10, hideArmour: -1, slowExitWalls: 1, basesFirst: 3, basesPerPill: 0.5,
        ratioWithOpponents: 0, slowEdgePrecision: 0, wallSpotsAllRound: 0, coolPartners: 1, finishCoolInterval: 30,
        roadUnderTank: 1, roadInPillRange: 1, treesInAttacks: 1, coolingWork: 1, fetchLandedBuilder: 1,
        paveSpots: 1, shooterFirst: 0, diagonalCorners: 1, wallSpotsFallback: 1, damagedPillsFirst: 1,
        topUpOnBase: 1, wallTreeStock: 1, forestSpots: 1, placeCarriedPills: 2, waitForWallBuilder: 1,
        slowCornerBrake: 1, repairTrips: 60, defendFromBuilders: 1, treeStops: 1, forestWallSpots: 0, riverSpots: 1,
        bridgeToWalls: 1, roadBehind: 1, bigWallPlans: 1, paveLane: 1, frequentRoads: 2, bridgePaths: 1,
        avoidMines: 1, fortMines: 12, fortMoat: 6, huntBuilders: 12, forestMines: 0, landingWork: 1,
        treeTripCandidates: 3, treeTripMaxCost: 100, hidingReach: 7, hidingLimit: 500, basePills: 2, pairPills: 3,
        mazeWalls: 2, forestShots: 3, huntCarriers: 14, huntReach: 10, clearCover: 12, burstMinArmour: 0,
        fastWayOut: 0, lastHitDanger: 500, calmCrossing: 1, routeMines: 0, coverDrives: 1, homeDefence: 2,
        treesNearRange: 0, retreatRoads: 3, useBlockers: 1, nearStaging: 1, retrieveBlockers: 1, safeRetreats: 1,
        ratioHostile: 1, ratioRefuel: 1, hostileShellReserve: 0, ratioPeak: 0, goOnShells: 10, fillToMax: 1,
        treeRefill: 0, askAlliances: 0, forestLanes: 4, wallReturn: 0, holdCore: 0, corePills: 2, duelWallShells: 0,
        fightMinShells: 0, missedShellTicks: 80, missedArmourTicks: 40, reserveBaseTiles: 20, safeBaseBonus: 0,
        takeNet: 1, takeNetFloor: 10, openLaneWalls: 1, takeNetLeave: 35, takeDodgeTicks: 10, takeDodgeAngle: 90,
        takeNetScripted: 1, takeSteerHold: 5, takeSteerTurn: 90, takeSteerDeadZone: 0.1, takeDodgeModel: 0,
        takeApproachAngle: 0, takeApproachDistance: 7.2, takePassHits: 0, takePassTurnDistance: 0,
        takeLeaveDodgeTicks: 0, takeLeaveDodgeAngle: 60, takeLeaveDodgeHold: 0, hardlinerFirst: 0, coolWalls: 0,
        coolWallArmour: 15, focusTiles: 20, learnedHits: 0, baseCoverTiles: 40, baseArmourTiles: 0.5,
        nearAreaTiles: 15, pillArmourTiles: 2, pillCoverTiles: 40, unfinishedPillTiles: 30, refuelForPills: 0,
        enemyPillTiles: 0, besiegePills: 0, spikePills: 1, fireDanger: 2, hurries: 0, agenda: 1, homeBases: 3,
        homeCover: 3, secureMinutes: 0, raceMinutes: 10, cheapRaidArmour: 90, cheapRaidTiles: 80, growHome: 1,
        frontierTiles: 0.5, forwardPills: 2, readyPillsFirst: 0, readyRefuel: 1, emptyCare: 10,
        deadlyBaseMinutes: 5, breakOffHits: 0, calmRefuelTiles: 30, shelterWalls: 2, opensBaseTiles: 40,
        repairedPillTiles: 40, raceEndsWithBases: 1, treeTripCrossing: 1, wallTreesRequired: 1,
        openingPillsFirst: 1, staysWhileGaining: 1, holdsBaseUnderFire: 1, raidShells: 20, contestedChanges: 3,
        enemyClaimTiles: 30, pillsFirst: 0, mineEnemyBases: 3, greedyTrees: 1, pillTreeStock: 24,
        leaveDrainedBases: 1, homePillTiles: 0, treeDetourTiles: 6, forestBaseTiles: 5, treesBeforeAllPills: 1,
        pastTreesWithOpponents: 1, treeStock: 32, treeStockTiles: 10, aheadTreeReach: 5, baseTreeFill: 1,
        baseForestTiles: 8, deforestTiles: 10, denyMines: 20, deforestLulls: 1)

    /// The names of the values in the JSON file of a tuning build.
    static let fields: [(name: String, path: WritableKeyPath<TakeParameters, Float>)] = [
        ("wallCount", \.wallCount), ("firingDistance", \.firingDistance), ("spotDepth", \.spotDepth),
        ("ceaseArmour", \.ceaseArmour), ("ceaseMaxArmour", \.ceaseMaxArmour),
        ("alwaysWalls", \.alwaysWalls), ("minArmour", \.minArmour),
        ("dodgeExit", \.dodgeExit), ("dodgeAngle", \.dodgeAngle), ("exitAtWalls", \.exitAtWalls),
        ("walledRetry", \.walledRetry), ("fewerWalls", \.fewerWalls), ("fewerWallsInterval", \.fewerWallsInterval),
        ("laneRoads", \.laneRoads), ("shieldPickup", \.shieldPickup), ("laneTake", \.laneTake),
        ("burstHits", \.burstHits), ("burstDodgeAngle", \.burstDodgeAngle),
        ("burstFinishShells", \.burstFinishShells),
        ("burstEarlyExit", \.burstEarlyExit), ("burstRetryArmour", \.burstRetryArmour),
        ("burstRetryInterval", \.burstRetryInterval),
        ("minFireDistance", \.minFireDistance), ("driveOnPastPills", \.driveOnPastPills),
        ("gateDistance", \.gateDistance),
        ("pickupReach", \.pickupReach), ("finishWeakPills", \.finishWeakPills), ("finishReserve", \.finishReserve),
        ("keepWayOut", \.keepWayOut),
        ("fullRange", \.fullRange), ("driveThroughWalls", \.driveThroughWalls),
        ("dodgeKeepsSpeed", \.dodgeKeepsSpeed), ("riverRoads", \.riverRoads), ("countWallShells", \.countWallShells),
        ("rubbleRoads", \.rubbleRoads), ("hitCostPaths", \.hitCostPaths), ("deathCost", \.deathCost),
        ("dodgeTurns", \.dodgeTurns), ("guardLead", \.guardLead), ("targetPathWeight", \.targetPathWeight),
        ("heavyCoverShells", \.heavyCoverShells),
        ("pickupDrive", \.pickupDrive), ("riskyPickup", \.riskyPickup), ("urgentPlaceArmour", \.urgentPlaceArmour),
        ("hideArmour", \.hideArmour), ("slowExitWalls", \.slowExitWalls), ("basesFirst", \.basesFirst),
        ("basesPerPill", \.basesPerPill), ("ratioWithOpponents", \.ratioWithOpponents),
        ("slowEdgePrecision", \.slowEdgePrecision), ("wallSpotsAllRound", \.wallSpotsAllRound),
        ("coolPartners", \.coolPartners), ("finishCoolInterval", \.finishCoolInterval),
        ("roadUnderTank", \.roadUnderTank), ("roadInPillRange", \.roadInPillRange),
        ("treesInAttacks", \.treesInAttacks), ("coolingWork", \.coolingWork),
        ("fetchLandedBuilder", \.fetchLandedBuilder), ("paveSpots", \.paveSpots), ("shooterFirst", \.shooterFirst),
        ("diagonalCorners", \.diagonalCorners), ("wallSpotsFallback", \.wallSpotsFallback),
        ("damagedPillsFirst", \.damagedPillsFirst), ("topUpOnBase", \.topUpOnBase),
        ("wallTreeStock", \.wallTreeStock), ("forestSpots", \.forestSpots),
        ("placeCarriedPills", \.placeCarriedPills), ("waitForWallBuilder", \.waitForWallBuilder),
        ("slowCornerBrake", \.slowCornerBrake), ("repairTrips", \.repairTrips),
        ("defendFromBuilders", \.defendFromBuilders), ("treeStops", \.treeStops),
        ("forestWallSpots", \.forestWallSpots), ("riverSpots", \.riverSpots), ("bridgeToWalls", \.bridgeToWalls),
        ("roadBehind", \.roadBehind), ("bigWallPlans", \.bigWallPlans), ("paveLane", \.paveLane),
        ("frequentRoads", \.frequentRoads), ("bridgePaths", \.bridgePaths), ("avoidMines", \.avoidMines),
        ("fortMines", \.fortMines), ("fortMoat", \.fortMoat), ("huntBuilders", \.huntBuilders),
        ("forestMines", \.forestMines), ("landingWork", \.landingWork),
        ("treeTripCandidates", \.treeTripCandidates), ("treeTripMaxCost", \.treeTripMaxCost),
        ("hidingReach", \.hidingReach), ("hidingLimit", \.hidingLimit), ("basePills", \.basePills),
        ("pairPills", \.pairPills), ("mazeWalls", \.mazeWalls), ("forestShots", \.forestShots),
        ("huntCarriers", \.huntCarriers), ("huntReach", \.huntReach), ("clearCover", \.clearCover),
        ("burstMinArmour", \.burstMinArmour), ("fastWayOut", \.fastWayOut), ("lastHitDanger", \.lastHitDanger),
        ("calmCrossing", \.calmCrossing), ("routeMines", \.routeMines), ("coverDrives", \.coverDrives),
        ("homeDefence", \.homeDefence), ("treesNearRange", \.treesNearRange), ("retreatRoads", \.retreatRoads),
        ("useBlockers", \.useBlockers), ("nearStaging", \.nearStaging), ("retrieveBlockers", \.retrieveBlockers),
        ("safeRetreats", \.safeRetreats), ("ratioHostile", \.ratioHostile), ("ratioRefuel", \.ratioRefuel),
        ("hostileShellReserve", \.hostileShellReserve), ("ratioPeak", \.ratioPeak), ("goOnShells", \.goOnShells),
        ("fillToMax", \.fillToMax), ("treeRefill", \.treeRefill), ("askAlliances", \.askAlliances),
        ("forestLanes", \.forestLanes), ("wallReturn", \.wallReturn), ("holdCore", \.holdCore),
        ("corePills", \.corePills), ("duelWallShells", \.duelWallShells), ("fightMinShells", \.fightMinShells),
        ("missedShellTicks", \.missedShellTicks), ("missedArmourTicks", \.missedArmourTicks),
        ("reserveBaseTiles", \.reserveBaseTiles), ("safeBaseBonus", \.safeBaseBonus), ("takeNet", \.takeNet),
        ("takeNetFloor", \.takeNetFloor), ("openLaneWalls", \.openLaneWalls), ("takeNetLeave", \.takeNetLeave),
        ("takeDodgeTicks", \.takeDodgeTicks), ("takeDodgeAngle", \.takeDodgeAngle),
        ("takeNetScripted", \.takeNetScripted), ("takeSteerHold", \.takeSteerHold),
        ("takeSteerTurn", \.takeSteerTurn), ("takeSteerDeadZone", \.takeSteerDeadZone),
        ("takeDodgeModel", \.takeDodgeModel), ("takeApproachAngle", \.takeApproachAngle),
        ("takeApproachDistance", \.takeApproachDistance), ("takePassHits", \.takePassHits),
        ("takePassTurnDistance", \.takePassTurnDistance), ("takeLeaveDodgeTicks", \.takeLeaveDodgeTicks),
        ("takeLeaveDodgeAngle", \.takeLeaveDodgeAngle), ("takeLeaveDodgeHold", \.takeLeaveDodgeHold),
        ("hardlinerFirst", \.hardlinerFirst), ("coolWalls", \.coolWalls), ("coolWallArmour", \.coolWallArmour),
        ("focusTiles", \.focusTiles), ("learnedHits", \.learnedHits), ("baseCoverTiles", \.baseCoverTiles),
        ("baseArmourTiles", \.baseArmourTiles), ("nearAreaTiles", \.nearAreaTiles),
        ("pillArmourTiles", \.pillArmourTiles), ("pillCoverTiles", \.pillCoverTiles),
        ("unfinishedPillTiles", \.unfinishedPillTiles), ("refuelForPills", \.refuelForPills),
        ("enemyPillTiles", \.enemyPillTiles), ("besiegePills", \.besiegePills), ("pillsFirst", \.pillsFirst),
        ("mineEnemyBases", \.mineEnemyBases), ("greedyTrees", \.greedyTrees), ("pillTreeStock", \.pillTreeStock),
        ("spikePills", \.spikePills), ("fireDanger", \.fireDanger), ("hurries", \.hurries), ("agenda", \.agenda),
        ("homeBases", \.homeBases), ("homeCover", \.homeCover), ("secureMinutes", \.secureMinutes),
        ("raceMinutes", \.raceMinutes),
        ("cheapRaidArmour", \.cheapRaidArmour), ("cheapRaidTiles", \.cheapRaidTiles), ("growHome", \.growHome),
        ("frontierTiles", \.frontierTiles), ("forwardPills", \.forwardPills),
        ("readyPillsFirst", \.readyPillsFirst), ("readyRefuel", \.readyRefuel), ("emptyCare", \.emptyCare),
        ("deadlyBaseMinutes", \.deadlyBaseMinutes), ("breakOffHits", \.breakOffHits),
        ("calmRefuelTiles", \.calmRefuelTiles), ("shelterWalls", \.shelterWalls),
        ("opensBaseTiles", \.opensBaseTiles), ("repairedPillTiles", \.repairedPillTiles),
        ("raceEndsWithBases", \.raceEndsWithBases), ("treeTripCrossing", \.treeTripCrossing),
        ("wallTreesRequired", \.wallTreesRequired), ("openingPillsFirst", \.openingPillsFirst),
        ("staysWhileGaining", \.staysWhileGaining), ("holdsBaseUnderFire", \.holdsBaseUnderFire),
        ("raidShells", \.raidShells), ("contestedChanges", \.contestedChanges),
        ("enemyClaimTiles", \.enemyClaimTiles), ("leaveDrainedBases", \.leaveDrainedBases),
        ("homePillTiles", \.homePillTiles), ("treeDetourTiles", \.treeDetourTiles),
        ("forestBaseTiles", \.forestBaseTiles), ("treesBeforeAllPills", \.treesBeforeAllPills),
        ("pastTreesWithOpponents", \.pastTreesWithOpponents), ("treeStock", \.treeStock),
        ("treeStockTiles", \.treeStockTiles), ("aheadTreeReach", \.aheadTreeReach),
        ("baseTreeFill", \.baseTreeFill), ("baseForestTiles", \.baseForestTiles),
        ("deforestTiles", \.deforestTiles), ("denyMines", \.denyMines), ("deforestLulls", \.deforestLulls),
    ]

    /// The values of this process: `initial`, with the changes from a JSON
    /// file in a tuning build (see `overridden()`).
    static let active = TakeParameters.initial.overridden()

    /// Returns these values, or in a tuning build the values with the changes
    /// from the JSON file that the environment variable `XBTAKEPARAMS` names.
    /// A robot without the compilation condition `FIGHT_TUNING` returns these
    /// values and reads no file.
    func overridden() -> TakeParameters {
        #if FIGHT_TUNING
        guard let path = ProcessInfo.processInfo.environment["XBTAKEPARAMS"],
              let data = FileManager.default.contents(atPath: path),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Double] else { return self }
        var result = self
        for (name, value) in object {
            guard let field = Self.fields.first(where: { $0.name == name }) else {
                NSLog("[Brain] Unknown take parameter %@", name)
                continue
            }
            result[keyPath: field.path] = Float(value)
        }
        return result
        #else
        return self
        #endif
    }
}
