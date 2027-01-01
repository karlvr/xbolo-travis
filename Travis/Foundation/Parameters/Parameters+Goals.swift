//
//  Parameters+Goals.swift
//  Travis
//
//  The parameters of the goals, the bases and the refuel.
//

import Foundation

/// The order of the goals, and the phases of the game.
final class GoalParameters {
    /// The bases that the player takes before its first pillbox.
    @Parameter var basesFirst: Float = 3
    /// The bases that the player may take for each pillbox that it holds. Below 0,
    /// bases always come before pillboxes.
    @Parameter var basesPerPill: Float = 0.5
    /// True when the base-to-pillbox ratio puts a pillbox before a hostile base
    /// too, not only before a neutral one.
    @Parameter var ratioHostile = true
    /// True when a tank that the base-to-pillbox ratio holds back from a base, and
    /// that lacks the armour or the shells for a pillbox, refuels first, instead
    /// of going on to the base.
    @Parameter var ratioRefuel = true
    /// Above 0, Samhain's focus rule: a player who leads in bases and trails in
    /// pillboxes counts a raid on an enemy base as this many tiles nearer than a
    /// neutral base, and a player who leads in pillboxes and trails in bases
    /// counts a pillbox as this many tiles nearer than an enemy base.
    @Parameter var focusTiles: Float = 20
    /// True when a tank with an enemy in the game, a defended base and a spare
    /// carried pillbox puts the pillbox where a pillbox of the enemy stands
    /// between it and an enemy base, and makes it angry when an enemy tank comes
    /// near.
    @Parameter var spikePills = true
    /// True when dead, weak and damaged pillboxes come before every other goal of
    /// a free tank, by their value less the drive to them: a dead pillbox to pick
    /// up, a weak pillbox to finish, more so when it covers a dead one, and a
    /// damaged friendly pillbox to repair.
    @Parameter var agenda = true
    /// True when, against an opponent, a known pillbox that the tank can take comes
    /// before a search for pillboxes that the player has not seen.
    @Parameter var pillsBeforeSearch = true
    /// Above 0, a player with opponents plays in phases: it takes this many home
    /// bases near each other, covers them with pillboxes, and then expands. When a
    /// home base loses its cover, it covers the home again.
    @Parameter var homeBases: Float = 3
    /// The home bases that a live friendly pillbox must cover before the player
    /// expands.
    @Parameter var homeCover: Float = 3
    /// Above 0, the player stops covering the home after this many minutes, and
    /// expands for as long before it tries again.
    @Parameter var secureMinutes: Float = 0
    /// The minutes at the start of a game in phases in which every neutral base in
    /// reach comes before the pillboxes, also when the player holds `homeBases`
    /// bases already. 0 ends the settle phase at `homeBases`.
    @Parameter var raceMinutes: Float = 10
    /// True when the home grows by one base each time enough of it is covered, up
    /// to all the bases that the player holds. The player then goes on to cover
    /// the bases that it takes, and never stops.
    @Parameter var growHome = true
    /// The tiles that each tile of distance between an enemy base and the nearest
    /// home base adds to the cost of a quick raid, so that the border of the home
    /// moves outward base by base.
    @Parameter var frontierTiles: Float = 0.5
    /// The covered bases with which the player takes a carried pillbox forward:
    /// the builder puts it down beside an enemy base, and then the tank takes that
    /// base under its cover. 0 is off.
    @Parameter var forwardPills: Float = 2
    /// True when a tank that covers the home and lacks the stocks for a pillbox
    /// attack refuels only on a base that can fill it to those stocks, while such
    /// a base exists. Otherwise it may go on from an empty base.
    @Parameter var readyRefuel = true
    /// True when the race for bases (`raceMinutes`) ends when the player has seen
    /// every base and no neutral base is in reach. Otherwise the race also waits
    /// for unseen pillboxes.
    @Parameter var raceEndsWithBases = true
    /// True when a tank with the stocks for a pillbox attack takes a neutral
    /// pillbox that covers a friendly base before a quick raid.
    @Parameter var openingPillsFirst = true
    /// The changes of owner in the last 5 minutes after which the tank leaves an
    /// enemy base alone, or 0 for no such rule.
    @Parameter var contestedChanges: Float = 3
    /// The extra cost in tiles of a base or a pillbox that an enemy tank is nearer
    /// to. A weak or dead pillbox does not cost more: the tank steals it.
    @Parameter var enemyClaimTiles: Float = 30

    // MARK: Experiments

    /// True when the ratio of bases to pillboxes holds also in games with
    /// opponents.
    @Experiment var ratioWithOpponents = false
    /// True when the base-to-pillbox ratio counts the most bases that the player
    /// has held, not the bases that it holds now.
    @Experiment var ratioPeak = false
    /// True when a tank with an enemy in the game goes back to the live pillbox of
    /// another player that it attacked last, before bases and other pillboxes,
    /// until the pillbox falls. It refuels for it when it lacks the stock, and it
    /// does not leave the attack to defend or for a fight that it need not take.
    @Experiment var besiegePills = false
    /// True when a tank with the stocks for a pillbox attack takes a pillbox
    /// before a quick raid while it covers the home.
    @Experiment var readyPillsFirst = false
    /// True when a live pillbox comes before an enemy base in the choice of a
    /// goal. A tank without the armour or the shells for a pillbox refuels for it,
    /// and does not raid.
    @Experiment var pillsFirst = false
    /// Above 0, a live pillbox within this many tiles of a friendly base comes
    /// before an enemy base: it protects the base.
    @Experiment var homePillTiles: Float = 0
}

