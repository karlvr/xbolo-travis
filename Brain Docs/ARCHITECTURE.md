# XBolo Brain Architecture

## Overview

A brain is a robot: a `.xbolorobot` bundle whose principal class conforms to
`GSRobotProtocol`. [INTERFACE.md](INTERFACE.md) specifies the interface: the
fields that a robot gets and sets, the conventions for positions and angles,
and the facts about the game that a robot needs.

The Travis bundle holds the brains of this project. Its principal class is
`TravisBrain`. Until 30 December 2026 the bundle was called Standard
Autopilot, and older entries of the documents use that name.

## Layers

The brain has two layers:

- **Foundation** holds parts that any brain can use. They do not decide what
  to do. They find out about the world and carry out a decision.
- **Brain** holds the decisions. A brain is a state machine on top of the
  foundation parts.

### Foundation

| File | Purpose |
|---|---|
| `GameConstants.swift` | Values from the engine, such as speeds, acceleration and stopping distance, and the conversions of angles and headings. |
| `World/WorldModel*.swift` | The map as the player sees it: terrain classes, bases and pillboxes from the lists of the game state, the visible enemy tanks and the enemy builders out of their tanks, the danger from hostile pillboxes, lines of fire, firing spots, the nearest safe tiles and bases, the deep forest tile where a tank hides, and places for the builder, with the work that each place needs (`PillSpot`). |
| `FiringSpots.swift` | Finds a tile from which the tank shoots a pillbox through forest or walls that the shells clear, counts the shells of that cover, and gives the reason why each tile of the shooting ring of a pillbox is not a plain firing spot. |
| `FireLines.swift` | The lines along which friendly pillboxes fire at the enemy tank that they target, and the queries that test a position or a walk against them. |
| `PillHeat.swift` | Estimates how often each pillbox fires, from the armour changes that the player sees. |
| `Navigation.swift` | A* path search over the map, with costs for terrain and danger, on foot and in a boat. It can plan through walls that the tank shoots on the way, and back to a boat and across the sea. It can add a cost for the tiles within 9 tiles of enemy tanks, for a retreat. |
| `DrivePredictor.swift` | Chooses the keys that bring the tank furthest along its path. It moves a copy of the tank as the game moves it, walls and ground included, for several ways to drive, and takes the fastest one. Where the tank must stop at the end of the path, it includes the stop. |
| `Steering.swift` | Turns a target or a path into accelerate, brake and turn keys. On land it follows a path with `DrivePredictor`. In a boat, before water or walls and at the end of a path, it follows the path by pure pursuit and brakes for corners and arrivals. Each call gives a path tolerance: for plain travel the tank keeps its heading while it stays within 0.35 tiles of the path on open ground, and for a sortie, an escape or a defence post it follows the path exactly. Near walls it always follows the path exactly. |
| `TankMotion.swift` | Measures the velocity and the turn rate of each enemy tank from its exact positions over the last ticks, because the player sees its heading only in 16 steps. Only a lasting turn counts. |
| `ShellDodger.swift` | Changes the speed of the tank so that approaching shells miss. It reads the tank and the shells as plain values, and its hit distance and look-ahead are settings. |
| `WallTake.swift` | Plans a wall or a pillbox that stops a pillbox's shells while the tank shoots it, and finds the directions in which the tank's shells pass it. |
| `Aiming.swift` | Chooses the gun range and the fire key for a target, and leads a moving tank: on a straight line, or along an arc for a tank that turns. |
| `BuilderForecast.swift` | Predicts the path of an enemy builder for a shot at it: a builder walks straight to a job, works there for 20 ticks, and walks straight back to its tank, at the speed of the terrain under it. A shell flies only twice as fast as a builder walks on grass, so the shot aims at the point where the shell meets the builder on that path. |
| `ProgressTracker.swift` | Finds a stuck tank from its position, its angle, the tick and `tankobstructed`. A tank that turns against a wall is not stuck. |
| `TileTraffic.swift` | Counts how often the tank drives onto each tile on foot, to find the places for roads. |
| `BuilderDeaths.swift` | Keeps track of the enemies whose builder is dead. |
| `World/SuspectedMines.swift` | Works out where enemy builders lay mines that the game hides. |
| `World/HiddenTanks.swift` | Works out where enemy tanks hide in forest. |
| `BuilderHazards.swift` | Keeps track of the shells in flight, the visible mines and the tiles that may hold a hidden mine, so that the builder goes out only when its walk is safe, and the tank does not fire when its shell would land near its builder. |
| `BuilderPlace.swift` | Names where the builder is: in the tank, outside, or dead. |
| `Cooldowns.swift` | The things that the brain leaves alone until a later step, such as a place that the tank could not reach. |
| `ThreatWatch.swift` | Keeps the steps of the last enemy tank within 30 tiles and the last loss of a friendly base. |
| `ExplorationMemory.swift` | Keeps the tick at which the tank last had each place of a grid of 8 tiles in view, and the chunks of the map that the tank could not reach, with a memory of 3 minutes. |
| `RespawnModel.swift` | Learns from the stocks at each spawn whether a death refuels the tank (a new tank has 20 shells or more), keeps the starts where the tank spawned, and gives the cost of a death: 300 ticks and the drive from the likely start. The likely start follows the weights of the game: no weight within 8.5 tiles of a pillbox of another player, and more weight near a neutral or friendly base. |
| `EnemyWatch.swift` | Estimates the armour of each enemy tank from the hits of the tank's shells: a new tank has 40 armour, each hit takes 5, and a tank that was out of sight for 6 seconds counts as new. |
| `ChaseWatch.swift` | Measures how often each enemy tank hits the tank while it chases. It finds the source of each hit on the tank from the shell that ends its flight at the tank and the fall of the armour by 5: an enemy tank in gun range on the line of the shell, a hostile pillbox in its range, or no visible source. For each enemy tank it keeps the hits for each second of chase, from a prior rate with a small weight. A chase is the time in which an enemy tank hunts the tank and the tank does not fight back. |
| `FightController.swift` | The interface between the decision to fight and the control of the tank in the fight: the visible state of one tick (`FightSituation`, with `OwnTank`), the keys to press (`FightAction`) and the protocol `FightController`. |
| `ClassicalFightController.swift` | The fight controller of rules: it aims where a shell meets the enemy tank, keeps the distance, sets the gun range, fires and dodges shells. It also gives the rules for aim and fire to states outside a fight. |
| `Parameters/` | The values that shape how the brain plays, in one group for each activity (`Parameters.walls`, `Parameters.trees` and others). Each value is declared once, with its default: `@Parameter` for the shipped play, `@Experiment` for a rule that is off. A robot built with `FIGHT_TUNING` can read other values from a JSON file. |
| `FightParameters.swift` | The constants of the classical fight controller as one value, with a name for each constant. A robot built with the compilation condition `FIGHT_TUNING` can read changes to them from a JSON file. The normal build does not read the file. |
| `NeuralFightController.swift` | A fight controller that a small network drives (`FightNetwork`: one hidden layer of `tanh` units). The network reads what the player sees of the fight and the keys that the classical controller chooses (`FightFeatures`), and adds a score to each option of the turn, the drive, the gun range and the shot (`FightChoice`). The choice of the classical controller adds 1 to the score of its options, so a network whose outputs are all 0 fights like the classical controller. Only a tuning build loads a network, from the JSON file that `XBFIGHTNET` names. |
| `FightOrFlight.swift` | Weighs a retreat against a fight for a tank with an enemy tank near: the armour at which the tank retreats now, and the advice to carry on, retreat or fight. |
| `HostileBaseArmour.swift` | Estimates the armour of each hostile base from its owner changes, the refill, the shells that the tank fires at it and the shells that fly on past it (a base with less than 5 armour does not stop a shell). |
| `BaseStocks.swift` | Remembers the armour, shells and mines of each friendly base with the tick of the sighting, and estimates the stocks now from the refill. |
| `RefuelPlanner.swift` | Gives the cost of a refuel base from the drive, what the base can give and what the tank still lacks. |
| `Posture.swift` | Chooses the strategy (quick expansion or attrition) and the care (careful or fast) from the threats and from the pillboxes that the tank carries. |

