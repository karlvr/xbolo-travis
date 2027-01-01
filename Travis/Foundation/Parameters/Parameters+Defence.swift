//
//  Parameters+Defence.swift
//  Travis
//
//  The parameters of forts and fights.
//

import Foundation

/// The friendly pillboxes: their places, their repair and their defence.
final class FortParameters {
    /// Above 0, the tank drives near a badly damaged friendly pillbox within this
    /// many tiles so that the builder can repair it.
    @Parameter var repairTrips: Float = 60
    /// True when the builder repairs a damaged friendly pillbox near the tank in
    /// every posture, also in the range of a hostile pillbox. Pillboxes fire at
    /// tanks only.
    @Parameter var repairsBlockers = true
    /// True when the builder stays in the tank while shells land on its way: the
    /// shells in flight, and the next shells of the pillboxes that fire at the tank.
    @Parameter var predictsPillFire = true
    /// True when the tank attacks an enemy pillbox that covers a friendly base
    /// before other work, and does not stand in its fire to defend.
    @Parameter var clearsIntruders = true
    /// True when each friendly base near the tank gets a first pillbox before
    /// another base gets a second one.
    @Parameter var coversEachBase = true
    /// True when the builder avoids only the mines that the player sees or
    /// suspects, in a game that hides the mines of other players. Without it, the
    /// builder works only where the tank drove in the last minute.
    @Parameter var trustsSeenMines = true
    /// Above 0, the builder repairs a friendly pillbox within this many tiles of
    /// the tank also with an enemy tank near, when that tank is not very near.
    @Parameter var closeRepairTiles: Float = 3
    /// True when an enemy builder near a friendly pillbox or a defended base is a
    /// threat to defend against, as an enemy tank is.
    @Parameter var defendFromBuilders = true
    /// The most mines that the builder lays round a fort base, on tiles that the
    /// tank does not use, while the tank waits there and other players are in the
    /// game: first on the tiles from which an attacker shoots or walls the
    /// pillboxes of the fort. 0 turns this off.
    @Parameter var fortMines: Float = 12
    /// The most tiles next to water that the tank digs to river round a fort base,
    /// while it waits there and other players are in the game: the builder lays a
    /// mine, the tank shoots it to a crater, and the water floods the crater. 0
    /// turns this off.
    @Parameter var fortMoat: Float = 6
    /// The fewest friendly pillboxes that the builder puts round a base.
    @Parameter var basePills: Float = 2
    /// The friendly pillboxes that the builder puts round two friendly bases
    /// within `pairBaseDistance` tiles of each other, counted together. 0 turns
    /// this off.
    @Parameter var pairPills: Float = 3
    /// Above 0, the distance in tiles within which the tank shoots a wall that an
    /// attacker could fire from behind at a friendly pillbox, while other players
    /// are in the game, and the builder lays a mine on the rubble. 0 turns this
    /// off.
    @Parameter var clearCover: Float = 12
    /// True when the tank shoots such a wall only with the shells for a pillbox
    /// attack left after it, unless an enemy tank is near the pillbox.
    @Parameter var coverKeepsShells = true
    /// True when the tank drives to a tile from which it can shoot a wall that is
    /// cover against a friendly pillbox, when it cannot shoot the wall from where
    /// it is.
    @Parameter var coverDrives = true
    /// Above 0, the tank drives home to a friendly pillbox when enemies build
    /// walls and roads near it: a wall counts 2 and a road 1, and the tank goes
    /// when they come to this value times the friendly pillboxes near it, times 1
    /// plus the part of slow ground round it. 0 turns this off.
    @Parameter var homeDefence: Float = 2
    /// Above 0, the builder lays up to this many mines next to each enemy base
    /// that the tank passes, so that the enemy drives onto them when it refuels
    /// there.
    @Parameter var mineEnemyBases: Float = 3

    // MARK: Experiments

    /// True when the fort mines also go on forest near the fort. A builder that
    /// takes the trees of a mined forest gets them, and the mine stays on the
    /// grass, without a blast.
    @Experiment var forestMines = false
    /// The most mines that the builder lays on tiles that enemy tanks cross often
    /// and the tank does not cross, in games with other players. 0 turns this off.
    @Experiment var routeMines: Float = 0
}