/// The choice of the next base, and raids on hostile bases.
final class BaseParameters {
    /// True when the tank leaves a hostile base that it goes for as soon as it sees
    /// that a live hostile pillbox covers it.
    @Parameter var dropsCoveredBases = true
    /// The live friendly pillboxes within 4 tiles of a base that make it a held
    /// base for `holdCore`.
    @Parameter var corePills: Float = 2
    /// The tiles that each pillbox that covers a base adds to the cost of the base
    /// in the choice of a base to take, for a tank with full armour.
    @Parameter var baseCoverTiles: Float = 40
    /// True when forest between a pillbox and a base counts as cover for a tank
    /// that takes the base.
    @Parameter var forestCoversBases = true
    /// The tiles that each armour point of a hostile base adds to its cost in the
    /// choice of a base to take.
    @Parameter var baseArmourTiles: Float = 0.5
    /// The tiles by which a hostile base near the own area counts as nearer in the
    /// choice of a base to take.
    @Parameter var nearAreaTiles: Float = 15
    /// The estimated armour of an enemy base at or below which the tank takes it
    /// while it covers the home, when no enemy tank is near the base. 0 is off.
    @Parameter var cheapRaidArmour: Float = 90
    /// The tiles within which the tank drives to such a base.
    @Parameter var cheapRaidTiles: Float = 80
    /// The shells below which the tank refuels before it raids a hostile base,
    /// when one of its bases has shells for it, or 0 for no such rule.
    @Parameter var raidShells: Float = 20

    // MARK: Experiments

    /// Above 0, the shells that the tank keeps after it takes a hostile base,
    /// while a live hostile pillbox is left. A base that would take more waits.
    @Experiment var hostileShellReserve: Float = 0
    /// Above 0, a player who holds this many bases that 2 of its pillboxes cover
    /// keeps to their area: it takes only neutral bases near them, and shoots down
    /// enemy bases near them.
    @Experiment var holdCore: Float = 0
}

/// The refuel on friendly bases, and the retreat to them.
final class RefuelParameters {
    /// True when a tank on a friendly base with stocks fills up before it drives
    /// on.
    @Parameter var topUpOnBase = true
    /// True when a tank that one more hit kills waits out of range before it
    /// drives through the range of a hot pillbox on its way to a base, until the
    /// pillbox is calm.
    @Parameter var calmCrossing = true
    /// The number of shells with which a tank can leave a base that has nothing
    /// more to give and act on its next goal.
    @Parameter var goOnShells: Float = 10
    /// True when a tank on a base fills up to the maximum armour and shells,
    /// unless a damaged or dead pillbox waits for it.
    @Parameter var fillToMax = true
    /// The cost in ticks of 1 shell that a refuel base cannot give.
    @Parameter var missedShellTicks: Float = 80
    /// The cost in ticks of 1 armour that a refuel base cannot give.
    @Parameter var missedArmourTicks: Float = 40
    /// The extra tiles that a defended base with low stocks costs in the choice of
    /// a refuel base, while the tank does not need a safe refuel.
    @Parameter var reserveBaseTiles: Float = 5
    /// The armour or shells below which the stocks of a defended base are low: a
    /// full load of the tank.
    @Parameter var lowReserveStock: Float = 40
    /// True when a neutral base that no pillbox covers counts as a base to refuel
    /// at: the tank takes it on arrival.
    @Parameter var refuelsAtNeutralBases = true
    /// A tank with fewer shells than this keeps away from the enemy tanks in its
    /// paths and in its choice of a base, and refuels before its other goals. A
    /// new tank has no shells in a tournament game. 0 is off.
    @Parameter var emptyCare: Float = 10
    /// The minutes in which the tank does not refuel under the fire of a pillbox
    /// at a base near which such fire killed it. 0 is off.
    @Parameter var deadlyBaseMinutes: Float = 5
    /// A tank with few shells and much armour refuels at a friendly base that one
    /// calm pillbox covers, within this many tiles, when no safe base has shells
    /// for it. 0 is off.
    @Parameter var calmRefuelTiles: Float = 30
    /// The walls that the builder puts between a pillbox and a friendly base with
    /// stocks, so that a weak tank can refuel there. The tank does this when no
    /// safe base has stocks for it. 0 is off.
    @Parameter var shelterWalls: Float = 2
    /// True when a tank that refuels under the fire of one calm pillbox stays on
    /// the base while the base gives armour faster than the pillbox takes it,
    /// whatever its armour is.
    @Parameter var staysWhileGaining = true
    /// True when a tank that refuels under the fire of a pillbox stands still and
    /// does not dodge the shells: a base refuels only a tank that stands.
    @Parameter var holdsBaseUnderFire = true
    /// True when a tank on a base that has nothing more to give drives to a base
    /// that can give, and waits only when no other base can.
    @Parameter var leaveDrainedBases = true
    /// The extra tiles of a friendly base in the range of a hostile pillbox whose
    /// shells walls or forest stop, in the choice of a refuel base. Below 0, such a
    /// base counts only when there is no other one.
    @Parameter var shelteredBaseTiles: Float = 8

    // MARK: Experiments

    /// The tiles by which a defended base counts as nearer in the choice of a
    /// refuel base, for a tank that needs a safe refuel while an enemy tank is
    /// near.
    @Experiment var safeBaseBonus: Float = 0
}