### TravisBrain

`TravisBrain` is one class in `Travis/Brain`. Each activity has a file of its
own, in a folder for its subject:

| Place | Contents |
|---|---|
| `TravisBrain.swift` | The memory of the brain, and the order of the work in one step. |
| `BrainState.swift` | The states, each with the data of its work. |
| `TravisBrain+Step.swift` | The phases of a step. |
| `TravisBrain+Status.swift` | The goal tile, whether the tank tries to move, and the values for debugging. |
| `Goals/` | The choice of the next goal, the phases of the game, the agenda of damaged pillboxes, and the decision records. |
| `Bases/` | The choice and the capture of bases, the retreat, the refuel, and a death as a refuel. |
| `Pillboxes/` | The choice of a pillbox, the sorties, the walls, the pickup, and the forts, repairs and defence of friendly pillboxes. |
| `Builder/` | The orders to the builder, the supply of trees, boats, and the landing tiles of builders. |
| `Fights/` | The fights with enemy tanks, the shots at their builders, and hiding. |
| `Movement/` | The route to the goal, walls and roads on it, the dodge of shells, and exploration. |
| `Styles/` | Play styles for test opponents. |

**A step** goes through these phases in a fixed order: observe the game,
abandon a goal that the tank cannot reach, let urgent events replace the goal
(`TravisBrain.interruptions`), run the handler of the current state, and complete
the commands. `stepXBoloRobot(with:)` is the only place that knows the order.

**The facts of a step** are properties of the brain: `gameState`, `tankTile`
and `stocks`. `stepXBoloRobot(with:)` sets them before the first phase, and
they stay the same for the whole step. Read the shells, armour, trees,
pillboxes and mines of the tank from `stocks`. Do not pass these facts to the
methods of the brain. A `tankTile` parameter with a label, such as
`near tankTile`, is a place that the caller chooses.

**The next goal** comes from `TravisBrain.goalRules`, a list with the most
important rule first. The first rule that starts a goal ends the choice. The
agenda of damaged pillboxes and the goals that cover the home bases are rules
in this list too. The brain updates the phase of the game before it goes
through the list.

To add a goal, write a method that starts it, and put it in the list at its
rank. When the goal does not fit, the method throws a `GoalSkip` with the
reason in a few words, or `GoalSkip.off` when the parameters turn the rule off.

**An interruption** is a rule that can end the current goal: a retreat, a fight,
a defence, the way to the builder. `TravisBrain.interruptions` lists them, the
highest rank first. Each runs on every step. When two of them undo each
other's change within a few steps, the one with the lower rank waits for 10
seconds (`InterruptionLog`). Such a wait skips the whole method, so put
observations in the first phases of the step, as `watchBuilder` does, and not
in an interruption.

Follow these rules so that a goal does not start and end again and again:

- **Use one check to start and to go on.** Put the conditions of a goal in one
  method, such as `checkRepairTrip`, and call it from the rule and from the
  handler. What only a start needs goes behind a parameter. A limit that must
  be higher at the start, such as the armour for an attack, comes from one
  value and a margin (`armourToAttack` and `armourToGiveUp`).
