//
//  Parameters+Builder.swift
//  Travis
//
//  The parameters of the builder: trees, roads and landing tiles.
//

import Foundation

/// The supply of trees, and the forest that the builder cuts.
final class TreeParameters {
    /// True when the builder takes the forest that it reaches first, and the
    /// regrowth of the forest only decides between tiles about as far away.
    @Parameter var nearestTreesFirst = true
    /// True when the builder fills the tank up with trees while the tank waits
    /// for a pillbox to cool, behind walls too.
    @Parameter var fillsWhileWaiting = true
    /// Below this number of trees, a tank that passes forest stops there, and the
    /// builder gets trees up to `forestStopFill`. 0 never stops.
    @Parameter var forestStopTrees: Float = 16
    /// The trees with which the tank drives on after a stop at forest.
    @Parameter var forestStopFill: Float = 28
    /// True when the builder gets trees on the way to a pillbox.
    @Parameter var treesInAttacks = true
    /// True when a trip for trees for the walls of a pillbox attack may go to
    /// forest near the pillbox, which is on the way.
    @Parameter var treeStops = true
    /// The number of the nearest forest tiles that a trip for trees plans paths
    /// to.
    @Parameter var treeTripCandidates: Float = 3
    /// The highest path cost of a trip for trees, except a trip of a tank with
    /// nothing else to do.
    @Parameter var treeTripMaxCost: Float = 100
    /// True when a trip for trees goes on while the tank only crosses the range of
    /// a pillbox. Otherwise the trip ends there.
    @Parameter var treeTripCrossing = true
    /// True when the builder gets trees from forest next to the tank on the way
    /// until the tank has a full stock, and not only up to the tree budget.
    @Parameter var greedyTrees = true
    /// Above 0, a tank with fewer trees than this makes a trip for trees before it
    /// starts an attack on a live pillbox.
    @Parameter var pillTreeStock: Float = 24
    /// Above 0, the trip for trees before a pillbox (`pillTreeStock`) goes only to
    /// forest that adds at most this many tiles to the drive to the pillbox, out
    /// of the range of hostile pillboxes. Without such forest the attack starts
    /// without the trip.
    @Parameter var treeDetourTiles: Float = 6
    /// Above 0, a refuel base with safe forest in the reach of the builder counts
    /// as this many tiles nearer while the tank has fewer trees than it gets on
    /// the way.
    @Parameter var forestBaseTiles: Float = 5
    /// True when every attack on a live pillbox that the brain chooses from its
    /// scan first gets trees up to `pillTreeStock`, not only the attacks of the
    /// pillbox-first rules. After the trip the attack goes on.
    @Parameter var treesBeforeAllPills = true
    /// True when the paths of a tank with few trees lead past forest in games with
    /// opponents too, so that the builder gets trees on the way.
    @Parameter var pastTreesWithOpponents = true
    /// Above 0, the trees that the tank keeps in stock before it knows what they
    /// are for (at least the tree budget). The builder gets trees on the way up to
    /// the stock, and the tank makes short trips to near forest.
    @Parameter var treeStock: Float = 32
    /// The greatest distance in tiles of the forest of a trip for the tree stock.
    /// With 0, the stock makes no trips.
    @Parameter var treeStockTiles: Float = 10
    /// The trees below which the tank goes farther for more. Enough to take one
    /// pillbox: its walls, some road, and the trees to put it down at a base. A
    /// tank without them carries the pillbox round, and a death drops it.
    @Parameter var scarceTrees: Float = 14
    /// As `treeStockTiles`, for a tank with fewer than `scarceTrees`.
    @Parameter var scarceTreeTiles: Float = 40
    /// Above 0, the builder chooses the forest for its harvest on the way by time:
    /// forest within this many tiles of the tank that it can cut while the tank
    /// drives on, without a wait of the tank.
    @Parameter var aheadTreeReach: Float = 5
    /// True when the builder gets trees up to the most that the tank carries while
    /// the tank waits on a friendly base.
    @Parameter var baseTreeFill = true
    /// Above 0, the builder cuts forest within this many tiles of a friendly base
    /// only where the forest grows back soon, and cuts lone forest and edges near
    /// hostile bases first.
    @Parameter var baseForestTiles: Float = 8
    /// Above 0, the builder cuts the forest within this many tiles of a hostile
    /// base, and within half as many of forest that an enemy builder used, when
    /// the tank passes, whatever trees the tank has, so that the enemy has fewer
    /// trees there.
    @Parameter var deforestTiles: Float = 10
    /// The most mines that the builder lays to deny the enemy in a game: on the
    /// grass of forest that it cut near hostile bases, and on rubble next to
    /// hostile pillboxes, where an enemy builder may build. 0 turns this off.
    @Parameter var denyMines: Float = 20
    /// True when the builder cuts the forest of the enemy and lays the mines that
    /// deny it only while the tank waits anyway: on a refuel, while a pillbox
    /// cools, and in the other waits of the tank.
    @Parameter var deforestLulls = true