/// The fights with other tanks and their builders, and the alliances.
final class FightChoiceParameters {
    /// True when the path of a tank that flees from an enemy tank counts deep forest
    /// as safe from that tank, because the forest hides the tank.
    @Parameter var escapesThroughForest = true
    /// True when the tank shoots a neutral pillbox while an enemy tank is nearer to
    /// it, so that the pillbox fires fast at the enemy.
    @Parameter var luresWithNeutralPills = true
    /// True when the tank leaves the range of a hot pillbox that it does not attack
    /// as soon as that pillbox can fire at it.
    @Parameter var leavesHotFire = true
    /// The armour at or below which a hunted tank hides in forest also when it
    /// does not retreat to a far base. Below 0, it does not.
    @Parameter var hideArmour: Float = -1
    /// The distance in tiles within which the tank drives toward an enemy builder
    /// to shoot it, from travel. A builder that works near a friendly pillbox
    /// comes first. 0 turns this off: the tank then shoots only a builder that
    /// comes within 8 tiles.
    @Parameter var huntBuilders: Float = 12
    /// The distance in tiles within which a hunted tank looks for deep forest.
    @Parameter var hidingReach: Float = 7
    /// The steps after which a hiding tank leaves its place whatever the enemy
    /// does.
    @Parameter var hidingLimit: Float = 500
    /// Above 0, the seconds after an enemy tank in a fight goes out of sight in
    /// forest in which the tank fires at the point where it went, while it keeps
    /// the shells to kill that tank. 0 turns this off.
    @Parameter var forestShots: Float = 3
    /// Above 0, the distance in tiles within which the tank fights an enemy tank
    /// that carries pillboxes. 0 turns this off.
    @Parameter var huntCarriers: Float = 14
    /// Above 0, the distance in tiles within which the tank of the standard play
    /// style fights an enemy tank, in place of the distance of the style.
    @Parameter var huntReach: Float = 10
    /// True when a tank leaves its attack on a live pillbox as soon as an enemy tank
    /// hits it, unless a few more shells kill the pillbox.
    @Parameter var leavesPillsUnderTankFire = true
    /// True when the tank attacks the pillboxes and the tank of an enemy whose
    /// builder is dead before other work.
    @Parameter var usesBuilderDeaths = true
    /// True when a tile where an enemy builder worked without a visible result
    /// counts as mined.
    @Parameter var notesEnemyMines = true
    /// True when an enemy tank in forest counts as seen at the place where its
    /// builder left it or went back into it.
    @Parameter var findsHiddenTanks = true

    // MARK: Experiments

    /// True when the tank leaves the range of each hostile pillbox that fires at it
    /// during a fight with an enemy tank, and then fights on.
    @Experiment var leavesPillsToFight = false
    /// True when the tank does not start a fight that it need not take while a
    /// hostile pillbox can fire at it.
    @Experiment var avoidsFightsInPillFire = false
    /// Above 0, the tank does not start a fight that it need not take when the
    /// enemy tank can take at least this many hits more. 0 turns this off. A tank
    /// that carries pillboxes or lost its builder is worth the risk.
    @Experiment var declineHits: Float = 0
    /// The distance in tiles within which a tank that declines a fight goes to a
    /// base to refuel. 0 lets it go on with its goal.
    @Experiment var declineRefuelTiles: Float = 0
    /// True when the robot asks every other player for an alliance at the start.
    /// Use this only in tests of alliances.
    @Experiment var askAlliances = false
    /// Above 10, a tank with an enemy in the game shoots walls on its path only
    /// with at least this many shells.
    @Experiment var duelWallShells: Float = 0
    /// Above the low-shell mark, a fight that the tank need not take starts only
    /// with more shells than this.
    @Experiment var fightMinShells: Float = 0

    /// A tank in a fight with an enemy tank retreats, at the highest retreat armour
    /// or less, when the enemy can take this many hits more than the tank, and the
    /// way to a base costs less than its armour. 0 keeps it in the fight until its
    /// armour is low.
    @Experiment var breakOffHits: Float = 0
}