- **Do not start what a more urgent rule ends.** A rule that
  would lose to one of them on the next step tests the same condition, such as
  `retreatComesFirst`.
- **Ask one method for a decision that several rules share.** For example,
  `pillDelivery` gives the base for carried pillboxes and the purpose there.
- **Leave a goal that failed alone for a while.** Each memory of the brain
  keeps such goals in a `Cooldowns` value. `giveUpGoal` has a case for each
  state, for a tank that gets stuck.

`Simulator/log-check.py` counts the goals that end at once and the loops in
the logs of games. Run it after a change of a rule.
Do not put numbers that change all the time in a reason.

**The log shows why** the brain chose a goal. A line such as
`Goal: take a base; not spike: no spare pillbox` names the rule that started
its goal, and the reason of each more important rule that did not. It shows
only the reasons that are new since the last choice, so search backwards for
`not spike:` to find the reason that still holds.

**The state** (`BrainState`) says what the tank does now and carries the data of
that work: `attackingPill` has the attack, `gettingTrees` has the trip, with the
attack that goes on after it. So a state cannot lack its data, and the data
goes away with the state. Compare `state.kind` to find out which state it is.
What the brain comes back to after an interruption, such as the work with a
landing builder, has a memory of its own
(`noteInterrupted`).

**The memory of an activity** is one value type next to the code of the
activity, such as `Route`, `BoatWork` or `PillMemory`. Put a new variable in
the type of its activity, and not in the class. The class holds a variable
itself only when several activities share it.

`Simulator/same-play.py` checks that a refactoring does not change the play.

The states of `BrainState` are:

| State | Behaviour |
|---|---|
| `scanning` | Choose a target base. The cost of a base is its distance plus a cost for each hostile pillbox that covers it. |
| `navigatingToBase` | Follow the path to the target base. |
| `attackingBase` | Shoot a hostile base until its estimated armour is below 10, then drive onto it. When the base stops the tank, shoot again. |
| `retreatingToRefuel` | Go to the safe friendly base with the lowest refuel cost when the armour is low, or when the shells run out during an attack on a base. The cost counts the drive, the time that the base needs, what it cannot give, and the enemy tanks near the drive or the base. A base in the range of a hostile pillbox that is not hot counts when walls or forest on the line of fire stop 5 or more shells, and costs 8 tiles more (`shelteredBaseTiles`). The path keeps away from enemy tanks. The brain changes the base on the way when the stocks that it sees are different. When an enemy tank hunts the tank and the base is more than 12 tiles away, the tank hides in deep forest within 7 tiles (`TravisBrain+Hiding.swift`), for at most 10 seconds. |
| `refueling` | Stay on a friendly base until the stocks are full, and, for 3 seconds after a hit, fire at an enemy tank in range without a move off the base. When the base has nothing more to give, go on if the tank has armour 15 above the retreat armour and 10 shells, else go to a better base, else stay. |
| `exploring` | Go to the place that shows the most unknown tiles for its distance, when the brain has no target. When the reachable map has been seen, go to the place that the tank saw longest ago (at least 5 minutes), and choose the goal again each second. |
| `escaping` | Leave the range of hostile pillboxes, or the fire line of a friendly pillbox. |
| `attackingPill` | Shoot a pillbox to armour 0 in short sorties, and then drive over it to pick it up. |
| `fightingTank` | Shoot an enemy tank within 6.5 tiles. The brain ends the fight, and the fight controller controls the tank: it aims where the shell meets the tank, keeps a distance, fires and dodges shells. `FightParameters` holds the distances of the classical controller. |
| `buildingBoat` | Drive next to a river that reaches the sea, and build a boat on it. |
| `angeringPill` | Shoot a friendly pillbox about 3 times when an enemy tank is in its range, so that it fires fast at the enemy. |
| `fetchingBuilder` | Drive to the builder when it cannot walk to the tank for 2 seconds (a river, a wall or a corner stops it, or the tank is on water), or when it has been out for 30 seconds while the tank has no goal. The fetch may take twice the usual time of its path. After a failed fetch, the tank does not wait for the builder for a minute. A builder that is cut off in the range of a hostile pillbox is safe there, because a pillbox fires only at tanks: the tank drives to the nearest tile out of range from which the builder can walk to it (`fetchStrandedBuilder`). |
| `defending` | Drive to a defended base within 30 tiles that a visible enemy tank threatens (within 9 tiles of it), or else to a free tile next to such a friendly pillbox, and stay there while the enemy is near. On a base, the base refuels the tank. The tank fires at the nearest enemy in range, and a fight starts as in other states. The defence ends when the base or the pillbox is lost, or 10 seconds after the last sighting of an enemy near it. |
| `gettingTrees` | Drive to the nearest safe forest tile, stop next to it, and send the builder for trees until the tank has the trees that a goal needs. The state ends after 40 seconds. |
| `shootingBuilder` | Stand and shoot an enemy builder that is out of its tank. |
| `landingWork` | Open the landing tile of the own builder, wall in that of an enemy builder, or shoot away cover and blockers near friendly pillboxes. |
| `repairingPill` | Drive near a badly damaged friendly pillbox, so that the builder repairs it. |
| `spiking` | Drive near a tile behind an enemy pillbox, so that the builder puts a pillbox there. |

A fight starts in any state when an enemy tank with a clear shot comes near
and the tank has 20 armour, except during a retreat, an escape or the fire
of a pillbox. In any state the tank fires at an enemy tank in its line of
fire.

An enemy tank within 11 tiles that does not move away is a hunter
(`FightOrFlight`). The brain keeps the hits that it landed on each enemy tank
(`EnemyWatch`), and compares the hits that each tank can still take.