    // MARK: Experiments

    /// True when the builder gets trees on the way while the path ahead enters the
    /// range of a pillbox, as long as the tank and the forest tile are out of
    /// pillbox fire. The tank stops at the edge of the range until the builder is
    /// back.
    @Experiment var treesNearRange = false
    /// Above 0, a tank with fewer trees than this makes a short trip to fill up
    /// with trees before its next goal, in games with opponents too.
    @Experiment var treeRefill: Float = 0
}

/// The roads that the builder lays.
final class RoadParameters {
    /// True when the builder first lays road on the slow tiles of the lane from
    /// the firing spot to the waiting tile, so that the tank drives in and out
    /// fast.
    @Parameter var laneRoads = true
    /// True when the builder lays road on a river tile on the path ahead.
    @Parameter var riverRoads = true
    /// True when the tank drives on to the bank while its builder lays a road
    /// on the water ahead, and brakes only to stop there.
    @Parameter var drivesToBridges = true
    /// 1 makes the builder lay road on a rubble tile on the path ahead while the
    /// tank drives on; 2 also makes the tank wait for the road; 0 lays no road on
    /// rubble.
    @Parameter var rubbleRoads: Float = 1
    /// True when a slow tank on a river tile has the builder lay a road on its own
    /// tile.
    @Parameter var roadUnderTank = true
    /// True when the builder lays roads in the range of a pillbox while the tank
    /// is not under fire.
    @Parameter var roadInPillRange = true
    /// True when the builder lays road on a firing spot on slow ground.
    @Parameter var paveSpots = true
    /// True when river tiles behind a firing spot do not rule it out: the builder
    /// lays road on them, so that the tank can back away over land.
    @Parameter var roadBehind = true
    /// True when before a plain attack the builder lays road on the slow and river
    /// tiles of the path in the pillbox's range, so that the tank drives in and
    /// out fast.
    @Parameter var paveLane = true
    /// Above 0, the road ahead goes on rubble and swamp only when the tile is in a
    /// pillbox's range, or when the tank crossed it at least this many times
    /// before. River tiles always get the road.
    @Parameter var frequentRoads: Float = 2
    /// True when a path counts a river tile as a road with a wait while the
    /// builder can lay road on it: the tank has the trees, or forest is near to
    /// get them on the way. The tank then does not drive far round water.
    @Parameter var bridgePaths = true
    /// True when the builder lays the roads of the path on every drive, also on
    /// one that does not shoot walls.
    @Parameter var roadsOnAllDrives = true
    /// True when a tank in river water without a boat gets a road under it, and
    /// does not wait in the water when it cannot.
    @Parameter var leaveWater = true
    /// Above 0, the builder lays road before an attack on the slow and river tiles
    /// of the way out, up to this many tiles behind the firing spot: on the line
    /// away from the pillbox, where its shells push the tank, and on the two dodge
    /// headings. 0 turns this off.
    @Parameter var retreatRoads: Float = 3
}

/// The own builder, and the landing tiles of builders.
final class BuilderParameters {
    /// True when the tank drives to a new builder that lands by parachute.
    @Parameter var fetchLandedBuilder = true
    /// True when a free tank drives to the landing tile of its new builder in time
    /// for the landing.
    @Parameter var meetsParachute = true
    /// True when the tank fetches a builder that is cut off from it in the range
    /// of a hostile pillbox: it meets the builder out of range.
    @Parameter var fetchStrandedBuilder = true
    /// True when the tank opens a way to the landing tile of its own builder after
    /// a death, when walls close it in, and the builder walls in the landing tile
    /// of an enemy builder that the tank killed.
    @Parameter var landingWork = true
}