- **Retreat armour.** With no hunter, the tank retreats at the armour of
  its risk profile. The profile is tuned for the hits that a robot lands in a
  chase (0.25 a second, `ChaseWatch`). A hunter within 8 tiles that moves
  towards the tank at 0.3 tiles a second or more, and that is stronger than the
  tank, raises the retreat armour when its measured rate is higher: by 5 armour
  for each hit that the way to the base costs at the excess rate, at most to 20
  armour. A hunter that hits at the rate of a robot or less leaves the armour
  of the profile. A tank that is as strong as the hunter keeps the armour of
  its profile.
- **Fight or flight.** The tank is as strong as the hunter when it can take as
  many hits as the hunter, and has 2 shells for each hit that the hunter can
  take. A tank that is as strong turns and fights when it has a clear shot
  within 6.5 tiles, with any armour, also during a retreat. A tank at the
  retreat armour with such a shot also fights when the way to the base costs as
  many hits as it has left and it has 8 shells: a retreat would give the hunter
  free hits. A tank on a base with less than 20 armour does not leave the base:
  for 3 seconds after a hit it turns to the enemy tank and fires from the
  base. It does not fire without a hit, because a base refills shells slowly,
  and a tank without shells waits long on its base.
- **A lost fight.** This rule is an experiment and is off (`breakOffHits` 0).
  With 2, a tank in a fight (it fights, or an enemy tank hit it in the
  last 3 seconds) with 20 armour or less retreats when the enemy can take 2 hits
  more than it can, and the way to a base costs less than its armour. A tank with more armour fights on.
- **Fire during a pillbox attack.** When an enemy tank hits the tank, it leaves
  its attack on a live pillbox, also on the way to the firing spot, and leaves
  that pillbox alone for 10 seconds (`leavesPillsUnderTankFire`). It goes on when
  2 more shells kill the pillbox, and it still picks up a dead one.
- **Away from the hunter.** The choice of the refuel base adds the cost of
  enemy tanks that stand within 7 tiles of the drive or within 9 tiles of the
  base, and the path of a retreat adds a cost to each tile within 9 tiles of an
  enemy tank. Each cost is scaled by the caution that the enemy earns, from 0 to
  1 (`avoidanceWeight`). The caution is 0 when the sum of the measured rates of
  all opponents is the rate of one robot (0.25 hits a second) or less, and 1
  when it is twice that rate or more. So a duel against a robot has the plain
  retreat of the profile, a duel against a person who hits often has the full
  cost, and a game with 3 opponents has the full cost.
- **Hiding.** A tank in deep forest is hidden from other tanks that are more
  than 3 tiles away. The tank hides during a retreat when a hunter is near and
  the base is far, and goes on when no enemy tank was within 14 tiles for 3
  seconds, when one comes within 3.5 tiles, or after 10 seconds.

The brain attacks a hostile base only when no live hostile pillbox covers it,
because a hit on a base heats its owner's pillboxes near it.

The brain chooses a posture in each step, on two axes (`Posture`). The
strategy is quick expansion or attrition. The care is careful or fast.

- With no opponent in the game, the posture is quick expansion and careful.
  An opponent is a connected player who is not an ally.
- With opponents, the care is fast, except while the tank carries pillboxes
  that it must put down (in quick expansion, the one blocker does not count).
  A tank that carries such pillboxes is careful, and it does not attack
  hostile bases: a pillbox that the tank drops when it dies has 0 armour and
  goes to the enemy.
- With opponents, the strategy is quick expansion when no enemy tank was
  within 30 tiles for 1 minute and no friendly base was lost for 2 minutes.
  Otherwise it is attrition. The start of a game with opponents counts as a
  threat, so the brain plays attrition until it has been quiet.

Quick expansion takes pillboxes fast. The tank keeps one carried pillbox to
block shells, and it puts 1 pillbox at each friendly base. It builds no fort.
With more pillboxes on board than `keptBlockers`, it takes the others to a base
before its next attack, because a death drops them all.
Attrition builds forts (4 pillboxes at each base of the fort group, delivery
of carried pillboxes to the fort, angry pillboxes) and puts 2 pillboxes at
the other bases.

The care sets the risk profile. A respawn gives full stocks after 6 seconds,
so in a race for bases a long trip to a base or a long detour costs more than
the risk of a death. With fast care, the brain retreats at 10 armour, which
still takes two hits, and a damaged tank fears pillboxes at most twice as much
as an undamaged one. With careful care, it retreats at 15 armour, and a
damaged tank fears pillboxes up to 8 times as much. Alone, the fast profile
doubles the deaths, so the careful profile stays.

When the tank stops moving while it drives, the brain gives up its goal and
closes the tile that stopped it to paths: a hostile base for a minute, or
the tile of an enemy tank for 10 seconds. Then the path goes around it, and
a retreat that finds no path to its base goes to another base.

The order of goals is:

1. With carried pillboxes to put down and fewer than 4 trees for each,
   get trees. This comes before every other goal.
2. Pick up a dead pillbox within 15 tiles. A tank that dies drops its
   pillboxes with 0 armour, and any tank can pick them up.
3. With opponents, take carried pillboxes to the fort.
4. Capture neutral bases.
5. With opponents, attack a pillbox near the fort, for the fort.
6. Capture hostile bases that no live hostile pillbox covers, unless the
   tank carries pillboxes to put down.
7. Pick up dead pillboxes, and build a boat for a base on another island.
   A boat needs 20 trees, so the tank gets them first.
8. Attack a pillbox of an enemy player that guards a hostile base, so that
   the base opens. This goal waits while a neutral pillbox is ready to
   attack, because that pillbox is an easier target.
9. With 5 shells or fewer, refuel before anything else: every target but a
   neutral base needs shells.
10. Explore while there are bases or pillboxes that the player has not
    seen, until a round on foot and a round with a boat find nothing more
    to reach. The brain remembers the places that it could not reach for 3
    minutes. It looks again when the tank gets a boat.
11. Take a live pillbox, neutral or hostile, that covers a friendly base
    (`guardPillTarget`), unless the target of step 12 is nearer. The tank needs 35 armour and 20 shells, and no enemy
    tank may have come within 30 tiles for 2 minutes. When no way leads to
    a firing spot for that pillbox, the pillbox that covers its firing
    tiles comes first. The tank needs no safe base for this: the covered
    base is not safe until the pillbox falls.
12. Attack the other live pillboxes: the nearest by the drive first, with
    additions for armour, covering pillboxes and a hard firing spot
    (`pickTargetPill`). A pillbox attack that needs walls or a
    blocker pillbox gets the trees first. When only pillboxes behind heavy
    walls are left, shoot through the walls (`heavyCoverPillTarget`).
13. In a game with opponents, visit a place that the tank has not seen for
    5 minutes, when the map has been explored and the tank has the armour
    for it.
14. Park.

A retreat and an escape come before all of these.

When the brain parks, it first gets trees if it has fewer than its tree
budget (only in a game without opponents). Then it refuels on a safe base, or it leaves the range of
hostile pillboxes, or it brakes. Without a safe base, and without shells or
without the armour and shells for an attack on the pillbox that covers a
friendly base, it refuels on a friendly base that only one calm pillbox
covers: the pillbox takes 5 armour each 100 ticks, and the base gives 5
armour each 50 ticks. The tank leaves such a base as soon as it can fight,
to take the pillbox, and does not wait for a full stock under its fire.

### Pillbox attacks

A pillbox halves its fire interval with each hit, so a lone tank cannot kill
a full pillbox in one fight. And a turn away under fire costs more armour
than the fight. So the brain attacks in sorties:

1. It picks the cheapest pillbox for which it has a way to a firing spot
   (see below), and waits until the pillbox is cool enough: an estimated
   fire interval of 30 ticks with 2 or more bases to refuel on, else 60.
2. It drives to a firing spot: a land tile 6.3 to 7 tiles from the pillbox,
   at the edge of the reach of the tank's gun, on the side that faces the
   tank, with a clear line of fire, out of the range of other pillboxes, and
   with room behind it. The tile must be known: a tile that the tank has
   not seen does not count.
3. It fires until its armour only just covers the hits that push it out of
   the pillbox's reach, and one more hit for the way home. A hit pushes the
   tank 0.5 to 1 tile from the pillbox, and the spot is at the edge of the
   reach of the gun, so one hit can put the tank out of reach. While the
   tank has more armour than it needs for the drive back in and for the way
   out, it drives back in and fires on. Then it stands still, and the hits
   push it out. The armour that it needs is 5 armour for each hit that the
   pillbox lands during the drive (about 1 second: a hit each fire interval of
   the pillbox, from the pillbox heat), 5 for each hit on the way out (at
   most the hits that push the tank out of reach), 5 for one more hit, and 5
   for the way home. A pillbox that fires each 50 ticks or slower needs 20 to
   25 armour, one that fires each 25 ticks needs 35, and one that fires each
   12 ticks or faster needs 45 or more, so the tank does not drive back in
   under a hot pillbox.
4. It refuels and attacks again.

The tank ends most sorties with the message "Out of range of pillbox N".
The message marks the end of a sortie, not a fault. But in 69 sorties of
the earlier brain (24 games of 30 minutes with 3 robots), 40 ended because a
hit pushed the tank out of the reach of its gun, with 26.6 armour left on
average, and 10 ended with 39.5 armour left because the tank lost the clear
line of fire for a moment while it braked. The tank now drives back in and
fires on while it has more armour than it needs for the drive and the way
out (see above), and it drives back to the firing spot for up to half a second
when it loses the line. Sorties now end at 20.4 armour on average, with 6.5 armour left on the
pillbox (before: 7.7).

The ways to a firing spot, in the order of their cost:

1. **A plain spot** (`WorldModel.firingSpot`): a clear line of fire, and no
   other live pillbox fires at the tile.
2. **A spot behind cover** (`WorldModel.coveredFiringSpot`): forest or walls
   stand on the line of fire, at most 6 shells of the tank in all (1 for a
   forest tile, 5 for a wall). The pillbox fires at a tank on the tile too,
   and its shells clear the same cover, so the cover falls from both
   sides. The tank fires at the cover until the line is clear, and drives
   back in when a hit pushes it out of reach. The brain uses this way only
   when no enemy tank came within sight for 2 minutes.
3. **Walls** that the builder builds against the other pillboxes that fire
   at the spot, and against the pillbox itself (the wall take, below). The
   brain gets the trees for the walls first. It plans this way only when no
   enemy tank came within sight for 2 minutes.

A pillbox with none of these ways is not a target. The brain does not pick
it and then give it up: it picks the cheapest other pillbox. A way costs
more than a plain spot, in tiles: 4 and 2 for each shell for cover, 30 for
walls. Another pillbox that fires at the firing tiles of the target counts
40 tiles, so the brain takes the covering pillbox first, when it has a
firing spot of its own. For a pillbox that covers a friendly base, the
brain does the same explicitly (`guardPillTarget`).

The brain takes every live pillbox from behind walls on the pillbox's line
of fire, next to the pillbox, on the side that faces the tank. A pillbox
aims at the centre of the tank, so the walls stop its shells. The tank aims
at a part of the pillbox tile where its own shells pass the walls
(`WallTake.swift`). A carried pillbox takes the place of a wall when the
tank has one, because it stops 15 shells, and a wall stops 5. The tank
waits out of range while the builder builds them, one on each trip. It moves
up as the work moves on, also onto the roads that the builder laid across a
river (`stagingNearRivers`), so that the builder walks less. The
brain plans walls only for a firing spot on its own side of the pillbox.

A take has two sorties. The first, behind two walls, takes a full pillbox
to about 8 armour. When the last wall falls, the tank leaves at once and
at full speed, almost straight away from the pillbox. A pillbox gives each
shell the sideways speed of the tank, so a tank that keeps its speed and
heading is always hit, and one that drives straight away leaves the reach
of the shells before they catch it. The way out turns from deep water and
walls. Where a wall one tile thick closes the way straight back, the tank
shoots a hole in it on its way in, before the pillbox can fire at it, and the
builder lays road on the rubble (`TravisBrain+WayOut.swift`). Then the builder builds the walls again, as few as one sortie
needs, and the tank goes back in when the pillbox is cool enough for that
sortie to kill it (`walledSortieHits`). When the pillbox dies, the tank
waits out of the way until the pillbox's shells in flight have landed, and
then drives over it.

On swamp, craters and rubble a tank is slow, so it stays in the range for
long. Before the walls, the builder lays road on the slow tiles of the lane
from the firing spot to the waiting tile (`WallTake.roads`), from the
waiting tile in, so that it walks on its own road. On the road, the tank
leaves straight along the lane.

A wall on a river tile needs road under it, and the builder walks only on
land and road. So when a wall tile is river, or the builder's straight walk
to it crosses river, the builder first lays a causeway of road out from the
shore (`WallTake.causeway`), nearest to the waiting tile first. The tank
gets the trees for the causeway and the walls before it plans again. This
is how the robot walls off a pillbox in a lake.

When the tank carries a pillbox, the brain first looks for a lane take
(`WorldModel.laneWallTake`), the layout of the rec.games.bolo FAQ: a wall on
the second tile of a row or column out from the pillbox, the carried
pillbox on the third, and the firing spot in the next lane over, 6 tiles
out. In that lane the pillbox's shells hit the wall and the friendly
pillbox, while the tank's shells pass them. The tank stops on the spot
before it fires, because its shells pass the walls only from there.

While the builder works and while the tank drives to its spot, the tank
sets its gun range, so that it can fire as soon as it stops. The gun always
reaches past the point where the shell enters the pillbox tile.

A friendly pillbox on a wall tile, such as
a block that the last sortie shot dead, is still the robot's: the builder
repairs it, and it stops 15 shells again.

Without walls, the tank fires in bursts. It leaves after one hit, while its
last shells fly, waits out of range (`PillAttack.Phase.cooling`) until the
pillbox is cooler, and goes back in while it has 20 armour or more. When 3
shells or fewer can still kill the pillbox, it stays and fires them.

The tank starts to fire without walls only from 5.5 tiles or farther
(`minFireDistance`). With a clear shot from nearer, it drives on to its
firing spot, because nearly each shell of the pillbox hits it there.

When the way to a pillbox passes within 7 tiles of another live pillbox, the
tank takes that one first (`gatePill`). A road between pillboxes can be the
only way to a part of the map. A tank that passes a live pillbox does not
turn back when its armour gets low: the way back through the fire is no
shorter than the way out (`driveOnPastPills`).

A tank with low armour picks up a dead pillbox within 15 tiles before it
refuels, unless a live pillbox covers it or an enemy tank is nearer to it
(`pickupBeforeRefuel`).

When another live pillbox covers the dead pillbox, the brain chooses. With
no enemy tank within 20 tiles and the live pillbox calm, the builder walls
the live pillbox off on its line of fire to the dead one, and the tank
drives in along that line behind the wall (`shieldedPickup`). This keeps
the live pillbox calm for its own take. With an enemy tank near, the tank
grabs the dead pillbox at once. `Parameters.pickup` and
`Parameters.sorties` hold these choices.

### Death as a refuel

A dead tank comes back after 300 ticks (6 seconds) at one of the starts of
the map, with 40 armour. In an open game it also has 40 shells, 40 mines and
40 trees. In a tournament game it has 2 shells for each neutral base and no
mines or trees, and in a strict game it has none of them (`client.c`,
`spawn`). The tank drops the pillboxes that it carries, with 0 armour, and any
tank can pick them up. The game does not use a start within 8.5 tiles of a
pillbox of another player, and it likes a start near a neutral or friendly
base.

A player does not read the game type. The brain learns from the shells of the
tank at each spawn, the first spawn of the game too: with 20 shells or more, a
death refuels the tank (`RespawnModel`). The brain then compares, for a
tank that carries no pillbox, a trip to the nearest safe friendly base with a
death. The trip costs the drive there, the refuel and the drive back. The
death costs 300 ticks and the drive from the likely start back to the place
of the tank. When the death costs 150 ticks less, or when the tank has no safe
base, `deathRefuel.isActive` is true. Then:

- The tank does not retreat at its retreat armour.
- A pillbox attack needs no safe friendly base, and the tank always counts as
  ready for it (35 armour and 20 shells are not needed).
- A sortie does not end because the armour is low, and the tank drives back in
  when a hit pushes it out of reach. A tank without shells stays in the fire
  of the pillbox until the pillbox kills it, and takes another pillbox after 5
  seconds without a hit.

A tank that carries a pillbox keeps the careful rules, because it would drop
the pillbox. On a map with no friendly base, the builder puts a carried
pillbox down 1 to 2 tiles from the tank, when no hostile pillbox is in range
and the pillbox does not close the way out. At most 2 pillboxes stand within 4
tiles of the tank.

### Boats

The game keeps a boat on a river tile when the tank lands from it, and loses
it when the tank lands from the sea. The pathfinder searches each tile on
foot and in a boat: on foot the tank boards a boat tile, and in a boat it
leaves the boat on land. A landing from the sea costs more, so paths land
through a near river. Exploration goes on foot until a round on foot finds
nothing more; then it may take a boat to other islands. When the tank has no
boat and cannot walk to one, and there is more to reach, the builder builds
a boat on a river that reaches the sea, for 20 trees.

### Danger

The danger of a tile comes from the live hostile pillboxes that can fire at
it: more for a hot pillbox, much more for a damaged tank (less in a game
with opponents), and most for a boat, which one hit sinks. Tiles near the
last 8 places where the tank died count as dangerous too, so that a respawn
does not take a fatal path again.

### Builder

The brain counts how often the tank drives onto each tile on foot. While the
tank waits on a safe friendly base, the builder does the first of these
jobs that it can:

1. It puts a carried pillbox down 2 to 3 tiles from the base
   (`PillSpot`). A pillbox goes on any land tile but a base, and the game
   needs at most one step first, so the brain ranks the tiles by that step:
   a tile that takes a pillbox as it is (swamp, crater, rubble, grass), a
   road, forest (the builder cuts it first, and gets 4 trees), river (the
   builder builds a bridge first, for 2 trees on top of the 4 of the
   pillbox), and a wall (the tank shoots it to rubble from the base: the
   game does not let the builder put a pillbox on a damaged wall). A
   pillbox stops tanks, so a tile does not count when the pillbox on it
   would close the way between the base and the rest of the map, and tiles
   that the tank drives over often count less. A base with no tile 2 to 3
   tiles away takes a tile next to it.
2. It repairs a damaged friendly pillbox near the base.
3. It gets trees from forest within 8 tiles when the tank has fewer than its
   tree budget, from the forest that the tank crosses most first.
4. It builds a road on the tile within 8 tiles where a road saves the most
   time over the crossings so far. A road on river, swamp, crater or rubble
   saves 1.4 seconds for each crossing, and a bridge also keeps the river
   from taking shells and mines. The builder keeps 6 trees for a pillbox.

The builder works on a tile only when the tile is safe (`builderIsSafe`): no
hostile pillbox covers it, no enemy tank is within 10 tiles of it, and the
walk from the tank to it does not come within a tile of a fire line (see
Fire lines). The same check applies on a base and away from it.

The builder also stays in the tank while shells land on its way
(`predictsPillFire`): the shells in flight, and the next shell of each hostile
pillbox with the tank in its range or at the edge of it
(`BuilderHazards.expectedLandings`). A pillbox fires only at tanks, and its
shell explodes on the first thing that stops it, on the tank, or at the end of
its reach. So the ground near a tank that leaves the range is the most
dangerous place for its builder.

A tile counts as mined from the order to the builder on
(`WorldModel.plannedMine`), so that the tank does not plan a way over its own
new mine.

After a death of the builder, the brain works out where and when the new one
lands (`builderLanding`): it flies in a straight line at a constant speed to the
tile of the tank at the time of the death. A free tank drives there in time
for the landing (`meetsParachute`).

The tree budget (`treeBudget`) is what the brain needs now: 4 trees for each
carried pillbox, 2 for each wall that the next pillbox take needs, 20 when a
goal needs a boat, and 20 for roads and repairs, at most 40. A full stock of
40 is a waste, because trees grow back slowly. In a tournament game the tank
spawns without trees, so most trees come from the builder. While the tank
drives on foot with fewer trees than the budget, the builder gets trees from
forest within 3 tiles. The builder does not work in the range of hostile
pillboxes or within 10 tiles of an enemy tank.

When an enemy tank is 7.5 to 12 tiles from the tank, and the tank is nearly
still and has a builder, a carried pillbox and 4 trees, the builder puts one
pillbox down at once (`nearEnemyPillSpot`). The builder stays in the tank when
the enemy tank is nearer, because the enemy shoots the builder: in tests, half
of the builders that went out for a pillbox with an enemy tank within 7 tiles
died. The tile is 1 to 2 tiles from the tank, the enemy tank
is in the range of a pillbox there with no wall in between, the tank is
not on the fire line of the new pillbox, and the pillbox does not close the
way out from the tile of the tank. A pillbox on the map has 15 armour
and stays ours when the tank dies. A pillbox that the tank carries when it
dies has 0 armour and goes to the enemy. The brain puts at most 4 pillboxes
down in this way within 4 tiles of the tank.

In a game without opponents, the path search also prefers the tiles within 2
tiles of forest while the tank has fewer trees than the budget and drives to
explore, to attack a pillbox or to a hostile base. A race for a base, a
retreat, an escape and a fight keep the plain paths. With opponents, duels
showed that the detours cost more than the trees give.

A tank with fewer than `scarceTrees` goes up to `scarceTreeTiles` for forest: it
needs trees for the walls of a take, for roads, and to put the pillbox down. With
the trees for walls, it plans them before a fast pass (`wallsBeforePass`).

### Enemy pillboxes in the home

An enemy that wants a fort puts a pillbox of its own into it. That pillbox, an
intruder, covers a friendly base and is nearer to it than to any base of an enemy
(`isIntruder`). It fires at the tank in its own home and covers the enemy that
takes the pillboxes there. So the tank attacks it, or refuels for the attack,
before trees, raids and new bases (`clearsIntruders`). A defence does not stand
in the fire of an intruder, and does not end an attack on one.

The builder repairs a friendly pillbox in the range of an intruder while the tank
is out of that range. Within `closeRepairTiles` of the tank, it also repairs one
with an enemy tank near, but not within `closeRepairEnemyDistance`.

### Enemies without a builder

An enemy whose builder is dead cannot repair its pillboxes or build cover until
the new one has come down by parachute. `BuilderDeaths` notes a death when a
builder goes out of sight in plain view away from its tank, or comes down by
parachute. It also reads the announcements of the game (`messages`), which cover
the deaths out of its sight.

For `BuilderDeaths.absence`, or until the builder walks in sight, the tank goes
for the pillboxes of that enemy within `builderlessPillReach` before it gets trees
or bases, and it fights that tank from as far away as one that carries pillboxes
(`usesBuilderDeaths`).

### One pillbox for each base first

A base without a pillbox falls to any tank with some shells, and a covered one
seldom falls. So while a friendly base within `openBaseReach` has no cover and has
room for a pillbox, a covered base gets no second one (`coversEachBase`), and the
carried pillboxes go to the base without cover (`PillDelivery.Purpose.openBase`).
After that, the limits of `pillLimit` apply.

### What an enemy builder shows

A builder is in sight where its tank or its mine is not.

- **Hidden mines** (`SuspectedMines`, `notesEnemyMines`): when an enemy builder
  works on a tile and the tile looks the same afterwards, it probably laid a mine.
  `WorldModel.tile(at:)` then gives the mined kind of the tile, so paths, builder
  jobs and mine shots treat it as a mine in sight. The mark goes when the tile
  changes, when the tank drives over it, or when a shot there changes nothing.
- **Hidden tanks** (`HiddenTanks`, `findsHiddenTanks`): a tank in forest is where
  its builder came out or went back in. It counts as an enemy tank in sight
  (`EnemyTank.isHidden`) for 10 seconds, or until it shows itself.

### Trees for a goal

A goal that needs trees that the tank does not have starts a trip for trees
(`gettingTrees`): a wall or a blocker pillbox for a pillbox take (2 trees,
or 4 with a carried pillbox), the carried pillboxes (4 for each) and a boat
(20). Carried pillboxes come first: the trip starts as soon as the tank has
picked them up. The
tank drives to the nearest forest tile within 20 tiles that no hostile
pillbox covers, with no enemy tank within 10 tiles and a path of low cost. It
stops within 1.8 tiles of the tile and sends the builder for trees. The trip
ends when the tank has the trees that the goal needs and its tree budget, after
40 seconds, or when a hostile pillbox covers the tank. A trip that ends
without the trees that the goal needs blocks new trips for 30 seconds, or until
the tank is 10 tiles away (`TreeTripPause`), and
the goal then goes on as before, for example with an abandoned attack. After
a trip for a take, the brain goes back to the attack. After the other trips
it chooses its goal again.

### Forts

In attrition, the brain builds a fort: the friendly base with
the most friendly bases within 10 tiles, and those bases. The builder puts
up to 4 pillboxes around each base of the fort, and 2 around other bases.
Each pillbox is 2 to 3 tiles from its base, so the pillboxes of one base
cover each other. The tank takes its carried pillboxes to the fort when that
is at most 25 tiles farther than the nearest safe base, and stays on the
base until the builder has put them down. While it waits, it shoots the wall
that the next pillbox needs, in the state `refueling`. A base can still
have no tile, for example when only sea and walls that the tank cannot hit
surround it, or when each tile would close the way to the base. Then the
tank takes the pillboxes to the nearest other safe base that has a free
tile. On Everard Island each base has a tile. It attacks
pillboxes within 12 tiles of the fort that no other pillbox covers, to get
more.

A pillbox fires only at the nearest hostile tank, and each hit on it halves
its fire interval, also a hit by its owner. So when an enemy tank is in the
range of a friendly pillbox that fires slowly, the brain shoots that pillbox
until it fires each 12 ticks, and the builder repairs it later. It does so
only while the tank is clear of the fire lines of friendly pillboxes.

In quick expansion, the brain does not build forts: they cost time and
defend against nobody who is near.

### Fire lines

A friendly pillbox fires at the nearest enemy tank in its range of 8.5 tiles.
Its shell starts 0.5 tiles from the pillbox, and it hits each tank that it
meets, also a tank of its owner. It also kills a builder that it passes. So
the segment from the pillbox to that enemy tank is dangerous for our tank and
our builder. The world model keeps these segments (`fireLines`), cut short at
the first wall, forest, boat or pillbox on the way, and it treats a distance
of 1 tile from a segment as dangerous.

- The brain does not make a pillbox angry while the tank is on or within 1.5
  tiles of a fire line, and it stops when the tank comes onto one.
- A tank that stands and waits on a fire line (on a base, at forest, at a
  river) moves off it, in the state `escaping`. A tank that needs armour
  stays on its base. A retreat and the choice of a base to park on prefer a
  base off the fire lines, when one is within 25 tiles more.
- The builder does not go to a tile when its walk from the tank comes near a
  fire line.

### Walls

Paths to bases, exploration and pillbox attacks can go through walls: the
tank stops 3 tiles from the next wall on its path and shoots it to rubble.

## Simulator

The simulator (`Simulator/`) runs the game engine and one robot without the
app. It runs faster than real time and gives the same result for the same
seed. It writes a trace, events, a summary and a picture of each run. The
scenarios in `Simulator/Scenarios` and `Simulator/Islands` test a robot, and
`run-scenarios.py` compares the results with an earlier run.
[Simulator/README.md](../Simulator/README.md) describes how to use it.

Use the simulator for each change to a brain. A change that makes one
scenario better can make another worse, and only a full run shows that.
