# Robot progress report

This report covers the work on the robot brain on the branch
`claude/brain-on-develop`, from the simulator to duels between robots and
robot players in games against people.

## Summary

- **Simulator.** `xbolo-sim` plays a robot on a map, alone or against
  opponent robots, more than 100 times faster than real time, and gives the
  same game for the same seed. It plays open, tournament and strict games.
  20 scenarios, 48 random islands, a scenario runner and a duel runner test
  each change. See [Simulator/README.md](../Simulator/README.md).
- **Interface version 3.** A robot gets what a player sees, as exact numbers:
  the exact angle, speed and heading of the tank, the gun, the builder, the
  lists of pillboxes, bases and players, chat, and the tick. It can send chat
  messages and leave alliances. Version 2 robots work without changes. See
  [INTERFACE.md](INTERFACE.md).
- **Brain.** The robot captures every base on Everard Island and on 48
  random islands, attacks and captures pillboxes, puts them down to defend
  its bases, shoots through walls on its way, fights enemy tanks, takes a
  boat to other islands, and builds a boat when it needs one. The builder
  gets trees on the way and builds roads and bridges on the slow tiles that
  the tank crosses most. In open duels the robot holds clearly more bases
  than the three earlier robots that the duels test.
- **Forts and sieges.** With opponents, the robot builds a fort around its
  best group of bases, makes its pillboxes fire fast at an enemy tank, and
  attacks the pillboxes that guard an enemy's bases. It refuels before it
  explores when it is out of shells, picks up dead pillboxes near it first,
  and fetches a builder that cannot walk back.
- **Robot players.** `xbolo-brain` joins a game over the network as a robot
  player and records the game. The Robots menu of the app adds robot
  players to the current game. See
  [Brain Client/README.md](../Brain%20Client/README.md).

| Test | Original brain | Now |
|---|---|---|
| Small scenarios | 0 of 12 pass | 40 of 40 runs pass, in 20 scenarios |
| Everard Island, 10 minutes, 8 seeds | 2 bases in 3 seeds, 5 deaths | 88 of 88 bases, 6 deaths |
| Everard Island, 30 minutes, 24 seeds, open | — | 264 of 264 bases, 183 pillboxes, 87 deaths |
| Everard Island, 30 minutes, 24 seeds, tournament | — | 264 of 264 bases, 187 pillboxes, 72 deaths |
| 12 islands, 5 minutes | 44 bases, 97 deaths | 78 of 78 bases, all 12 pass |
| 24 islands used in tuning, 5 minutes | — | 149 of 149 bases, 48 of 75 pillboxes, 6 deaths |
| 24 other islands, 5 minutes, not tuned | — | 141 of 141 bases, 46 of 91 pillboxes, 13 deaths |

The robot captures all 11 bases of Everard Island in a median of 4.3
minutes.

## Benchmark

`Simulator/benchmark.py` runs the same tests after each main change. Each
line is the median of 24 games of 60 minutes alone on Everard Island.

| Commit | Game type | All bases | All bases and pillboxes | Pillboxes at 30 / 60 minutes | Deaths |
|---|---|---|---|---|---|
| e9e2ee7 | Tournament | 24 of 24, 5.2 min (worst 9.2) | 0 of 24 | 7 / 11 of 16 | 86 |
| e9e2ee7 | Open | 24 of 24, 4.9 min (worst 6.4) | 0 of 24 | 8 / 10.5 of 16 | 80 |
| b3db80f | Tournament | 24 of 24 | 4 of 24 | 12.5 / 15 of 16 | 31 |
| b3db80f | Open | 24 of 24 | 10 of 24 | 13 / 15 of 16 | 47 |
| after b3db80f | Tournament | 24 of 24, 5.0 min (worst 5.7) | 24 of 24, 36.6 min | 13 / 16 of 16 | 39 |
| after b3db80f | Open | 24 of 24, 3.9 min (worst 6.2) | 24 of 24, 35.0 min | 14 / 16 of 16 | 43 |

"After b3db80f" is the commit that ends the freezes. From there on, the robot
holds every pillbox of Everard Island in an hour alone.

## Duels

`Simulator/duel.py` plays duels of 10 minutes on Everard Island, 128 seeds
in each direction, 256 games in all. It takes about 4 minutes.

The bases at the end of one duel vary much: a small event early in a game
changes the rest of it. So the table gives the mean difference between the
two robots of the bases that each held over the whole game, with its
standard error. A difference of less than about 0.4 bases per game is not
clear.

| Robot | Opponent | Deaths | Opponent deaths | Bases at the end | Bases held, difference per game |
|---|---|---|---|---|---|
| Before the risk changes | With boats and repairs | 557 | 405 | 1434 against 1342 | +0.16 ± 0.19 |
| Retreat at 10 armour | With boats and repairs | 619 | 460 | 1453 against 1340 | +0.39 ± 0.18 |
| Now | With boats and repairs | 683 | 458 | 1526 against 1267 | +0.64 ± 0.18 |
| Now | With fights | 625 | 467 | 1529 against 1242 | +0.71 ± 0.17 |
| Now | Before fights | 278 | 740 | 1552 against 1244 | +0.86 ± 0.17 |

On 128 other seeds, the robot now holds +0.83 ± 0.18 bases per game more
than the robot with boats and repairs, against +0.16 ± 0.18 before the
risk changes. These duels were open games.

### Tournament duels

Most people play tournament games, so the duels are tournament games now.
In a tournament game a tank spawns with 2 shells for each neutral base, and
without mines or trees. A death costs more: after the neutral bases are
gone, the tank spawns without shells and must refuel before it can attack.

| Robot | Opponent | Deaths | Opponent deaths | Bases at the end | Bases held, difference per game |
|---|---|---|---|---|---|
| Before roads | With boats and repairs | 506 | 408 | 1453 against 1354 | +0.24 ± 0.17 |
| Before roads, careful profile with opponents | Before roads | 408 | 415 | 1364 against 1442 | −0.28 ± 0.17 |
| Now, with roads | Before roads | 453 | 420 | 1427 against 1381 | +0.08 ± 0.15 |

The lead over the robot with boats and repairs is smaller than in open
games. The fast risk profile still holds more bases than the careful one,
with almost the same deaths, so it stays. Roads make no clear difference in
duels.

### Robots with other goals

Duels between versions of one brain share its blind spots: neither robot
takes pillboxes early, so a fort or a siege has nothing to work against.
So the robot is now also tested against a pool of variants of itself, each
with its own switches, and in four-player games (`Simulator/ffa.py`). The
racer is the robot before forts and sieges, and the fortifier is the robot
with them. All results are tournament games, 256 duels of 10 minutes unless
the table says otherwise.

| Robot | Opponent | Bases held, difference per game |
|---|---|---|
| Fixes, with a siege on any pillbox | Racer | −0.33 ± 0.14 |
| Fixes, with a siege on any pillbox | Fortifier | +0.10 ± 0.15 |
| Fortifier, with a siege on any pillbox | Racer | −0.39 ± 0.14 |
| Fixes without a siege | Racer | +0.07 ± 0.15 |
| Fixes, with a siege on enemy pillboxes only | Racer | +0.03 ± 0.15 |
| Fortifier, with a siege on enemy pillboxes only | Racer | +0.01 ± 0.15 |
| Now | Racer | +0.01 ± 0.14 |
| Now, 30 minutes | Racer | +0.32 ± 0.21 |
| Now, first of four players, 128 games | Three racers | +0.01 ± 0.12 |

The fixes are: refuel before exploring when out of shells, refuel under a
calm pillbox, fetch the builder, and the siege. A siege on neutral pillboxes
cost about 0.4 bases per game in duels: in robot duels the pillboxes that
guard an enemy's bases are mostly neutral, and an attack on them costs time
that the race for bases needs. A person's bases are guarded by the person's
own pillboxes, so the siege takes only those.

Alone, the fort cost pillboxes: 12 of 24 games of 30 minutes passed, with
120 pillboxes against 187. A fort defends against nobody there, so the robot
builds forts only in a game with opponents. Alone, the robot now passes 24 of
24 tournament games of 30 minutes with 197 pillboxes and 76 deaths, against
187 and 72 for the racer, and 20 of 24 open games with 197 pillboxes and 91
deaths, against 183 and 87.

### The wall take

The classic guides take a pillbox from behind walls. In xbolo a wall stops 5
shells, a friendly pillbox 15, and after 4 hits a pillbox fires every 6
ticks while a tank fires every 13. So the robot puts one block next to the
pillbox, on its line of fire to the tank, and fires past it.

| Robot | Alone, tournament: pillboxes, deaths | Alone, open: pillboxes, deaths | Duels against the robot without walls, 10 and 30 minutes |
|---|---|---|---|
| Without walls | 197, 76 | 197, 91 | — |
| Two walls | 157, 72 | 159, 71 | — |
| One wall | 174, 66 | 192, 65 | −0.00 ± 0.16, +0.06 ± 0.22 |
| Now: one block on the tank's side, a carried pillbox when there is one | 180, 72 | 195, 69 | −0.01 ± 0.16, +0.03 ± 0.22 |

The games alone are 24 games of 30 minutes on Everard Island. Two walls cost
a second trip of the builder, and the second wall rarely fits a line that
the tank's own shells can pass. In small scenarios with one pillbox, the
block made the take 14% faster on open grass, and in one forest case the
first sortie killed the pillbox. A firing spot on the far side of the
pillbox made the tank drive past it, so the plan uses only spots on the
tank's side.

### Pillbox takes

`take-range.py` plays short games alone with one or two neutral pillboxes and
measures each take from the first entry into a pillbox's range to the last
capture (24 games for each setup).

| Setup | `brain`: taken, median time, armour lost | Now |
|---|---|---|
| One pillbox on open grass | 24 of 24, 38 s, 42.7 | 24 of 24, 24 s, 5.6 |
| One pillbox near the base | 24 of 24, 23 s, 48.5 | 24 of 24, 22 s, 6.0 |
| One pillbox near forest | 24 of 24, 51 s, 42.1 | 24 of 24, 41 s, 7.1 |
| Two pillboxes that cover each other | 22 of 24, 110 s, 81.4 | 24 of 24, 95 s, 16.9 |
| One pillbox in swamp | 15 of 24, 91 s, 87.0 | 21 of 24, 77 s, 25.2 |

The FAQ of rec.games.bolo gives about 30 seconds for a lone pillbox. What
made the difference:

- **The way out.** A pillbox gives each shell the sideways speed of the
  tank, so a tank at a steady velocity is always hit, and only a change of
  velocity makes shells miss. A tank that brakes and lets the hits push it
  out takes about 5 hits. One that turns to face away while it accelerates,
  as soon as the last wall falls, takes almost none. An exit across the
  line of fire (110°) was the worst. The way out turns from deep water and
  walls, and the tank brakes in time at the end, so that it does not slide
  into water.
- **Walls for every take, and a second sortie.** Two walls take a full
  pillbox to about 8 armour. Then the builder builds the walls again, as
  few as the next sortie needs, and the tank goes back in when the pillbox
  is cool enough for that sortie to kill it.
- **Shells in flight.** A pillbox's shells in flight still hit after it
  dies. The tank now waits out of their way before it drives over the dead
  pillbox. Before, it drove into them and took 2 or 3 hits.
- **Road lanes.** On swamp the tank took about 8 hits on the way out. The
  builder now lays road on the slow tiles of the lane first.
- **The dead pillbox next to a live one.** A rule that left it until the
  live one died too cut the armour of pair takes from 23.5 to 17.7 on the
  range, but alone on Everard Island the robot held 1 to 1.5 fewer
  pillboxes at 30 minutes, and on Training Barrage 42 instead of 48. It is
  gone. Now, with no enemy tank near and the live pillbox calm, the builder
  walls the live pillbox off and the tank drives in behind the wall. That
  gives the same 16.9 armour, and alone it is level.

Alone on Everard Island the robot now holds 9.0 and 11.0 pillboxes at 30
minutes in tournament and open games, against 9.0 and 10.0, with 67 and 79
deaths against about 100 and 97. Against `brain`: pillbox duels +0.16 ±
0.07 pillboxes and +0.08 ± 0.06 defended bases, open duels +0.07 ± 0.02
pillboxes, four-player games +0.04 ± 0.03, tournament duels level in bases
(−0.08 ± 0.14), 43 of 43 scenarios with 92 pillbox captures against 62, and
Training Barrage 48 of 48.

**The Everard take range** (`everard-range.py`) takes each of the 16
pillboxes of Everard Island alone, 6 games each, 10 minutes each. Its first
run showed that walls make the difference: where a wall plan works, a take
costs 11 to 26 armour, and without one 40 to 77. The worst was pillbox 13,
in a lake: 172 armour and 33 hits per take, and 3 of 6 taken. Two changes
(2026-12-20):

- **Causeways.** A wall on a river tile needs road under it. The builder
  now lays a road causeway out from the shore to the wall tile, and the
  tank gets the trees first.
- **The gun reaches.** At a firing spot near the edge of the gun's reach,
  the gun stopped 0.02 tiles short of the point where the tank fires: 0.15
  tiles past the entry into the pillbox tile. The tank then aimed correctly
  behind its wall and never fired until the wall fell. The gun now always
  rises to 0.2 tiles past the entry, and the tank sets the range on its way
  in.

| Everard range | `brain` | Now |
|---|---|---|
| All pillboxes | 73 of 96 taken, 53.4 armour, 9.6 hits | 75 of 96, 38.9 armour, 6.9 hits |
| Pillbox 13, in a lake | 3 of 6, 172 armour, 387 s | 5 of 6, 37 armour, 161 s |
| Pillbox 1 | 61 armour | 18 armour |
| Seconds from entering range to the first shot | 0.8 to 2.6 | 0.6 to 2.2 |

The take range, the duels, the four-player games and the pillbox duels are
level, and 43 of 43 scenarios pass with 103 pillbox captures against 92.
Alone on Everard Island the robot holds 10.0 and 11.0 pillboxes at 30
minutes (tournament and open), with 85 and 67 deaths. A rule that aimed
only where a shell crosses at least 0.3 tiles of the pillbox tile cost 1 to
2 armour per take on the take range and gave nothing, so it is gone.

Still open on the Everard range: at the lake the planner finds room for one
wall, so a sortie lasts about a second. Pillboxes 9, 10 and 14 get no wall
plan and cost 50 to 77 armour. Pillbox 0, in a wall maze, is never taken.

**The lane take of the rec.games.bolo FAQ** (2026-12-20). The FAQ puts two
buildings on spaces #2 and #3 of a straight line out from the pillbox, and
the tank fires from the next lane over: “if you have a pb, use a pb in
space #3”. A pillbox aims at the centre of the tank, so in that lane its
shells hit the walls, while the tank's shells pass them to the corner of
the pillbox tile. Our first tests set this layout aside, because they fitted
walls to a firing spot that the planner had already chosen. That was wrong:
the plan must start from the lane (`WorldModel.laneWallTake`).

On the take range the tank starts next to its base, where the robot puts a
carried pillbox down before it sees the target. So these numbers come from
a build that kept the pillbox, a rule that cost `pill-open` its pillbox and
is not in the robot:

| Take range, one carried pillbox | Other wall takes | Lane take |
|---|---|---|
| Open grass | 24.0 s, 5.4 armour | 12.1 s, 5.0 |
| Forest near | 41.1 s, 7.1 | 31.3 s, 6.2 |
| Two pillboxes | 93.7 s, 16.2 | 74.8 s, 14.0 |

- **The pillbox matters.** With two walls alone the lane take cost more
  armour than the other wall takes (8.8 against 5.6 on open grass). The
  walls stop 10 shells, and an angry pillbox fires about two shells for each
  hit of the tank, so the walls fall at about 11 hits. A pillbox on space #3
  stops 15 shells more. So the brain uses the lane take only when the tank
  carries a pillbox. The builder builds the wall on space #2 first: a
  pillbox on space #3 blocks its way to space #2.
- **Rejected: the first rush and the early exit.** The FAQ rushes the
  pillbox first for one hit, and leaves the lane before the walls fall. The
  rush cost one or two hits and a refuel trip. The tank needs about 1.2 s
  to turn and 0.2 s to leave the range, and an angry pillbox breaks two
  walls in about 1.2 s, so an early exit still took the hit and added a
  sortie. The code is in `build/bench/lane3.patch`.
- **Rejected for the other wall takes: a timer from the staging tile.** The
  time for the walls starts when the brain makes the plan. For a lane take
  it starts when the tank is within 3 tiles of the staging tile, with 30 s
  for the drive, because the lane can lie on the far side. For the other
  wall takes the same rule cost Training Barrage 5 of 48 pillboxes.

On the Everard range with one carried pillbox, the robot loses 36.3 armour
per take against 37.7, in a mean of 150 s against 157 s. Pillboxes 4, 5, 11
and 13 cost 7 to 22 armour against 11 to 41. Robot games seldom give a
carried pillbox at the moment of a plan, so the duels, the four-player
games, the pillbox duels, Training Barrage (48 of 48) and the robot alone are
unchanged, and 43 of 43 scenarios pass (99 pillbox captures against 103).

### Games against a person

Three games against a person with two or three robot players showed:

- **No shells.** The robots ran out of shells and then explored for 54 to
  85% of the game. Most of their bases were in the range of a neutral
  pillbox, so none was safe to refuel on.
- **Guarded bases.** The robots never attacked the person's bases, because
  the person's pillboxes covered them, and the brain attacked live
  pillboxes only when no base was left to take.
- **The person's play.** The person took a neutral pillbox in the first
  minute, put a pillbox down next to each base just captured, and carried
  pillboxes forward to cover attacks on the robots' bases.
- **Dropped pillboxes and builders.** A robot left a pillbox that it
  dropped at a death, and builders stayed where a river stopped their way
  back.
- **After the fixes.** In the next game the robot laid siege to the
  person's pillboxes 24 times and took two of them, but the sorties cost it
  much armour: 66 of its 113 hits came from pillboxes. The other robot lost
  all its bases, and a tank without bases has no shells in a tournament
  game.

The simulator and the robot players counted a pillbox that another tank
carried as carried by the player. In duels this made the pillbox counts too
high; now a pillbox counts as carried only when the player's tank carries
it.

## What changed

### Simulator and tests

- The engine's client and server can run in one process without the
  network, one tick at a time. The app works as before.
- `xbolo-sim` writes a trace, events, a summary, a map picture and frames.
  `run-scenarios.py` runs scenarios in parallel and compares results.
- Scenarios test one skill each: steering, corners, forest, rivers, boats,
  walls, hostile bases, pillboxes. `everard-island` and `everard-pills` test
  a real map. `generate-islands.py` makes random islands.
- The simulator counts base and pillbox captures and placed pillboxes, and
  it records the real fire interval of each pillbox, to test the robot's
  estimates.
- `--dump-tiles` prints the map that the player saw around a point.
- Opponent robots each run in their own process, and the first process
  relays the tank updates between them. Each opponent writes its deaths and
  lost armour. `duel.py` plays duels in both directions.
- A `hit` event records each hit on the tank, with the distances to the
  nearest enemy tank and to the nearest live pillbox that is not the
  player's. They show what likely fired.
- `--game-type` and the `gameType` of a scenario play open, tournament or
  strict games. `everard-tournament` plays Everard Island alone in a
  tournament game, and `everard-duel` is a tournament game now.
- The summary counts the ticks of movement on fast, grass, forest and slow
  terrain, and lists the slow tiles with the most movement.
- `duel.py` deletes the trace of each duel, because 256 traces take about
  1.6 GB.
- `arena.py` plays short fights to the first death between two robots in a
  walled square, in pairs of mirrored games. `tune-fight.py` searches for
  the constants of the classical fight controller there with a separable
  CMA-ES, and `train-fighter.py` trains the network of the network fight
  controller with an evolution strategy against a pool of opponents. Both
  need a robot built with `build-tuning.sh`.
- The trace records the builder while it is out of the tank: its status
  (`bs`) and its position (`bx`, `by`).
- `duel.py` and `ffa.py` measure defence too (`gamestats.py`): the
  defended bases held over the game (the bases that a live pillbox of the
  owner covers), the pillboxes held, the bases and pillboxes lost per game,
  and the share of the time in which a live pillbox of a base's owner covers
  the base. In 256 tournament duels between equal robots, each robot loses
  about 6.6 bases per game, and a pillbox of the owner covers a base about 2%
  of the time.
- `arena.py` plays varied fights: each tank starts with its own armour (15
  to 40) and shells (8 to 40), and half of the tanks start moving (the
  scenario field `stocks`). A fourth layout, `mixed`, has patches of swamp,
  rubble, craters and forest, and lengths of road. The tool prints a
  scorecard of each robot: wins, aim, hits taken, evasion, time to win,
  armour left after a win, movement on slow ground and in forest, and
  builder deaths. The summaries give the builder deaths of each player and
  the movement of opponents on each class of terrain.
- `range.py` is a shooting range: the simulator drives a target tank itself
  in a pattern (still, straight, circle or zigzag) at a set speed (the
  scenario field `opponentScript`), and the tool prints the share of the
  robot's shells that hit, the kills and the shells for each kill.
- `drive-report.py` measures driving from the traces: the speed on straight
  runs as a share of the top speed on the terrain, the braking, the turning,
  the turns the other way within half a second per 10 tiles, the changes of
  heading per 10 tiles, and the distance from the planned path. The trace
  gives the class of terrain under the tank (`tc`) and the gun range (`gr`).
  `diagonal-grass` does not test a diagonal on grass: the tank makes most of
  the trip along the coast in its boat, which is faster.
- `train-fighter.py` puts earlier versions of the network into the pool of
  opponents (self-play), and writes the scorecard of each check. The fight
  network reads the terrain of 5 tiles around the tank.

### Robot players

`xbolo-brain` runs the engine's network client in real time, as the app
does, and steps a robot on each tick. Each robot player is one process,
because the engine keeps one client in each process. The Robots menu of the
app has **Add Robot Player**: the app starts `xbolo-brain` from its bundle
with the address and the password of the current game. The running robot
players show at the end of the menu with a check mark, and choosing one
takes it out of the game. Each robot player records its game, with the true
positions of all tanks, under `~/Library/Application Support/XBolo/Robot
Games`.

### Robot interface

Version 3 follows the rule of the original Bolo brain interface: a robot
gets what a player sees, and nothing more. The new fields replace guesses:
the brain no longer scans 65,536 tiles on each tick to find bases and
pillboxes, and it knows which bases and pillboxes it has not seen.

### Brain

- **Steering.** Pure pursuit along the path, corner speeds from the turn
  radius on each terrain, and braking in time for corners and arrivals.
- **Danger.** The real pillbox range and cover, more danger for hot
  pillboxes and for a damaged tank, and refuel bases out of pillbox range.
- **Pillbox attacks.** Short sorties from the edge of the gun's reach, with
  an estimate of each pillbox's fire interval. See
  [ARCHITECTURE.md](ARCHITECTURE.md).
- **Walls.** Paths can go through walls, which the tank shoots to rubble.
- **Builder.** The builder puts captured pillboxes around friendly bases,
  off roads and off the tiles that the tank uses. It gets trees from forest
  next to the tank while the tank drives, because a tank spawns without
  trees in a tournament game. While the tank waits on a base, it builds
  roads and bridges on the slow tiles nearby that the tank crossed most.
- **Tank fights.** The brain aims where its shell meets an enemy tank, keeps
  3.5 to 5.5 tiles away, and attacks a hostile base only when no pillbox
  covers it.
- **Boats.** Paths can lead back to a boat and across the sea, landings go
  through rivers to keep the boat, and the builder builds a boat on a river
  when the tank needs one.
- **Exploration.** The brain explores only while bases or pillboxes are
  unseen, and it goes where the most unknown map is near.
- **Shells through a hostile base.** A shell explodes on a hostile base only
  while the base has 5 armour or more, and the estimate of a base cannot see
  the refuelling of its owner. Now the estimate (`HostileBaseArmour.swift`)
  keeps the shots at a base. A shell of the tank that shows inside the tile
  of the base or beyond it, on the line of a shot, sets the estimate to 4 or
  less. The tank then drives onto the base and stops firing at it. Measured
  against the earlier robot (HEAD 564e2a6): tournament duels, 128 seeds in
  both directions, -0.01 ± 0.14 bases held over the game; open duels
  +0.12 ± 0.12; four-player games, 64 seeds, +0.10 ± 0.05. Per game in 256
  tournament duels (A, B): hostile captures 7.74, 7.88; failed tries
  ("stops the tank") 2.19, 2.18; shells fired at bases, from the traces of
  the first seat, 21.3, 31.4. A shell passed a base 0.71 times per game in A
  (0.50 in open duels). The change saves about 10 shells per game and does
  not change the result in the simulator, where an estimate is rarely too
  high. The scenario `hostile-base-weak` (a base with 3 armour, map
  character `W`) tests the detection. Scenarios: 41 of 41 with the new one.
- **Refuelling over the bases.** The brain keeps the stocks of each friendly
  base with the tick of the sighting and estimates the stocks now
  (`BaseStocks.swift`). It chooses the base by the cost in ticks of the
  drive, the refuel time and the shortage that the base leaves
  (`RefuelPlanner.swift`). On a base that has nothing more to give, the tank
  goes on when it has armour 15 above the retreat armour and 10 shells, else
  it goes to a better base, else it stays. In 30-minute tournament games with
  the same robot in every seat, 16 seeds, first player (new, earlier):
  three players, share of the time in `refueling` 17.5% and 21.3% (last 5
  minutes 17.7% and 23.4%), bases held 4.05 and 4.05, deaths 11.4 and 8.3;
  four players, share 18.0% and 15.2% (last 5 minutes 16.7% and 15.9%),
  bases held 3.03 and 3.03, deaths 14.0 and 13.1. The simulator does not
  show the 75% of the real game, so the effect there is small. Tournament
  duels, 128 seeds in both directions: +0.16 ± 0.14 bases held over the game
  (606 and 589 deaths); open duels +0.13 ± 0.12 (636 and 665); against the
  robot with only the first change +0.04 ± 0.14; four-player games +0.10 ±
  0.06. Scenarios: 40 of 41. `everard-duel` seed 4 has 7 deaths, and the
  limit is 5: the deaths come on retreats and on bases, as in the
  earlier robot's other seeds, and the total deaths of the duels do not rise.
- **Safety.** No attacks on pillboxes near spawn points, a careful approach
  to bases on the coast, no refuelling on an empty base, more danger near
  the places where the tank died, and a hostile base that stops the tank
  closes for a minute.
- **Risk with opponents.** In a game with opponents, the tank retreats to
  refuel at 10 armour, not 15, and a damaged tank fears pillboxes at most
  twice as much as an undamaged one, not 8 times. A respawn gives full
  stocks after 3 seconds, so in a race for bases a long trip to a base or a
  long detour costs more than the risk of a death. Alone, the brain plays as
  before.
- **Blocked ways.** An enemy tank that stops the tank, for example on a road
  between walls or in front of a base, closes its tile to paths for 10
  seconds, so that the path goes around it. Before, two tanks could push
  against each other for minutes.
- **Base capture.** The brain estimates the armour of each hostile base
  (`HostileBaseArmour.swift`): 0 after a player takes the base from another
  player, 90 after a player takes it from neutral or when the brain sees it
  first, plus the refill, minus 5 for each shell that the tank fires at it.
  The tank drives onto a base with an estimate below 10, and also after 6
  hits, because the estimate can be too high. When the base obstructs the
  tank for 0.4 seconds, the tank shoots again. A base with an estimate below
  10 needs no shells, so the tank does not leave it for shells, and after a
  refuel the base choice prefers a weakened base. Before, a tank that shot a
  base down left it for shells and captured it only when it got stuck.
  Against the brain before: +0.90 ± 0.15 bases held in 256 tournament
  duels, +1.10 ± 0.13 in 256 open duels, and +0.47 ± 0.13 as the first of
  four players in 128 tournament games. Deaths rose by 5% in duels and by
  23% in four-player games.
- **Fire lines of friendly pillboxes.** A friendly pillbox fires at the
  nearest enemy tank in its range, and its shell hits each tank on the way,
  also our tank, and kills a builder that it passes (`shelllogic`,
  `shellcollisiontest` and `killpointbuilder` in `client.c`). In a real game,
  a robot stood on its base between its own pillbox and the person's tank,
  made the pillbox angry, and died of the pillbox's fire. The world model now
  keeps the segment from each live friendly pillbox to its target
  (`FireLines.swift`). The brain does not make a pillbox angry while the tank
  is within 1.5 tiles of a segment, a tank that waits on a segment moves off
  it, a retreat prefers a base off the segments, and the builder does not
  walk to a tile when its route comes within a tile of a segment. A fire
  line is rare in duels: in 256 tournament duels the brain left a line 1
  time, and it made a pillbox angry 10 times against 11 times before.
  Against the brain before, parts 1 and 2 gave -0.00 ± 0.13 bases held in
  256 tournament duels (554 deaths against 556) and -0.01 ± 0.12 in 256 open
  duels (624 against 628).
- **Builder safety on bases.** On a base, the builder put pillboxes down and
  repaired pillboxes without the check `builderIsSafe`, which the rules away
  from a base had. Both now use it, and it also looks at the fire lines.
  Before, a robot sent its builder to repair a pillbox in the line of fire,
  and the builder died.
- **A pillbox when an enemy tank is near.** A tank that dies drops its
  pillboxes with 0 armour, and the enemy takes them. A pillbox on the map
  has 15 armour and stays ours. So when the tank is nearly still, has a
  builder, a carried pillbox and 4 trees, and an enemy tank is 7.5 to 12
  tiles away, the builder puts one pillbox down 1 to 2 tiles from the tank,
  on a tile that has the enemy within 8 tiles, a clear line of fire, and
  the tank off the line (`nearEnemyPillSpot`). With the enemy nearer, about
  half of the builders died (4 of 8, and 5 of 7 in two tests), so the rule
  waits until the enemy is farther away. It is rare: 2 times in 256
  tournament duels.
- **The tree budget.** The tree stock of 12 and the reserve of 20 on a base
  are now one budget (`treeBudget`): 4 trees for each carried pillbox, 2 for
  each wall that the next pillbox take needs, 20 when a goal needs a boat,
  and 20 for roads and repairs, at most 40. A reserve of 20 and one of 12
  were even in duels (-0.06 ± 0.14 bases held in 256 tournament duels);
  the brain keeps 20, because roads, walls, boats and repairs all take
  trees. The trip for the trees of the
  carried pillboxes is now the first goal after a retreat or an escape, and
  the builder cuts forest on a base until the tank has the budget. While the
  tank carries pillboxes to put down (not the one blocker in quick
  expansion), it uses the careful risk profile and does not attack hostile
  bases. In 256 tournament duels, a dying tank dropped 9 pillboxes against 7
  for the brain before, and in 256 open duels 3 against 8.
- **Bases without a free tile.** On Everard Island, bases 4 (121, 123) and 6
  (139, 125) lie in a maze of walls and roads. The 20 tiles that are 2 to 3
  tiles from the base hold only wall and road, so `pillPlacementSpot` finds
  no grass, swamp, crater or rubble tile. A wider ring does not help,
  because the builder walks in a straight line and the walls stop it. The one
  tile that robot B used, (139, 122), was rubble from a shot wall, and
  the busy-tile rule then took it. The brain took the pillboxes to the fort
  base, found no tile there, and carried them. Now the delivery goes to the
  nearest other safe friendly base that has a free tile.
  Together, parts 1 to 5 give -0.02 ± 0.14 bases held in 256 tournament
  duels (545 deaths against 551), -0.02 ± 0.12 in 256 open duels (628 against
  637), and -0.02 ± 0.02 as the first of four players in 128 tournament
  games (260 deaths against 272). The 40 scenarios pass 40 of 40, and the
  brain before passes 39 of 40.
- **A pillbox tile at every base.** The game lets the builder put a pillbox
  on swamp, crater, road, rubble and grass, and on forest or river after one
  step. The step is a cut of the forest (the builder gets 4 trees), a bridge
  on the river (2 trees), or shots at a wall. The client does not let the
  builder put a pillbox on a damaged wall (`getbuildertaskforcommand` in
  `client.c`), although the server accepts it, so the tank shoots a wall 5
  times to rubble. A new
  `PillSpot` (a tile and its preparation) replaces the bare tile of
  `pillPlacementSpot`. The best tile is a plain land tile, then a road, then
  forest, river and wall, and within one kind the tile farthest from the other
  pillboxes. A tile does not count when its pillbox would close the way
  between the base and the rest of the map (`pillKeepsWayOpen`: a walk on
  foot from the base to a tile 6 tiles away, with the new pillbox and the
  live pillboxes as walls). The tiles that the tank crosses often are now a
  cost of 1 tile of spread for each crossing (6 at most) and not an
  exclusion. A base with no tile 2 to 3 tiles away takes a tile next to it.
  In `refueling` the tank shoots the wall of the chosen tile, and it gives
  the tile up after 8 seconds. `canPlacePill` also takes road, and
  `nearEnemyPillSpot` also needs the way out from the tank to stay open.
  Spots on Everard Island with the whole map known and no neutral pillbox
  (before: none for bases 0, 2, 4, 5 and 6): base 0 (129, 104) a bridge on
  the river at (129, 102); base 2 (86, 110) the road at (88, 110); base 4
  (121, 123) the wall at (124, 123), which the tank shoots, then 3 more
  walls next to the base; base 5 (108, 124) a bridge at (108, 122); base 6
  (139, 125) the wall at (139, 122), then 3 more next to the base. Bases 1,
  3, 7, 8, 9 and 10 keep their plain tiles. Measured against the earlier
  robot (HEAD 74ae80b, same logs), the same seeds in both directions:
  tournament duels, 128 seeds, +0.02 ± 0.14 bases held over the game (597
  deaths against 606), open duels +0.00 ± 0.13 (684 against 671), four-player
  games, 64 seeds, +0.01 ± 0.01; 41 of 41 scenarios (the earlier robot
  passes 40: `everard-duel` seed 4 had 7 deaths). Pillboxes are rare in these
  games: A put down 30 and B 27 in 256 tournament duels. The test
  `everard-pills` as a tournament duel (30 minutes, 64 seeds in both
  directions) gives more: +0.14 ± 0.31 bases held, 902 deaths against 941. A
  (B) made 131 (105) tries to put a pillbox down, 2 (0) failed, 13 (0) were
  bridges, 8 (0) were shots at walls, 0 (0) were cuts of forest, and 3 (23)
  went to another base because the fort base had no tile. Of the first
  player, the friendly pillboxes within 4 tiles of a friendly base at the end
  were 0.161 (0.119) for each base. In 16 games of 30 minutes with 3
  players and the same robot in every seat (first player, new and earlier):
  bases held 4.14 and 4.05, bases at the end 4.56 and 4.00, deaths 11.0 and
  11.4, friendly pillboxes at the end 6 and 6 in the 16 games. The change
  needs pillboxes to matter: with 7 pillboxes in 16 long games, it does
  not show in the bases. The forest cut did not happen in these games. Two
  small maps tested it (a base in forest, and a base in river): both place
  a pillbox.
- **Pillboxes that cover a friendly base, and the firing spot.** In a
  tournament game of 47 minutes against a person, two robots took 1
  pillbox each, and the person took 11 of 16. In 24 games of 30 minutes with
  3 robots, the earlier brain started 340 attacks on pillboxes, and gave
  185 up with "no firing spot" (54%). Of its 69 sorties, 40 ended because a
  hit pushed the tank out of the reach of its gun, with 26.6 armour left and
  7.7 on the pillbox, and 10 ended at once with 39.5 armour left because the
  tank lost its clear line for a moment. "Out of range of pillbox N" is only
  the message at the end of a sortie. The firing spots lie at 6.3 to 7 tiles,
  at the edge of the 7 tiles of the gun, so one hit (0.5 to 1 tile) is
  enough. The brain now: (1) takes a live pillbox that covers a friendly
  base before the other live pillboxes, after the bases and the
  exploration (`guardPillTarget`); (2)
  drives back in after a hit and fires on, down to 20 armour, and drives
  back to the spot for half a second when it loses the line; (3) looks for
  a way to a firing spot before it picks a pillbox (`attackWay`): a plain
  spot, a spot behind forest or walls that cost at most 6 shells
  (`FiringSpots.swift`), or the wall take, and it picks the cheapest
  pillbox with a way, so that a pillbox without a way is not a target; (4)
  does not use a tile that the player has not seen as a firing spot or as
  room behind it; (5) lets a siege of an enemy's pillbox wait while a
  neutral pillbox is ready; (6) refuels under a calm pillbox that covers a
  base while the tank lacks 35 armour or 20 shells, and leaves as soon as it
  has them; (7) plans a path to the other base at once when a retreat finds
  no path (before, two blocked bases cost two full searches in each step,
  and one game of 30000 steps took more than 8 minutes). In a game with
  opponents, (1) and the ways behind cover and walls need 2 minutes
  without an enemy tank within 30 tiles. Measured against the earlier brain
  (HEAD 3aa3248) on the same seeds, both directions: tournament duels, 128
  seeds, -0.09 ± 0.15 bases held (579 deaths against 608); open duels
  -0.12 ± 0.12 (672 against 679); four-player games, 64 seeds, -0.07 ± 0.04
  (270 against 269); 30-minute tournament duels in `everard-pills`, 64
  seeds, +0.14 ± 0.29 (816 against 1048), with 1.28 against 1.09 pillboxes
  captured by the first player and 0.92 against 0.67 friendly pillboxes at
  the end; 16 games of 30 minutes with 3 players and the same brain in each
  seat, bases held 3.79 against 4.14 (-0.34 ± 0.36), at the end 4.12 against
  4.56, deaths 11.9 against 11.0, friendly pillboxes at the end 9 against 6
  in the 16 games. Alone on Everard Island for 60 minutes in 24 games each:
  all bases after 4.7 minutes in tournament games and 4.5 in open games (as
  before), pillboxes held at 30 and 60 minutes 9 and 15 (before 8 and 10),
  deaths 101 and 112 (79 and 79), and the take times of the 4 takes are the
  same. 43 of 43 scenarios pass, with the two new ones `pill-covers-base`
  and `pill-behind-forest`; the earlier brain passes 41 of 41 and fails
  these two. In the 30-minute duels, A (B) gave up 6 (437) attacks and made 523
  plain spots, 32 through cover and 213 wall plans (184); deaths while
  attacking pillboxes were 29 (14). In the 10-minute tournament duels A (B)
  gave up 1 (292) attacks. A sortie now ends at 20.4 armour on average, and
  the pillbox keeps 6.5 armour (before: 7.7).
  What failed on the way, as bases held over 64 to 128 tournament duels of
  10 minutes: the pillbox that covers a base as the first goal, before every
  base, with no wait for enemy tanks: -2.27 ± 0.20, and 13.5 minutes alone to
  hold all bases (4.7 before); with a wait of 30 seconds for enemy tanks
  -1.22 ± 0.20, of 1 minute -0.40 ± 0.21, of 2 minutes -0.03 ± 0.20 (the
  deaths came from tanks that came back from a sortie with 10 to 20 armour).
  After the neutral bases but before the exploration: 7.2 minutes alone to
  hold all bases. After the exploration, with no wait: -0.25 ± 0.15 and, in
  30 minutes, -0.59 ± 0.29 with 1.62 against 1.19 captures. The gate is a trade: with it, the brain starts the new pillbox
  work rarely against a robot that hunts (guard picks: 17 in 256 tournament
  duels, 166 in 128 duels of 30 minutes, 4 in 48 robot games with 3 players),
  and it costs no bases. The ways through cover took 9 of 127 spots in the
  tournament duels and 32 of 555 in the long duels. Not done: the builder
  that cuts forest on a firing spot (the ring of the pillboxes of Everard
  Island has none), a boat or a bridge for a pillbox in water, and the angry
  pillbox that clears a wall fast.
- **Retreat, fight and flight against an enemy tank.** In a tournament game
  of 47 minutes against a person, each robot died 14 times, and 11 of the 14
  deaths of one robot came during a retreat or on a base, with 0 to 10
  armour and the tank of the person 2 to 8 tiles away. The retreat at 10
  armour was tuned in robot duels, where the enemy chases less. In 256
  tournament duels of the earlier brain (HEAD 1b2c61a, robot against robot),
  67% of the deaths came in the state `retreatingToRefuel` (397 of 596 for
  each robot), 21% in `refueling`, and 3% in `fightingTank`. The brain now:
  (1) keeps the armour of each enemy tank from the hits of its own shells
  (`EnemyWatch.swift`: 40 for a new tank, 5 less for each hit, and a tank
  out of sight for 6 seconds counts as new); (2) raises the retreat armour
  when an enemy tank within 8 tiles comes towards the tank at 0.3 tiles a
  second or more and is stronger (`FightOrFlight.swift`): to the armour of
  the hits that the way to the base costs (0.25 hits for each second, a
  robot hits about 0.14 and a person more), one hit more, and at most 20,
  and it keeps 10 or 15 with no such enemy; (3) fights when it can take as
  many hits as the enemy and has 2 shells for each hit that the enemy can
  take, also during a retreat and with less than 20 armour, and also when it
  has the shells and a clear shot and the way to the base costs as many
  hits as it has left; (4) adds a cost to the choice of the refuel base and
  to the path of a retreat for tiles near enemy tanks; (5) hides in deep
  forest within 7 tiles, for at most 10 seconds, when an enemy tank hunts
  the tank and the base is more than 12 tiles away
  (`BaseCollectorBrain+Hiding.swift`); (6) fires from a base at an enemy
  tank for 3 seconds after a hit; (7) keeps 5 more armour in a pillbox
  sortie for the way home, and drives back in only when its armour covers
  the hits of the drive, which depend on the fire interval of the pillbox
  from the pillbox heat, and of the way out.
  Measured against HEAD 1b2c61a on the same seeds, both directions
  (difference per game of the bases held, ± the standard error; deaths of
  the new robot against the old one): tournament duels, 128 seeds each of
  the seeds 101 to 228 and 229 to 356: -0.23 ± 0.14 and -0.02 ± 0.14 (522
  against 624 deaths, and 571 against 670); open duels: -0.23 ± 0.12 and
  -0.09 ± 0.11 (653 against 736, and 691 against 760); four-player games,
  64 seeds: -0.14 ± 0.10 (214 against 250); 30-minute tournament duels in
  `everard-pills`, 64 seeds: -0.40 ± 0.26 (885 against 947), with 1.00
  against 1.47 pillboxes captured by the first player; 16 games of 30 minutes
  with 3 players and the same brain in each seat: bases held 3.86 against
  3.79 and 3.94 against 4.12 at the end, 516 deaths against 521 in all
  seats, 0.81 against 0.69 pillboxes captured; alone on Everard Island for 60
  minutes, 24 games each: deaths 79 and 80 (tournament and open, before: 101
  and 114), all bases after 4.7 and 4.5 minutes (as before), pillboxes held
  at 30 and 60 minutes 7.5 and 15 in a tournament game (before 9 and 15) and
  8 and 15 in an open game (9 and 15), and the 4 take times as before; 43 of
  43 scenarios pass. Deaths in the 256 tournament duels of the seeds 101 to
  228, new against old: retreating 254 against 456, refuelling 107 against 96,
  attacking pillboxes 0 against 4, fighting 122 against 20, other 39 against
  48, 4 against 5 with carried pillboxes. The hits that a tank takes during a
  retreat fell from 7.9 to 6.3 for each duel (open: 7.8 to 5.5). In the
  duels, the first player of the new brain took 0.20 against 0.21 pillboxes
  (tournament) and 0.30 against 0.24 (open). In the 30-minute duels, deaths
  while attacking pillboxes were 4 against 16.
  What this shows. The deaths during a retreat halve, and the deaths in
  fights rise by about as much, so the total falls by 10% to 15% in duels
  and 14% in four-player games. The deaths on a base do not fall: in 11 of
  the 14 deaths on a base that the traces of 48 tournament duels show, the
  enemy tank stood within 1.4 tiles of the tank, and in 9 the tank had 2
  shells or fewer, so it could not fire back (in a tournament game the shells come from bases
  only). The bases held fall by about 0.1 to 0.2 in duels: the tank
  starts 1 retreat in 4 more often (2226 against 1781 retreats in 256 open duels),
  and it spends about 3% more of the game on a base and 2% more on the way
  to one. The 30-minute games with 3 players show no
  loss, but their error is about 0.35 bases. A retreat at a higher armour is a
  trade: it costs bases in duels, where the enemy robot chases little, and it
  is meant for a person who chases.
  What failed on the way, as bases held over 128 tournament duels of the seeds
  101 to 228 (before the final constants): the first version (0.5 hits for each
  second, at most 30 armour, enemy tanks within 11 tiles): -0.23 ± 0.13,
  -0.38 ± 0.13 without the fights (the raise of the retreat armour alone
  costs time and saves 5% of the deaths), and -0.01 ± 0.14 without the raise, with
  543 against 641 deaths; fights with no limit on the shells (a tank on a
  base that fires at each enemy tank in sight) burned the shells that a base
  refills slowly, and 16 games of 30 minutes with 3 players spent 27.5% of
  the time in `refueling` against 17% and held 3.74 against 3.79 bases, so the
  tank fires from the base only after a hit; without the fights that start
  because the way to the base costs too much, deaths fell to 493 against 583
  and the bases to -0.28 ± 0.14 (-0.33 ± 0.12 in open duels), so these fights
  stay; hiding in forest made no difference (-0.06 with and without it, in
  256 duels; it hid 82 times in 256 duels), and the paths and the choice of
  base with a cost for enemy tanks made no difference either (-0.17 against
  -0.23). A retreat that ends a sortie with nothing left dies on the first
  hit of the way home: with a reserve of 5, 10 and 15 armour for the way home,
  24 games alone of 60 minutes gave 79, 60 and 25 deaths in a tournament game
  (before 96) and 15, 10.5 and 3 pillboxes held at 60 minutes. A reserve of 5
  keeps all of the pillboxes at 60 minutes, but in the 30-minute pillbox
  duels it cut the captures by about 30% (1.00 against 1.47 per game).
  Pillboxes protect bases, so the brain keeps no reserve (0). Measured with
  0 against the brain before (HEAD 1b2c61a): -0.18 ± 0.14 bases held in 256
  tournament duels (536 against 624 deaths), -0.35 ± 0.27 in 128 pillbox
  duels (933 against 966 deaths, 71 against 68 friendly pillboxes at the
  end), and alone on Everard Island 96 and 103 deaths with 15 pillboxes at
  60 minutes.
- **Chase rate of each enemy tank.** The retreat raise of the entry before
  used 0.25 hits a second for every enemy, and it cost bases against robots.
  The brain now measures the rate for each enemy tank (`ChaseWatch.swift`).
  It reads only what a player sees: a fall of the armour by 5 while a shell
  ends its flight at the tank (or still flies through it, because the game
  state lists a shell for one tick after the hit), the line of that shell
  followed backwards, the visible enemy tanks in gun range and the hostile
  pillboxes in their range. A hit that follows no shell (a tank or a pillbox
  within 1.6 tiles fires a shell that starts and ends its flight between two
  game states) goes to the nearest of them. A chase is the time in which an
  enemy tank is within 11 tiles and does not move away, and the tank does not
  fight back. The rate of each enemy is its hits for each second of chase, from
  a prior of 0.25 with the weight of 6 seconds, and the evidence fades with a
  time constant of 180 seconds. Check of the sources against the engine events
  (128 tournament duels, 2 robots): the robot logged 2982 hits by tanks, 1890
  by pillboxes and 221 from no visible source, and the engine events had 2749
  hits with only a tank in range, 1907 with only a pillbox, 274 with both and
  54 with neither. The measured rate of a robot that chases a robot is 0.263
  in tournament duels (7499 hits in 28492 seconds of chase) and 0.163 in open
  duels (4639 in 28541), so the 0.25 of the entry before was the rate of a
  tournament duel, and the raise for it was the cost of retreating early
  against an enemy that hits as the profile expects. The retreat armour is now
  the armour of the profile plus 5 for each hit that the way to the base costs
  at the rate above 0.25 (at most 20), with the rate of all hunters together.
  A robot that hunts alone keeps the armour of the profile: in 768 duels of
  each game type, the retreat armour at a retreat from a hunter was on average
  11.1 against the profile 10.0 in tournament games (raised in 18% of 1819
  retreats, mostly by a fraction of a hit that does not change the integer
  armour at which the tank retreats) and 10.5 in open games (7%). The caution of the paths and of the
  choice of the refuel base to keep away from enemy tanks (4 and 3 tiles of
  cost for each tile within 7 and 9 tiles) scales the same way: 0 when the sum
  of the measured rates of all opponents is 0.25 or less, and 1 at 0.5 or
  more. So a duel against a robot has the plain retreat, a game with 3 robots
  has the full cost, and a person who hits twice as often as a robot has the
  full cost.
  What costs bases in the entry before. The knobs of the entry before (all off:
  the same games as HEAD 1b2c61a, bit for bit) were switched off one by one in
  128 tournament and 128 open duels (seeds 101 to 228); the rows give bases held,
  deaths, and the share of the time in `retreatingToRefuel` of the new robot
  against the old one in the tournament games:
  all rules (excess raise): -0.07 and -0.20, 579 and 681 deaths, 18.5% against
  16.6%; without the fights (as strong, and flight costs too much): -0.18
  and -0.20, 553 and 603, 18.9% against 17.0%; without hiding: -0.08 and -0.18,
  576 and 674, 18.0% against 16.9%; without the keep-away paths and base cost:
  0.00 and -0.14, 604 and 713, 16.8% against 16.5%; without the fire from a
  base: -0.09 and -0.18, 581 and 675; without the pillbox sortie reserve:
  -0.06 and -0.19, 577 and 691. The keep-away cost adds 1.6 points of time in
  `retreatingToRefuel` in tournament duels, and 4.5% fewer deaths (57 of 1260)
  are its gain. The fights add no time and do not cost bases, and they move
  deaths from the retreat to the fight. The other rules make no difference in
  duels. Each row is one set of seeds, so a difference of 0.1 bases is not
  certain: the standard error is 0.12 to 0.15. With the
  raise at 0.25 for every enemy, the retreats were 21% more often in open
  duels (8.61 against 7.10 for each game in 768 games); with the measured rate
  they are 10% more often (7.88 against 7.14). In four-player games (64 seeds,
  first player against 3 old robots, deaths of the first player against 250
  of the old robot) the keep-away cost and the raise cut the deaths: the entry
  before 221 deaths and -0.15 ± 0.10, the same rules with the rates of one
  robot 282 and -0.20 ± 0.09, with the cost scaled by the number of opponents
  241 and -0.07 ± 0.10 (then 259 against 285 and +0.03 ± 0.09 on the seeds
  165 to 228), and the entry before 249 against 285 and -0.06 ± 0.10 there.
  Measured against HEAD 1b2c61a with the final rules (bases held, difference
  per game ± the standard error; deaths of the new robot against the old
  one): tournament duels, 128 seeds each of the seeds 101 to 228, 229 to 356
  and 357 to 484: -0.01 ± 0.14, -0.03 ± 0.14 and +0.06 ± 0.14 (all 768 games
  +0.01 ± 0.08; 1827 against 1985 deaths); open duels: -0.14 ± 0.12, -0.04
  ± 0.12 and +0.02 ± 0.12 (all 768 games -0.05 ± 0.07; 2198 against 2270
  deaths). The entry before on the same seeds, all 768 games: -0.14 ± 0.08
  (1667 against 1951 deaths) in tournament and -0.12 ± 0.07 (2043 against
  2171) in open duels; paired by seed, the new robot holds 0.11 ± 0.03 bases
  more than the entry before in all 1536 games. Deaths of the new robot in
  tournament duels by state (all 768 games): retreating 984, refuelling 298,
  fighting 393, attacking pillboxes 12, other 140 (the entry before 824, 307,
  367, 17, 152). Retreats for each game against the old robot: 8.57 against
  8.56 (tournament) and 7.88 against 7.14 (open); the time in
  `retreatingToRefuel` 17.4% against 16.9% and 13.3% against 13.1% (the entry
  before 18.8% against 16.8% and 14.5% against 13.9%). Four-player games, 64 seeds
  (128 games) each of the seeds 101 to 164 and 165 to 228: -0.02 ± 0.07 (500 against 535
  deaths; the entry before -0.11 ± 0.07 and 470 deaths). 30-minute tournament
  duels in `everard-pills`, 64 seeds twice: -0.01 ± 0.27 and +0.28 ± 0.28 (896
  against 973 and 904 against 1087 deaths; 1.50 against 1.48 and 1.66 against
  1.22 pillboxes captured by the first player; the entry before -0.35 ± 0.27
  and -0.32 ± 0.27, 933 against 966 and 914 against 1008 deaths). 16 games of
  30 minutes with 3 players and the same brain in each seat, seeds 101 to 116:
  3.91 bases held for the first player against 3.79 for HEAD 1b2c61a and 3.98
  for the entry before, and 535, 521 and 501 deaths in all seats. Scenarios:
  42 of 43 pass (`everard-duel`, seed 4, 6 deaths where 5 are the limit; the
  entry before and HEAD 1b2c61a pass), and 24 of 24 islands pass.
  The deaths are the price: against the robot of HEAD 1b2c61a the new robot
  dies 5% less in duels and the entry before 10% less, and each 1% of deaths
  that a keep-away rule or the raise saves costs about 0.013 bases in duels.
  The goal of bases held at least as at HEAD 1b2c61a holds (-0.02 ± 0.05 in
  1536 duels, -0.02 ± 0.07 in four-player games, +0.13 ± 0.19 in pillbox
  duels), and the goal of deaths at most as in the entry before does not: 4025
  against 3710 in the 1536 duels, the cost of the bases that the entry before
  lost. Against an enemy that hits more often the brain retreats earlier. No
  robot in the simulator hits more often: hunters that engage at 11 tiles, that
  fire with a wide aim at 1.3 to 2.4 tiles or that fight at 5 armour land 0.24
  to 0.28 hits a second on the new robot, and a new robot without shell dodging
  0.22 to 0.28. So the response was tested, with the build before the last two
  changes (the same raise), with a robot that counts each hit on it three times (64 tournament duels each; the rows show the share of
  hunter retreats with a raised retreat armour, the mean retreat armour, and
  the mean armour at the start of the retreat): against HEAD 1b2c61a, 22% and
  11.3 and 10.3 for the normal count against 48% and 14.3 and 11.9 for three
  times; against the hunter that engages at 11 tiles 27%, 11.9 and 10.8 against
  44%, 13.8 and 11.9. The entry before retreated at 14.9 to 15.3 armour from
  every robot. A real person was not tested.
- **The explore loop.** A game lists a base or a pillbox that the player
  has not seen until the player sees it, so a target that the tank cannot
  reach kept the brain in a loop. The tank chose a place that no path led to
  ("Path FAILED"), noted its chunk, chose the next place, and so on through
  all the chunks. Then it cleared the notes, waited 1 minute and started
  again. In a real game of 47 minutes against a person, one robot spent 47%
  of the time in `exploring` and logged "Nothing more to explore" 6 times.
  Now `ExplorationMemory` keeps the chunks that the tank could not reach for
  3 minutes, and the brain does not clear them. A round on foot that finds
  nothing is followed by one round with a boat. After that round the brain
  stops its search for unseen targets (`reachableMapSeen`), until the tank
  gets a boat (not at a spawn). In a game with opponents, the brain then
  visits the place that the tank saw longest ago, at least 5 minutes, as its
  last goal before it parks. It chooses its goal again each second during such
  a visit, so any other goal that is useful comes first. A base that an enemy
  tank came near, as the place to wait on, held fewer bases (3.58 against 3.91
  in 16 games of 30 minutes with 3 players), so the idle tank still waits on
  the base with the lowest refuel cost. Measured on a map with a base that no
  path reaches (an island 45 tiles away, 30 minutes alone): the brain wrote
  "Nothing more to explore" 28 times and spent 8.5% of the time in `exploring`
  before; now it writes 2 lines and spends 1.1%. In 16 games of 30 minutes
  with 3 players on Everard Island (the same brain in each seat), the first
  player spent 5.1% of the time in `exploring` and 5.4% in `scanning`, against
  5.7% and 8.6% for HEAD c023792, and held 3.91 bases against 3.91, with 11.0
  against 11.1 deaths. On Training Barrage alone, the time in `exploring` went
  from 10.6% to 7.4%. A real person was not tested, so the 47% is not
  reproduced in the simulator.
- **A death refuels the tank.** A dead tank comes back after 300 ticks at one
  of the starts of the map. A new tank has 40 armour in each game type. It has
  40 shells, 40 mines and 40 trees in an open game, and 2 shells for each
  neutral base, no mines and no trees in a tournament game (`client.c`,
  `spawn`). A robot may not read the game type, so `RespawnModel` learns from
  the shells that the tank has at each spawn, the first one included: 20 shells
  or more mean that a death refuels. For a tank that carries no pillbox the
  brain compares a trip to the nearest friendly base (the drive, the refuel and
  the drive back) with a death (300 ticks and the drive from the likely start,
  which the model weighs as the game does). The death counts when 1.5 times its
  cost plus 150 ticks is less than the trip, or when the map has no friendly
  base. Then the tank does not retreat, a pillbox attack needs no base, and a
  sortie goes on at any armour. A tank without shells waits in the fire of the
  pillbox, and takes another pillbox after 5 seconds without a hit. A tank
  that carries a pillbox keeps the careful rules. On a map with no friendly
  base, the builder puts a carried pillbox down next to the tank.
  The causes on Training Barrage (12 neutral pillboxes, 4 pillboxes of the
  player, no base): (1) `pickTargetPill` needed a safe friendly base, so the
  tank took none of the 12 pillboxes and parked; (2) with a base rule removed,
  the tank could attack once, and then it needed 35 armour and 20 shells,
  which only a base gives, so it parked for the rest of the game; (3) a
  captured pillbox stayed in the tank, because the builder put pillboxes down
  only at a base, and a tank that carries a pillbox may not attack;
  (4) a tank without shells stood still for the rest of the game in front of a
  pillbox that did not hit it, for example because the wall of an earlier
  attack stood between them; (5) a sortie that stops at 15 to 30 armour has no
  base to go to, and the pillbox cools while the tank waits. Measured by
  `benchmark.py` (4 seeds, neutral pillboxes held at 10, 20 and 30 minutes):
  37, 48 and 48 of 48 against 0, 0 and 0, with 51 deaths against 0. The first
  capture comes at about 3 minutes. The other parts: Everard Island alone, 60
  minutes, 24 seeds, the same as HEAD c023792 in tournament games (4.7 minutes
  to hold all bases, 96 deaths) and in open games (4.5 minutes, 103 deaths);
  `Takes`: the captures come after 0.8, 1.2 and 1.1 minutes against 2.2, 1.5
  and 2.0, with 1 death in each (before 0), and `take-two` takes a second
  pillbox after 5.6 minutes (before none); 43 of 43 scenarios pass
  with 38 deaths (HEAD c023792: 42 of 43 and 40; `everard-duel` seed 4 has 6
  deaths there), and 24 of 24 islands with 14 deaths. Duels of 256 games on the
  seeds 101 to 228 and 229 to 356, bases held over the game, difference per
  game ± the standard error, and the deaths of the new robot against the old
  one: tournament +0.06 ± 0.14 (708 against 704) and +0.04 ± 0.13 (710 against
  693); open +0.10 ± 0.12 (883 against 867) and +0.02 ± 0.12 (970 against
  934). Four-player games, 64 seeds: tournament -0.04 ± 0.07 (267 against 264
  deaths), open +0.09 ± 0.05 (440 against 409). A first version that took
  the death as a refuel at once (no factor, and only the nearest base that no
  pillbox covers) broke 3 scenarios and 2 islands with up to 24 deaths: on
  `island-16` the tank heated a pillbox next to its start with sorties that
  ended in death, and it died at each respawn in its boat. It also died in
  `guarded-base`, where a friendly base was under the fire of one pillbox. Not
  tested: a game against a person, and a tournament game on Training Barrage
  (the tank spawns there without shells, and no base gives any).
- **Fight controllers.** A fight controller (`FightController`) now
  controls the tank in a fight. The classical controller has the rules from
  before, with its constants in one value (`FightParameters`). With these
  values it plays exactly as before: 128 tournament duels gave the same
  deaths and bases to both robots (341 and 693), and the 43 scenarios gave
  the same captures and deaths. The network controller
  (`NeuralFightController`) adds the outputs of a small network to the choice
  of the classical controller, so a network with zero outputs plays like the
  classical controller: 24 arena fights gave the same wins, shells and hits.
  Only a tuning build loads a network. A search for the classical constants
  found values that won about 90% of arena fights, but they did not hold
  more bases in full games (see the rejected changes). In the arena, a
  network that always brakes in a fight won 48 of 48 games against those
  tuned values, so one opponent in the arena rewards one trick.
- **The builder stays with the tank.** While the builder is out, the tank
  waits when the builder is more than 4 tiles away, when it cannot walk to
  the tank, and before the tank goes on water. The tank fetches a builder
  that cannot walk to it for 2 seconds, and a fetch may take twice the usual
  time of its path. The tank does not wait in a fight, an escape, a sortie
  under fire, a retreat from an enemy tank, in the range of a hostile
  pillbox, or for a builder in such a range, and it waits 30 seconds at
  most. In a game against a person, the builder stood at the coast for 12
  minutes: the brain sent it for trees as the tank set off by boat, and each
  fetch by sea stopped after 30 seconds. In 128 tournament duels, the
  outings of the builder over 60 seconds fell from 34 to 1 (a builder that
  came down by parachute in the range of two neutral pillboxes), and the
  time more than 8 tiles from the tank from 81 to 8 minutes. Duels of 256
  games, bases held over the game, difference per game ± the standard error,
  and the deaths of the new robot against the old one: tournament
  +0.05 ± 0.13 (751 against 747), open -0.02 ± 0.12 (953 against 931). A
  first version gave +0.12 ± 0.16 in 128 pillbox duels on `everard-pills`.
  Everard Island alone: all bases after 4.9 minutes in tournament games
  (before 4.7) and 4.5 in open games (4.5), and 9.0 and 10.0 pillboxes at
  30 minutes (8.0 and 9.5). Training Barrage: 38, 48 and 48 pillboxes at 10,
  20 and 30 minutes (37, 48 and 48). 42 of 43 scenarios pass:
  `everard-pills` seed 4 has 6 deaths, over its limit of 5, all in pillbox
  sieges with the builder in the tank.
- **Aim at moving and knocked-back tanks.** Each hit knocks a tank back
  along the line of fire, and over a few hits it slides more than a tile.
  With the gun range 0.5 tiles past the target, the shells in flight then
  exploded short, so the gun range now goes 2 tiles past it. The player sees
  the heading of an enemy tank only in 16 steps, so the brain measures its
  velocity and its turn rate from its exact positions over the last ticks
  (`TankMotionTracker`), and leads a lasting turn along an arc. On the
  shooting range, 12 games for each target, the hits per shell went from
  0.52 to 0.71 at a still target, from 0.15 to 0.40 at a target that circles
  at 2.3 tiles per second (with kills in all games, before none), and from
  0.33 to 0.45 over all targets, with kills in all games (before 83%). A lead
  with the full turn rate of every turn did better at circles but worse at
  straight and zigzag targets. In 160 varied arena fights against the robot
  before, it won 59% (0.594 ± 0.018), with an aim of 0.66 against 0.56.
  Full games, bases held over the game, difference per game ± the standard
  error, and the deaths of the new robot against the old one: tournament
  duels -0.10 ± 0.14 (713 against 789), open duels -0.11 ± 0.12 (879 against
  1011), four-player tournament games -0.07 ± 0.15, pillbox duels -0.22 ±
  0.16 (1207 against 1330).
- **Defended bases.** A friendly base that a live friendly pillbox covers is
  defended. The tank goes to a defended base within 30 tiles, or else to a
  friendly pillbox, that a visible enemy tank threatens, and fights from
  there (the state `defending`). The choice of the next base counts a
  hostile base within 20 tiles of the player's area as 15 tiles nearer. In
  robot duels neither makes a measurable difference (bases held +0.00 ±
  0.14 and -0.00 ± 0.14 in tournament duels), because a pillbox covers a
  friendly base only 3 to 5% of the time.
- **Long straight runs.** A tank moves only along its 16 headings, so on a
  path between two headings the steering changed the heading about once per
  tile, a small zigzag. Each call that follows a path now gives a tolerance:
  for plain travel (to a base, exploring, a retreat, trees, the builder) the
  tank keeps its heading on open ground while it stays within 0.35 tiles of
  the path and the aim point is at most one heading step away. A sortie, a
  wall take, an escape, a boat and a defence post need the exact path, and
  near walls the tank always follows it exactly. Over 19 scenarios, the turns
  the other way fell from 3.41 to 2.56 per 10 tiles, with the same speed and
  the same distance from the path, and in 48 games alone the tank was stuck
  242 times against 1207. The same tolerance for every goal fell to 2.06
  turns, but it lost pillboxes: a sortie needs the exact firing spot (6.0
  against 10.0 pillboxes at 30 minutes in open games alone). Bases held over
  the game, difference per game ± the standard error: tournament duels -0.01
  ± 0.13 (687 against 748 deaths), open duels +0.05 ± 0.12, pillbox duels
  +0.12 ± 0.20, four-player tournament games -0.48 ± 0.21 on seeds 101 to 164
  and +0.15 ± 0.16 on seeds 229 to 292.
- **Shots at enemy builders.** A shell kills a builder within half a tile of
  the point where it explodes, or on the solid tile that it hits, and it does
  not hit a builder in flight. A builder works on a tile for 20 ticks, then
  walks straight back to its tank: at full speed on grass and road, at 0.46
  of it in forest, and at a quarter of it on swamp, craters and rubble. So a
  shell, at twice the full speed, must meet the builder on that path. The
  world model lists the visible enemy builders out of their tanks, and
  `BuilderForecast` follows each one's path with the terrain speeds. In the
  state `shootingBuilder` the tank stands, turns from 8 tiles, and fires
  within 6.9 tiles where the shell meets the builder. It starts from travel,
  refuelling, a defence post or a wait for its own builder, when no enemy
  tank or hostile pillbox can shoot it, and it keeps its shells 1.5 tiles
  from its own builder. In the worker arena (`range.py --workers`, 64
  games), it killed 37 builders with 2.6 shells each, on slow ground 19
  times, and never its own builder; a first version that aimed only at the
  builder's motion killed 16, and `brain` none. It killed no builder in
  forest. In robot games a robot seldom has an enemy builder in reach, so
  the duels change little: bases held per game, tournament duels +0.00 ±
  0.13, open duels +0.01 ± 0.12, four-player games -0.00, pillbox duels
  +0.04 ± 0.19.
- **Meeting the builder.** While the tank waits for its builder in
  travel, it drives straight toward the builder when the builder is ahead
  or to its side along its path, and stops 1.5 tiles away; otherwise it
  brakes as before. In the scenarios the builder was out 15.1 minutes
  against 17.1. A first version that also drove back to a builder behind
  the tank lost bases in every check (tournament duels -0.18 ± 0.13 bases
  held per game, four-player games -0.10 ± 0.07), because the tank then
  drove that stretch twice. The final version is level: tournament duels
  -0.02 ± 0.13, open duels +0.02 ± 0.12, four-player games +0.00, pillbox
  duels -0.01 ± 0.19.
- **Fights while carrying pillboxes.** A tank drops the pillboxes that it
  carries when it dies, and they go to the enemy. So while the tank carries
  pillboxes to put down, it starts a fight only when the fight-or-flight
  rule says that it must. Robots seldom carry pillboxes in duels, so the
  checks are level: tournament duels -0.01 ± 0.13 bases held per game,
  open duels +0.01 ± 0.12, four-player games -0.02 ± 0.02.
- **Not yet working: enemy supply bases first.** `SupplyWatch` recorded the
  hostile bases on which the player saw an enemy tank stand for a second,
  and those bases cost 15 tiles less for three minutes. Robot duels could
  not measure it: the robot saw about 5 such refuels per duel, and every
  check was level (tournament duels +0.01 ± 0.13, open duels -0.02 ± 0.12).
  A level duel means that the test cannot see a change, not that the change
  does nothing. The supply drill (`Simulator/Drills/supply.json`, 128 games
  for each robot against the same opponent with `versus.py`) measured it:
  - The first version lost 0.80 ± 0.28 bases held per game, died 2.1 ± 0.7
    times more per game, and the opponent drew 26 ± 9 more shells from its
    bases. The robot drove to the supply base while the enemy tank stood on
    it with full stocks.
  - A version that skips a supply base with an enemy tank within 12 tiles
    was level (bases held -0.16 ± 0.24, deaths +0.05 ± 0.55), and it did not
    cut the supply either (shells drawn -1 ± 7).
  - In this drill, bases change hands about 40 times in 15 minutes, because
    no pillbox covers them. Supply matters when it comes from a few
    defended bases, so the next drill gives each side pillboxes at its home
    base. The first version is on the branch `claude/supply-watch`, and the
    second is in `build/bench/` (`supply2.patch`, `supply2-brain.swift.txt`
    and `SupplyWatch.swift`).
  - In the defended-supply drill (`Drills/defended-supply.json`), each home
    base has two pillboxes of its owner. Both versions were level there
    (bases held -0.00, shells drawn -0.4 ± 0.4 and +0.1 ± 0.2), because the
    robot never attacks a base that a hostile pillbox covers, so the
    preference never reaches the enemy's real supply. Neither home base
    fell in any game. To cut a defended supply, the robot must take the
    pillboxes of the enemy's home base first.
- **Not yet working: sieges of defended enemy bases.** Before an open
  hostile base, the brain attacked a live pillbox that covers a hostile base
  while no enemy tank was within 15 tiles of it. In the defended-supply
  drill (128 games for each robot) it never took the enemy's home base, and
  it held 0.37 ± 0.04 fewer bases per game. Of 801 sieges, 689 ended before
  the pillbox lost any armour: the tank broke off for a fight (371), for the
  defence of its own bases (186), or got stuck on the way to its firing
  spot. The change is in `build/bench/siege1.patch`.
- **Sieges while the owner is away, and holding the base.** A siege now
  starts while the owner of the pillbox is away: the robot killed it within
  30 seconds, or last saw it at least 25 tiles from the pillbox. The tank
  gets trees for the walls and for two pillboxes first, and it does not
  break off for a defence or for a fight that it can avoid. It then takes
  the base, also while it carries the captured pillboxes, and puts two
  pillboxes around it, preferring tiles from which they fire at the
  returning enemy through a live enemy pillbox. In the busy-enemy drill
  (`Drills/busy-enemy.json`, 64 games) the enemy's home fell in 21 games
  against 0, the robot held it 12% of the time, and held 0.87 ± 0.14 more
  pillboxes and 2.4 ± 0.5 fewer enemy deaths per game, but 1.95 ± 0.36 fewer
  bases. In pillbox duels on `everard-pills` it held 0.41 ± 0.20 fewer
  bases, 0.21 ± 0.05 fewer defended bases and 0.19 ± 0.06 fewer pillboxes,
  so it is not on `brain`. The change is in `build/bench/hold2.patch`.
- **Defended bases are the reserve.** The tank refuels at open bases first:
  a defended base costs 20 tiles more in the choice of a refuel base, unless
  an enemy tank hunts the tank or it has 15 armour or less. An open base
  will likely fall with its stocks soon, and the stocks of a defended base
  stay for when the tank needs safety. The shells in the robot's defended
  bases over the game rose by 8.5 ± 2.5 in the defended-supply drill and by
  18.9 ± 3.3 in the busy-enemy drill. All checks were level: tournament and
  open duels +0.00 bases held, four-player games +0.00, pillbox duels
  -0.00 ± 0.20, and 43 of 43 scenarios passed.
- **Not yet working: sieges after a kill.** The siege started only within
  30 seconds of the kill of the pillbox's owner (the armour estimate of
  `EnemyWatch` below 0), and it did not stop for a defence or for a fight
  that it could avoid. In the same drill it never took the enemy's home
  base either, held 0.13 ± 0.03 fewer bases per game, and the enemy's supply
  did not fall (-6 ± 6 shells per game). The robot usually kills the enemy
  in the middle or on its own side, and the enemy respawns after 6 seconds
  with 40 armour, so it meets the robot on the way to its home 25 tiles
  away. Of 234 sieges, 198 ended before the pillbox lost armour, and 126
  ended in a fight. The change is in `build/bench/siege2.patch`.
- **Pillbox takes.** See the section on pillbox takes: walls for every
  take, an exit straight away at full speed when the last wall falls, a
  second sortie behind rebuilt walls, road lanes on slow ground, a wait for
  the shells in flight, a repair of a dead block pillbox, and a wall
  against a live pillbox for the pickup of a dead one next to it.
  `TakeParameters` holds the choices. A rule that left a dead pillbox next
  to a live one for later cost time alone, so it is gone.
- **The gun stays at full range for solid targets.** A shell stops at the
  first wall, pillbox or base on its way, so the brain sets the gun to its
  full range for those targets, and brings it in only for builders and
  mines. The gun moves 1 tile every 12 ticks, so the next shot at a far
  target no longer waits for the gun.
- **Roads on river crossings.** A tank without a boat that drives at 0.59
  or less on river loses 1 shell and 1 mine every 15 ticks. When the path
  crosses river within 3 tiles ahead, the builder lays road on it first.
  A single river tile reached at speed from land is crossed without a road,
  because the tank keeps its speed over it. Paths with boat or sea tiles
  are skipped. On a river 3 tiles wide, the road saved 11 shells and 11
  mines at the same arrival time.
  With the full gun range, against `brain`: alone on Everard Island 57 and
  61 deaths against 76 and 70, and 11 pillboxes at 30 minutes in both game
  types; the Everard range 38.3 armour per take against 38.9, and 33.9
  against 36.3 with a carried pillbox; tournament duels +0.03 ± 0.13 bases
  held, open duels +0.16 ± 0.12, four-player games -0.07 ± 0.07, pillbox
  duels +0.27 ± 0.18; 42 of 43 scenarios with 107 pillbox captures against
  99 (one `everard-island` seed had 4 deaths, one more than the limit).
- **Fire at walls while driving, and count the shells.** When a wall is
  on the path, the tank fires at it on the way in and drives on. It stops
  and turns to the wall only when it stands within 1.5 tiles of it. It
  sends no more shells than the wall needs: 5 at a whole wall, and 2 more
  each time that all its shells have landed and the wall still stands. A
  tank that presses against a wall with a clear shot at it does not count
  as stuck. The first version counted the press as stuck and gave up its
  goal 4085 times in 24 games against 45, which made the solo game a
  minute slower.
  Against `c626109`: the Everard range 36.9 armour per take against 38.3,
  and 30.3 against 33.9 with a carried pillbox; pillbox duels +0.24 ± 0.17
  bases held, open duels +0.14 ± 0.11, four-player games -0.06 ± 0.13;
  43 of 43 scenarios with 102 pillbox captures against 107; Training
  Barrage 48 of 48. Alone on Everard Island in 96 games of 60 minutes per
  game type: 258 and 305 deaths against 279 and 269, the same pillboxes
  at 30 and 60 minutes. Tournament duels: -0.12 ± 0.14 bases held, but
  in two runs 740 deaths against 701 and 694, about 0.36 more per game.
  The extra deaths happen on the drive back to refuel. Their cause is
  not known yet.
- **Roads on rubble, and a safer builder.** The builder lays road on a
  rubble tile within 3 tiles ahead on the path, for example where the tank
  just broke a wall, and the tank drives on without waiting. Rubble limits
  a tank to 0.59 tiles per second, a quarter of its speed on grass. A
  version in which the tank waited for the road stood still 70% longer and
  died more often in tournament games.
  The builder now also stays in the tank when a shell in flight may
  explode within 1 tile of its walk (up to the first tile that stops the
  shell), or when its walk crosses a visible mine. In a game that hides
  mines and has an opponent, it goes only to tiles that the tank crossed
  in the last minute or that were a wall then. The tank does not fire when
  its shell would land within 1 tile of its builder: a shell kills a
  builder only within 0.5 tiles of its explosion. A first version that
  held fire when the builder was near the whole line of fire lost 2
  pillboxes in Training Barrage. The simulator and `duel.py` have a new
  option, `--hidden-mines`.
  Against `38d31f7`: 43 of 43 scenarios with 107 pillbox captures and 30
  deaths against 102 and 39; Training Barrage 48 of 48; tournament duels
  +0.00 ± 0.14 bases held, open duels -0.12 ± 0.11, four-player games
  -0.02 ± 0.07, pillbox duels -0.05 ± 0.18; alone the same pillboxes at 30
  and 60 minutes. With the builder checks alone, builders lost per game
  fell from 0.05 to 0.02 in tournament duels and from 0.15 to 0.09 in
  pillbox duels. Tournament duels with hidden mines: +0.13 ± 0.14 bases
  held, but in two runs 760 and 757 deaths against 698. Our robots lay no
  mines, so these duels show the cost of the hidden-mine rule and not its
  benefit. The cause of the extra deaths is not known yet.
- **One way out of a pillbox's range.** The tank picked its way out again
  on each tick. Each hit pushed it a little, another heading then looked
  better, and the tank turned to and fro in the fire until it died. It now
  keeps one heading until something blocks it (`keepWayOut`). Against
  `275fcd4`: level alone on Everard Island (-0.06 ± 0.14 deaths in 96
  paired games of 30 minutes) and in all duels; 43 of 43 scenarios with
  106 pillbox captures and 26 deaths against 107 and 30; Training Barrage
  48 of 48. With `burstHits` on, the deaths after a burst fell from 79 to
  25.
- **Varied starts (`--vary-starts`).** The opening of a game depends almost
  only on the start square, and Everard Island has 16. So 256 duels gave
  about 16 different openings, and the error bars of the duel results
  above this entry may be too small. With the option, 256 games had 212
  different start squares. Use it for all duels.
- **Off for now: the cost of hits on paths (`hitCostPaths`).** It prices
  pillbox fire by the fire rate, the chance of a hit (0.6 to 3 tiles, 0.3
  at 3 to 4 tiles, about 0.1 from 5 tiles, measured on Everard Island) and
  the armour left. With varied starts it is level in all duels, but alone
  the tank dies 3.26 times per 30 minutes against 2.35. The cause is not
  known yet.
- **Off for now: dodges that turn (`dodgeTurns`).** The tank turns when no
  change of speed makes the shells miss, and holds the plan until the
  shells pass. In 256 paired openings of 70 seconds it takes 0.38 ± 0.19
  fewer hits, but it reaches the next base 2 seconds later and holds 0.23 ±
  0.05 fewer bases.
- **Most deaths alone come on the drive back to refuel:** 187 of 226 in 96
  games. The tank mostly starts it with 15 armour and dies 3.5 seconds
  later (median), after 3 more hits. Not fixed yet.
- **Bursts against pillboxes without walls.** After one hit on the tank,
  the tank leaves at an angle of 60° while its last shells fly
  (`burstHits`). With 20 armour or more, it waits out of range until the
  pillbox fires once per 50 ticks or slower, and goes back in
  (`burstRetryArmour`, `burstRetryInterval`). While 3 shells or fewer can
  still kill the pillbox, it stays and fires them, and it leaves when
  enough shells are in the air (`burstFinishShells`). It is on because the
  user chose it: it is level with `a76dc09`, not better.
  - Alone on Everard Island, 96 paired games of 30 minutes: -0.10 ± 0.19
    pillbox captures, -0.03 ± 0.17 deaths, 17.8 ± 1.9 fewer hits.
  - Duels with varied starts, bases held: tournament 0.00 ± 0.14, open
    -0.06 ± 0.12, four-player -0.02 ± 0.01, pillbox duels -0.03 ± 0.24.
    256 pillbox duels had only 142 bursts, so the duels hardly measure it.
  - 43 of 43 scenarios with 102 pillbox captures and 28 deaths against 106
    and 26; Training Barrage 48 of 48. Alone for 60 minutes: 65 and 50
    deaths against 58 and 46 in 24 games per game type.
  - Each part counts, in captures against `a76dc09`: the burst alone -0.91
    ± 0.20 (after 80% of the bursts the tank refuelled, because an attack
    needs 35 armour), with the wait -0.22 ± 0.19, with the finish and no
    wait -0.56 ± 0.23. Without the finish rule, 29% of the bursts that did
    not kill the pillbox left it with 1 to 3 armour.
  - Off: `burstEarlyExit` leaves when a shell in flight will hit the tank,
    not after the hit. A burst with an almost calm pillbox then gives 4.3
    hits for 1.4 on the tank, against 6.2 for 2.4, but the extra bursts
    cost 1.0 to 1.8 captures per game.
  - Tried and removed: a tank with a base within 15 tiles refuels and does
    not wait (-0.29 ± 0.23 captures).
- **Senseless deaths at pillboxes.** A trace of 178 deaths on the drive to
  refuel showed that 95% started in the range of a live pillbox, half of
  them within 2.1 tiles of it. Three rules, each measured in 96 paired games
  of 30 minutes alone against the version before it:
  - `minFireDistance` 5.5: the tank fired at pillboxes from 3 to 4 tiles
    while it drove through. +0.54 ± 0.23 captures, -0.54 ± 0.18 deaths.
    4.5 tiles is level with 5.5, and 6.2 costs 0.41 ± 0.19 captures.
  - `driveOnPastPills`: -0.26 ± 0.12 deaths, -0.10 ± 0.16 captures.
  - `gateDistance` 7: on Everard Island, only two roads lead to the west,
    each between two pillboxes. The tank drove past them to pillbox 10.
    +0.58 ± 0.22 captures, -0.29 ± 0.14 deaths. 2.5 and 4.5 tiles give
    +0.46 and +0.40 captures.
  - All three against the brain before: 21 deaths against 28 in the
    scenarios with the same captures, +0.04 ± 0.02 pillboxes held in
    four-player games, and level duels. Training Barrage is level in 48
    games (+0.04 ± 0.09 captures).
  - Tried and removed: leave the range of a pillbox before the drive to a
    base (+0.59 ± 0.16 deaths), the way out with the fewest expected hits
    (level), and no brakes in the dodge while the tank flees (level).
- **The pickup comes before the refuel.** With less than 20 armour after the
  kill, the tank refuelled first in all 85 of 85 cases, and the dead pillbox
  stood open for 27 seconds (median). `pickupReach` 15 makes it take the
  pillbox first: +0.18 ± 0.13 captures alone, and the direct pickups take 6
  seconds.
- **The nearest pillbox comes first.** The brain first took the pillboxes that
  cover its bases, at any distance. It drove 65 tiles west to one, and left
  the pillbox next door: it never captured pillbox 15 in 69 of 96 games. With
  `guardLead` 0, a pillbox that covers a base comes first only when no other
  target is nearer: +1.11 ± 0.25 captures alone (12.3 in 30 minutes), +0.12
  ± 0.15 deaths. A lead of 10, 25 and 45 tiles gives +0.88, +0.60 and +0.18.
  256 tournament duels and 128 pillbox duels are level, with no more bases
  lost. In the choice of a target, 40 tiles for each covering pillbox and 2
  tiles for each armour stay: 10, 20 and 80, and 1 and 4, are level or worse.
- **The nearest pillbox by the drive.** The choice of a pillbox adds the detour
  of the path to the straight distance (`targetPathWeight` 1): +0.49 ± 0.23
  captures alone. Weights of 0.3 and 0.6 give +0.23 and +0.43. A pillbox to
  which no path leads counts as 100 tiles farther, because a path to a firing
  spot can still exist.
- **Walls do not save the last pillbox.** Pillbox 0 of Everard Island stands in
  a wall maze, and the tank accepted cover of 6 shells at most. In 36 of 48
  games of 60 minutes it was the only one left, and the tank parked with a full
  load. With nothing else to do, the tank now shoots through cover of 16
  shells (`heavyCoverShells`). Pillbox 0 falls after 23 minutes (median).
- **Freezes of 20 to 60 minutes.** Games of 60 minutes show faults that shorter
  games hide. Each of these stopped the tank for the rest of the game:
  - The target was exactly between two of the 16 headings, so each heading
    was wrong and the tank turned back and forth.
  - The target was exactly behind the tank, so the shorter way round changed
    on each tick.
  - A path went to a boat and came back the same way, and the steering took
    the way back for the way out.
  - A wall stood on the tile of the builder. The tank now shoots it, and it
    does not repeat a fetch that failed at once.
  - The nearest neutral base changed with each tile, on two sides of a river.
    The tank now changes its target only when the drive to the other base is
    shorter.
  - A tank with low armour started and dropped the pickup of a dead pillbox
    again and again. The drive must now be short, and a pickup that has
    started goes on.
  - A tank without trees looked only at the 3 nearest forest tiles. A tank with
    nothing else to do now goes up to 60 tiles.

  Against the brain before these changes: +0.94 ± 0.24 captures alone in 30
  minutes, and 47 of 48 games of 60 minutes end with all pillboxes (4 of 24
  before). 256 tournament duels: +0.55 ± 0.16 bases at the end, and +0.09 ±
  0.10 over the game. 128 pillbox duels: +0.47 ± 0.20 bases held over the game.
  Pass `--ticks 180000` to `xbolo-sim` to look for such faults.
- **Dead pillboxes and pillboxes in danger.** The tank now goes for a dead
  pillbox when its armour covers the expected hits of the live pillboxes on
  the way in and out (`canPickUp`), also when a live pillbox covers the dead
  one. The drive must be at most 30 tiles of grass (`pickupDrive`). A tank
  with 10 armour or less that carries a pillbox puts it down at once on a
  free tile next to it, when an enemy tank is within 12 tiles or a pillbox
  hits it (`urgentPillSpot`, `urgentPlaceArmour`). In 96 games against the
  thief, the thief captures 0.34 ± 0.17 fewer pillboxes. Alone and in
  tournament and pillbox duels the results are level, and pillbox duels lose
  0.08 ± 0.04 fewer pillboxes. A drive limit of 60 tiles gives the same
  results as 30.
  A tank can also go for a dead pillbox where it will likely die, if it can
  put the pillbox down first and a new tank is back before an enemy tank can
  take it (`riskyPickup`). In 96 thief games and 384 duels this did not
  happen once, so `riskyPickup` is 0 until a drill shows the situation.
- **Fixes from watched games.** The user watched the brain play on Everard
  with the log on, and these changes answer what they saw. Each was measured
  only in 16 or 32 solo replays of 20 minutes, with hidden mines, not in
  duels or against the thief. Over the set, captures in 20 minutes rose from
  about 8.1 to 10.0.
  - Bases and pillboxes: without opponents the tank takes 3 bases first and
    then one more for each 2 pillboxes (`basesFirst`, `basesPerPill`). The
    first pillbox falls after about 2.6 minutes, not 6.6. A neutral base
    within 8 tiles still comes first, and one within 4 tiles on the way is
    taken (`considerBaseOnTheWay`).
  - Builder: a road job is checked only after the builder left the tank
    (`BuilderJobProgress`); before, every road was "no change". The builder
    does not go for trees when the path enters a pillbox range within 5
    tiles, and the tank waits at most 5 seconds at the edge of the range for
    it. A new builder that lands by parachute is met (`fetchLandedBuilder`).
    The builder orders each tile of a wall take at most 3 times.
  - Pillbox placing: the emergency drop needs an enemy tank near, not a
    pillbox hit, and only tiles out of pillbox range. Base pillboxes do not
    go on a tile that cuts a passage (`pillBlocksPassage`). The tank goes
    back for a pillbox that it dropped from anywhere (`droppedPillDrive`).
  - Pillbox attacks: a plain spot needs a fast way out (`slowExitWalls`),
    else a spot on fast ground. A slow spot gets a road first
    (`paveSpots`). Wall spots are looked for all round the pillbox
    (`wallSpotsAllRound`). Bursts start again at the interval 30
    (`burstRetryInterval`), a weak pillbox is finished at 50
    (`finishCoolInterval`). While a pillbox cools, the tank attacks a cool
    pillbox within 14 tiles (`coolPartners`), or the builder gets trees or
    builds roads (`coolingWork`).
  - Roads and trees: roads on swamp, on one-tile rivers and under a slow tank
    on a river (`roadUnderTank`), and in pillbox range while the tank is not
    under fire (`roadInPillRange`). Trees from forest under the path, also on
    the way to a pillbox (`treesInAttacks`). Shells lost in rivers fell from
    37 to 24 per game, and the time with fewer than 2 trees from 24% to 18%.
  - Refuelling: without opponents a defended base costs no extra distance. A
    base that gives only part of what the tank lacks competes with the
    others. A tank that shoots through a wall on its way to a base goes on
    with 1 shell.
  - Off: `shooterFirst` (attack a pillbox that covers the way in first)
    switched back and forth about 1900 times a game; it needs a fix.
  - The one-hour benchmark then found faults that the 20-minute replays hid.
    With `wallSpotsAllRound` the tank never took pillbox 14 (20 of 48 games
    with all pillboxes), so it is off. The tank waited without a limit for
    its builder before a burst (now at most 40 seconds), went on meeting a
    landed builder that it could not reach (now one try), and gave up a
    pillbox for good when the builder could not build a wall (now it attacks
    with bursts). After these fixes: 47 of 48 games of 60 minutes end with
    all 16 pillboxes, in a median of 31.8 minutes (quartiles 29.8 and 33.9),
    against 47 of 48 in 37.3 minutes (34.9 and 39.1) before the evening's
    changes, with 1.35 deaths a game against 2.04.
  - Steering: a diagonal step of a path costs part of the two corner tiles
    that the tank clips (`diagonalCorners`). In 16 replays the tank drives on
    84 slow tiles off its path per game, not 112. The road ahead is not
    ordered again while the builder has a job that it has not started; each
    new order restarted the check, so a river road that the builder could not
    build froze the tank. 48 games of 60 minutes: 48 end with all 16
    pillboxes, in a median of 31.2 minutes (quartiles 29.3 and 33.9), with
    0.90 deaths a game.
  - `finishWeakPills` is on again, at the user's wish: in a real game another
    tank takes a weak pillbox that the tank leaves. A wall plan with its
    firing spot on any side of the pillbox is the fallback when the side of
    the tank has none (`wallSpotsFallback`). Each attack without walls logs
    its reason. In 16 replays: the planner finds no plan 81 times (mostly
    pillboxes in forts, which the tank shoots through their cover), a recent
    trip for trees failed 66 times, and walls were planned for an earlier
    sortie 44 times. Tree trips with a path limit of 150 instead of 50 made
    52 trips instead of about 20, but cost 0.8 captures, so they stay as they
    are. 48 games of 60 minutes: all 48 end with all 16 pillboxes, in a
    median of 31.2 minutes, with 1.21 deaths a game.
  - From a watched game: the tank goes back to a damaged hostile pillbox
    (8 armour or less, within 30 tiles) before other goals
    (`damagedPillsFirst`). Against the thief in 48 games of 30 minutes the
    thief steals 0.25 ± 0.18 fewer pillboxes and the tank dies 0.60 ± 0.20
    fewer times (captures -0.77 ± 0.57). Its first version looped when the
    attack refused the tank for low armour; the rule now uses the same check.
  - Also from watched games, all on: the tank fills up on a friendly base
    under it (`topUpOnBase`), keeps the trees for its next walls
    (`wallTreeStock`), dodges with turns onto ground no slower than grass
    (`dodgeTurns`), may fire from forest that the builder clears first
    (`forestSpots`), puts down 2 or more carried pillboxes before another
    attack (`placeCarriedPills`), gives a builder that is out on a wall twice
    the time (`waitForWallBuilder`), brakes onto a dead pillbox next to slow
    ground, and plans causeways without diagonal steps on water. 48 games of
    60 minutes: 47 of 48 end with all pillboxes, in a median of 31.0 minutes,
    against 48 and 30.4 with only `damagedPillsFirst`: level.
  - The tank brakes for a corner of its path next to water or slower ground
    as it does near walls (`slowCornerBrake`). In 16 replays of 20 minutes:
    2.28 heading changes per 10 tiles against 2.45, 38.1 ticks a tile
    against 38.7, 1215 slow tiles off the path against 1269, and 11.44
    captures against 11.06. 48 games of 60 minutes: 47 of 48 with all
    pillboxes, in a median of 30.6 minutes.
  - A new state, `repairingPill`: the tank drives toward a friendly pillbox
    with 7 armour or less within `repairTrips` tiles (20) until the builder
    can reach it, and the builder repairs it. Against the thief in 48 games
    of 30 minutes, the thief steals 0.44 ± 0.21 fewer pillboxes (captures
    -0.17 ± 0.26). With 60 tiles the thief steals as many as with 20, and
    the tank holds 0.52 ± 0.46 fewer pillboxes at the end, so 20 stays. 48
    games of 60 minutes: 47 of 48 with all pillboxes, in a median of 31.4
    minutes. Next: a race in time against the enemy instead of a distance.
- **Time in takes: level changes that are not in the code.** The tank stands
  still for about 8 of 30 minutes near pillboxes, for the builder and for a
  pillbox to cool. No lane roads: -0.95 ± 0.14 captures. A cost for lane
  roads in the choice of a spot: +0.12 ± 0.09 at most. A higher cost for
  causeways: 0.00 ± 0.08. Bursts again at the interval 35 and 25, not 50:
  -0.04 ± 0.20 and +0.21 ± 0.21, with +0.36 ± 0.14 deaths at 25.
- **Off for now: `finishWeakPills`.** The tank waits near a weak pillbox until
  its armour covers the hits of the kill, and then fires until the pillbox is
  dead. The time from a weak pillbox to its pickup falls from 40 to 34
  seconds, but the captures alone and 384 duels are level (with the pickup
  rule too, -0.07 ± 0.20 captures against the brain with neither rule). In the duels, no robot steals
  weak pillboxes, so `Simulator/thief.py` plays against one that does. Over
  192 games the rule is level there too: 0.62 pillboxes stolen per game with
  and without it, and +0.02 ± 0.13 captures. The brain without the four
  rules above dies more against the thief (+0.50 ± 0.19) and loses as many
  pillboxes.
- **Tried and removed: a carried pillbox goes down at once.** A tank with 15,
  25 or 40 armour or less put it down next to itself. That cost 0.44, 1.03
  and 1.82 captures per game alone, and up to 0.23 ± 0.04 defended bases in
  pillbox duels. The rule for an enemy tank nearby stays
  (`nearEnemyPillSpot`).
- **Off for now: `dodgeKeepsSpeed`.** A dodge of pillbox shells keeps the
  tank's speed when it can. Level alone, and 92 pillbox captures in the
  scenarios against 99.
- **Alone, all bases first.** A rule that took a base after the first one
  only when it was nearer than the next pillbox took 14 pillboxes in the 10
  minutes of `everard-island` against 29, and all bases in 10.4 and 15.7
  minutes against 4.8 and 4.3. Bases are the supply for pillbox takes. The
  change is in `build/bench/alone2.patch`.
- **Terrain work and enemy builders.** The changes below are measured
  together against the commit before them (`6737dbb`). Alone, in one-hour
  games on Everard Island, the tank takes all 16 pillboxes in 48 of 48 games,
  median 31.3 minutes against 32.5, with 1.71 deaths per game. Against the
  thief (48 games), 10.33 captures against 10.17, and the thief takes 0.83
  pillboxes against 0.92. Tournament and pillbox duels against the build
  without hunting and landing work are level (-0.00 ± 0.14 and +0.07 ± 0.26
  bases held over the game).
  - Later sorties on a pillbox plan walls again: before, the first plan
    turned every later sortie into a plain attack. The brain keeps the last
    firing spot of each pillbox for a sortie that finds none, and a live
    friendly pillbox counts as a wall in plans. Without these two, pillbox 0
    stayed untaken in 6 of 48 one-hour games.
  - A firing spot may have river behind it: the builder lays road there.
    Wall plans may hold up to 20 road tiles and 4 carried pillboxes; a large
    plan makes a pillbox cost more, not out of reach. A tank without the
    trees for the rest of a plan gets them and comes back.
  - Plain attacks pave the slow tiles of the way in, within the range of the
    pillbox. On the way elsewhere, the builder paves rubble and swamp only on
    tiles that the tank crossed twice, or under fire; river always.
  - A path counts a river tile at 8, not 20, when the builder can bridge it:
    6 trees, or forest within 8 tiles; on an urgent crossing (refuelling,
    escape, 13 armour or 5 shells or less), 2 trees and the trees kept for a
    pillbox. Before a river tile without trees, the builder takes trees from
    forest nearby. A seen mine costs 6 when the tank can shoot it first,
    else 40, and the tank shoots a mine on its path from 2.2 to 5 tiles.
  - While other players are in the game, the builder lays up to 12 mines
    round a base that 2 pillboxes cover: first on the firing ring of those
    pillboxes, then on the tiles for walls next to them, then forest and
    road. The moat (a row of mines next to water, set off with one shot) is
    off (`fortMoat` 0): in duels, 8 of 8 shots did not set the mine off.
  - From travel, the tank drives to an enemy builder within 12 tiles
    (`huntBuilders`), first one that stands at work near a friendly
    pillbox. In the worker arena (64 games) it killed 18 builders against
    12; the extra shells went to fights with the target tank.
  - A builder that dies lands, by parachute at 0.375 tiles a second, on the
    tile of its tank at the death. The tank shoots a way in when walls close
    in the landing tile of its own builder, and its builder walls in the
    landing tile of an enemy builder that it killed (`landingWork`). No
    drill tests this yet: in the worker arena the enemy tank stays on the
    landing tile, and duels had 3 kills with a landing tile.
  - A drive to repair a friendly pillbox ends under the fire of a hostile
    pillbox and waits 2 minutes. Before, one game drove 13 times through
    the range of pillbox 13.
- **Pillboxes per base, maze walls, cover walls, hunting and bursts.**
  - **Pillboxes per base:** the builder puts at least 2 pillboxes round a
    base (`basePills`), and 3 round two friendly bases within 7 tiles of
    each other, counted together (`pairPills`).
  - **Maze walls:** when every free pillbox tile would cut a passage, the
    tank shoots up to 2 walls next to the best tile, and the builder waits
    for them (`mazeWalls`). In 16 replays of 20 minutes, with both rules:
    10.56 ± 0.45 captures against 10.19 ± 0.45, 87 pillboxes placed against
    59, and 71 wall shots, none failed.
  - **Cover walls:** with other players in the game, the tank shoots a wall
    1.5 to 3.6 tiles from a friendly pillbox that has open ground behind it
    at the edge of the pillbox's range, and the builder mines the rubble
    (`clearCover`, `Drills/cover.json`). The first version drove to the
    wall, the stuck rule ended the work, and it started again: −1.33 ± 0.24
    bases held over the game in pillbox duels. The tank now shoots only a
    wall in reach from where it is, and a wall is tried once. Duels:
    −0.02 ± 0.14 (tournament) and −0.09 ± 0.27 (pillbox) bases held over
    the game.
  - **Hunting:** after an enemy tank in a fight goes into forest, the tank
    fires at that point for 3 seconds while it keeps the shells to kill it
    (`forestShots`). Forest stops a shell and the shell cuts the forest
    tile. The tank fights an enemy that carries pillboxes from up to 14
    tiles (`huntCarriers`), and any enemy from up to 10 tiles
    (`huntReach`). Duels against the build without them: −0.02 ± 0.13 and
    −0.06 ± 0.27 for the first two, +0.02 ± 0.14 and +0.10 ± 0.27 for the
    reach, with 1575 deaths against 1660 in tournament duels. In the chase
    drill against a prey that hides, the reach gave 1.77 kills against 0.06
    and 3.23 deaths against 0.
  - **Bursts:** a sortie without walls now ends after 3 hits on the tank,
    not 1 (`burstHits`). In 16 replays: 11.19 ± 0.42 captures against
    10.56 ± 0.45, 0.81 deaths against 1.56. One hour, 48 games: all 16
    pillboxes in 48 of 48, median 29.0 minutes against 30.6, 1.27 deaths
    against 1.85. Thief games, 48: 11.00 captures against 9.90 (+1.10 ± 0.39),
    and the thief took 0.77 pillboxes against 0.85.
  - **Moat:** on (`fortMoat` 6). Pillbox duels: +0.00 ± 0.26 bases held over
    the game.
  - **Not found:** a drive round rubble after a wall shot. In 8 replays, the
    tank drove over all 78 walls that it shot on its path within 20
    seconds.
- **Faults from games against a person, and 30-minute duels.** A game
  against a person lasts longer than the 10-minute duels, so
  `Scenarios/everard-duel-long.json` plays 30 minutes. Each duel set below
  is 64 games against the build named, with traces off.
  - **Fixes from watching games:**
    - A tank on its waiting tile but a little in range never started the
      walls. It now moves 1 tile out.
    - Before an attack, the builder paves slow ground and river 1 to 3
      tiles behind the firing spot, straight away from the pillbox and at
      the dodge angle to each side (`retreatRoads` 3).
    - When none of the walls got built in time and the tank has trees, the
      walls are planned once more.
    - The planner counts our own pillbox on the line of fire as a wall,
      alive or dead. A friendly pillbox next to the target gives a plan from
      behind it, where forest spots are allowed (`useBlockers`).
    - A new pillbox at a base goes on a tile that does not touch another of
      our pillboxes, where there is one.
    - On a lake platform, the tank waits on the out-of-range tile nearest
      the builder’s next job (`nearStaging`).
    - After a capture, the tank shoots down a blocker pillbox more than 4.5
      tiles from our bases and picks it up (`retrieveBlockers`). One try
      for each blocker.
    - On the way to a base that refills it, the tank plans through walls
      with 2 shells, not 10.
    - A plain firing spot with a fast way out and a straight line home out
      of all pillbox ranges comes first (`safeRetreats`). Duels against the
      build without it: −0.00 ± 0.49 bases held over the game. Replays
      alone: 9.94 ± 0.52 captures against 9.50 ± 0.55, 0.50 deaths against
      0.69.
    - Trees near pillbox range (`treesNearRange`) stay off: in 16 replays,
      9.75 captures against 10.44, and 1.44 deaths against 0.56.
  - **Defence and refuelling, from the game against a person:**
    - The tank drives to a firing tile to shoot an enemy wall next to one
      of our pillboxes (`coverDrives`). Walls and roads that enemies build
      near our pillboxes bring the tank home (`homeDefence`, `AttackWatch`).
    - The tank does not stop on a base to fill up while a pillbox is in
      range. With one hit left it does not count a wall as cover, and it
      waits out of range until a hot pillbox on its way calms down
      (`lastHitDanger`, `calmCrossing`).
    - Mines on enemy routes (`routeMines`) and the armour floor for bursts
      (`burstMinArmour`) stay off: the duels lost more builders with the
      mines.
  - **Loops against other players:** the cover-wall drive started 27,278
    times in 48 thief games, the way in to the builder’s landing tile 4,598
    times in 64 duels, and the refuel for a pillbox about 50,000 times. Each
    now gets one try, starts only out of pillbox range, or waits 60 seconds.
  - **The ratio against other players stays off** (`ratioWithOpponents` 0).
    Against bases first, in bases held over the game:

    | Version | Bases held | Pillboxes held | Deaths |
    |---|---|---|---|
    | 3 bases first | −2.92 ± 0.21 | +0.01 ± 0.21 | 506 against 331 |
    | 6 bases first | −0.97 ± 0.39 | −0.12 ± 0.16 | 524 against 341 |
    | Before neutral bases only | −2.17 ± 0.31 | +0.02 ± 0.19 | 493 against 349 |
    | 3 first, no refuel trips | −2.37 ± 0.28 | +0.12 ± 0.18 | 547 against 291 |
    | 6 first, no refuel trips | −0.80 ± 0.41 | −0.12 ± 0.16 | 511 against 360 |

    No version holds more pillboxes, and every version dies more. Against
    an enemy tank the attacks on pillboxes do not succeed often enough to
    pay for the time. A person who took pillboxes from minute 4.5 and
    guarded the bases with them beat the brain on every base in 33
    minutes, so the order is right but the attacks are too weak.
    `ratioHostile` and `ratioRefuel` keep the ratio’s other rules for when
    it is on.
- **Forest lanes in wall plans.** Forest stops the shells of a pillbox as
  it stops the tank's. With `forestLanes` 4, a wall plan may fire through
  at most 4 forest tiles that the tank cuts, a little off the centre of the
  pillbox, and the forest beside that lane counts as walls. Firing spots in
  forest are allowed: the builder clears them. In 16 replays alone:

  | | Captures | Deaths | Plans at pillboxes 2, 3 and 10 | No plan there |
  |---|---|---|---|---|
  | Without | 9.56 ± 0.54 | 1.50 | 42 | 73 |
  | At most 4 forest tiles | 9.69 ± 0.39 | 0.56 | 109 | 30 |
  | At most 8 forest tiles | 9.50 ± 0.38 | 0.38 | 104 | 32 |

  In 32 duels of 30 minutes each version was level (+0.11 ± 0.48 bases
  held over the game): the duels seldom reach the forest pillboxes. The
  time spent refuelling stayed at 23 to 24%.

- **Attack lanes on Everard Island (take controller, step 1).** A learned
  controller for one pass at a pillbox needs fast, open ground. An attack
  lane here is a strip 3 tiles wide on one bearing from the pillbox, from a
  waiting point 9.5 tiles out to 5 tiles out, and a disc of 1.6 tiles
  beside its inner end for a full-speed turn out. The lane is open when
  every tile under it is grass, road or a base. `Simulator/lane-count.py`
  tries 72 bearings and both turn sides, and gives the cheapest work to
  open a lane:

  | Pillbox | Open bearings | Road | Trees | Walls | Other pillboxes at the waiting point |
  |---|---|---|---|---|---|
  | 0 | none | 0 | 0 | 3 | 10 |
  | 1 | none | 3 | 0 | 0 | 4 |
  | 2 | none | 0 | 16 | 0 | 3 |
  | 3 | 115° | 0 | 0 | 0 | none |
  | 4 | 345°–50° | 0 | 0 | 0 | 5 |
  | 5 | 35°–70°, 90°, 155°–180° | 0 | 0 | 0 | none |
  | 6 | none | 1 | 0 | 0 | none |
  | 7 | none | 0 | 4 | 0 | none |
  | 8 | none | 0 | 7 | 0 | none |
  | 9 | none | 12 | 0 | 4 | none |
  | 10 | 155° | 0 | 0 | 0 | 0 |
  | 11 | none | 0 | 10 | 0 | 10 |
  | 12 | none | 19 | 0 | 0 | none |
  | 13 | none | 16 | 1 | 0 | 10, 11 |
  | 14 | 265°–300° | 0 | 0 | 0 | 1, 4 |
  | 15 | none | 0 | 6 | 0 | none |

  Bearings are clockwise from east, with y down the map. Everard has no
  mined tiles, and no lane needs a tile of sea.

  - 5 of 16 pillboxes have an open lane. 4 more need at most 4 tiles of
    work (0, 1, 6, 7). 3 need 6 to 10 tiles (8, 11, 15). Pillbox 2 needs
    16 forest tiles cut. 3 need 12 to 19 tiles of road (9, 12, 13): they
    sit in swamp or among walls.
  - The count is not sensitive to the width. With a strip 2 tiles wide, 5
    pillboxes are open and the work falls from 102 to 91 tiles. With the
    inner end at 6 tiles, 7 or 8 are open and the work is 64 to 94 tiles.
  - The work is mostly cheap. A road costs half a forest tile, and a cut
    forest tile is open grass at once. So 12 of 16 pillboxes need at most
    10 builds, which is less than the 2 walls and the rebuilds of a wall
    take. The 3 swamp pillboxes need about 8 to 10 forest tiles for their
    road, so a lane there costs about as much time as the present take
    (106 s median without walls).
  - 5 lanes start inside the range of another pillbox. The controller can
    only train for that if the arena has a second pillbox, or the brain
    must take the other pillbox first.

- **Take pass arena and pass controller (take controller, steps 2 and 3).**
  `Simulator/take-pass-arena.py` plays takes of one pillbox on open grass
  or road, with a friendly base 13 to 16 tiles from it and the start far
  out at sea, so that a death never refuels the tank. The seed varies the
  approach bearing, the pillbox armour (15, or 4 to 14), its heat (calm, or
  angry at 10 to 30 ticks), and the tank's armour (35 to 40) and shells
  (20 to 40). An episode ends when the pillbox has 0 armour (the new
  scenario key `endOnPillDeath`), at a death, or after 2 minutes. The new
  scenario key `pillStocks` sets the armour and the fire interval of each
  pillbox.

  With `takeNet` 1, a pass controller (`NeuralTakePass`, or the scripted
  `ClassicalTakePass` without a network) drives each pass without walls. A
  pass starts 9.5 tiles out when the ground from the tank to 5 tiles from
  the pillbox is grass, road or a base. It ends out of the reach of the
  pillbox's shells, and the brain goes on as after a burst. The brain
  takes the tank back below `takeNetFloor` (10) armour, when another
  pillbox fires, or after 40 seconds. The controller sees the distance and
  bearing of the pillbox, the tank's speed, turn rate and ground speed, the
  pillbox armour and estimated fire interval, the shells in flight towards
  the tank and when they land, the tank's armour and shells, the time since
  the last hit, the time in the pass, and whether the gun reaches, points
  at the pillbox and is loaded. Each tick it chooses accelerate, keep or
  brake, left, straight or right, and fire or hold. With `openLaneWalls` 0
  the brain plans no walls on an open lane. Both are off by default.

  192 episodes (seeds 1 to 192):

  | Version | Kills | Deaths | Median s of a kill | Hits a take |
  |---|---|---|---|---|
  | The brain, with walls | 192 | 0 | 29.2 | 0.7 |
  | The brain, no walls | 158 | 34 | 23.5 | 4.7 |
  | Scripted pass, leaves after a hit at 30 armour | 188 | 4 | 45.6 | 3.9 |
  | Scripted pass, leaves at 25 armour | 158 | 34 | 23.1 | 5.1 |
  | Scripted pass, leaves at 20 armour | 125 | 67 | 6.6 | 5.5 |

  - Each hit halves the fire interval of the pillbox, so a pass that stands
    at 7 tiles takes its last 6 or 7 hits in about 1.4 seconds. Most deaths
    come from that burst, after the tank's last shot.
  - The tank starts with 40 trees, so in this arena the walls are cheap,
    and they are the best version: no death and 0.7 hits. The controller
    must beat them here, or be cheaper where trees and builder time cost
    more, as on Everard Island (2.9 hits and 122 s with walls).
  - **Cost.** An episode takes about 12 ms of one core. One generation of
    `Simulator/train-take-pass.py` (24 mirrored pairs, 96 episodes each,
    a network of 26 inputs, 16 hidden units and 8 outputs, 568 weights)
    takes 86 seconds on 18 cores. 100 generations take about 2.4 hours.

- **Training and checks of the pass network (take controller, steps 4
  and 5).** With `takeNet` 1, the brain now drives to a waiting tile 11
  tiles out on an open lane, then straight in. A pass starts only at the
  edge of the pillbox’s range. A pillbox without an open lane gets the
  brain’s take with walls. `train-take-pass.py` ran 100 generations from
  the scripted pass (leave at 30 armour), in a build from before the lane
  approach. The score of the check set (384 episodes) rose from 1959.1 at
  generation 10 to 1971.8 at generation 50, and then stayed level (best
  1971.9 at generation 60). The best network and the log are in
  `Simulator/Results/take-pass-2026-12-25`.

  Arena, 384 episodes (seeds 1 to 384):

  | Version | Kills | Deaths | Mean score | Median s | Full calm s | Full angry s | Damaged s | Hits |
  |---|---|---|---|---|---|---|---|---|
  | The brain, with walls | 384 | 0 | 1974.3 | 29.3 | 31.4 | 31.5 | 17.3 | 0.6 |
  | The brain, no walls | 300 | 84 | 1547.6 | 23.4 | 24.8 | 25.5 | 6.2 | 4.6 |
  | Scripted pass, lane approach | 381 | 3 | 1949.3 | 42.1 | 50.6 | 57.2 | 16.7 | 3.9 |
  | Network, build of the training | 384 | 0 | 1970.8 | 26.4 | 29.1 | 46.8 | 15.8 | 4.0 |
  | Network, lane approach | 368 | 16 | 1888.9 | 26.0 | 27.1 | 47.1 | 15.7 | 3.9 |

  - The network learned the whole pass from the scripted one: it halves the
    time of a kill and has no deaths. It is faster than the walls on calm
    and damaged pillboxes, but 15 seconds slower on angry ones. Overall it
    does not beat the walls, which are cheap here because the tank starts
    with 40 trees.
  - With the lane approach, the tank enters the range at full speed on a
    straight line. Then the network sometimes leaves at 20 armour with the
    pillbox at 6 armour. The brain then attacks with its own take and
    counts the death as a refuel (all 16 deaths had 7 or 8 hits). The
    network did not see this entry in training.

  Everard take range, 4 seeds of each pillbox (`everard-range.py`):

  | Version | Taken | Mean s | Armour lost | Hits |
  |---|---|---|---|---|
  | The brain | 50/64 | 122.3 | 17.2 | 2.9 |
  | The brain, no walls on an open lane | 50/64 | 124.1 | 25.7 | 4.5 |
  | Scripted pass | 50/64 | 124.7 | 25.1 | 4.3 |
  | Network | 50/64 | 124.4 | 25.0 | 4.2 |

  Passes ran on pillboxes 0, 3, 4, 5, 6 and 14. The network was faster than
  the brain on 0 (107 s against 177) and 6 (110 against 133), and slower on
  3, 4, 5 and 14 (for example 175 s against 109 on pillbox 5). The other
  pillboxes had walls in every version.

  30-minute duels (`everard-duel-long.json`, `--vary-starts`, 256 games),
  the network against the current brain: −0.14 ± 0.10 pillboxes held over
  the game, −0.13 ± 0.23 bases held over the game, and 1743 deaths against
  1570. The network loses a little, so `takeNet` stays 0. The open-lane
  approach does not save time on Everard. A possible cause: the drive to the waiting
  tile may cost about as much time as the walls save.

- **The price of armour, a pass that drives through, and a swerve on the
  way out.** In 16 duels of 30 minutes on Everard, robot A made 623 refuel
  trips. Each took about 17.6 s to the base (`retreatingToRefuel`) and
  11.2 s on it, and restored 12.3 armour and 17.7 shells. With the way back,
  a trip costs about 45 s, so a hit (5 armour) costs about 9 s when the
  shells take half of the trip, and about 18 s when they take none. On
  1536 arena episodes (seeds from 60000), with the hit costs of 3, 10 and
  18 s:

  | Version | Deaths | 3 s | 10 s | 18 s | Full calm s | Calm hits |
  |---|---|---|---|---|---|---|
  | Default of 5fc9718 (finish wait 15, leave armour 30) | 4 | 1958.0 | 1929.1 | 1896.2 | 31.4 | 4.9 |
  | Finish wait 30, leave armour 35 | 1 | 1958.0 | 1937.3 | 1913.6 | 40.9 | 3.5 |
  | 4 hits, finish wait 30 | 2 | 1955.5 | 1935.0 | 1911.6 | 41.1 | 3.3 |

  The second line is level at 3 s and better at 10 and 18 s, so it is now
  the default (`finishCoolInterval` 30, `takeNetLeave` 35). On the Everard
  take range (4 seeds of each pillbox), it takes 121.3 s and 21.2 armour for
  each pillbox, against 116.6 s and 25.1 armour: 4.7 s more for 3.9 armour
  less, which is worth about 8 to 14 s.
  - `takePassTurnDistance` makes the pass drive in at full speed and turn
    away at that distance. On 768 episodes, turn distances of 3 to 6 tiles
    gave 99 to 198 deaths. Each pass fires for only about 1 s and takes 2 or
    3 armour from the pillbox, and the tank still takes about one hit in it.
  - By what the tank did when a hit landed, on 384 episodes of full
    pillboxes: about 430 to 450 hits while it stood and fired, 100 to 330
    while it drove in, 150 to 270 while it turned, and 0 to 8 while it faced
    away. So the way out is already safe.
  - `takeLeaveDodgeTicks`, `takeLeaveDodgeAngle` and `takeLeaveDodgeHold`
    make a leaving tank swerve from a shell that will pass within 0.8 tiles,
    and hold the swerve. A swerve of 20° is level (1898.2 against 1900.5 at
    18 s for each hit, 768 episodes), and 45° is worse (18 deaths). A first
    version also swerved in the turn to leave, where the swerve could flip
    the side of the turn, and it had 30 to 34 deaths. These parameters, and
    `takePassTurnDistance`, are 0 by default.

- **Hit and run.** `takePassHits` makes the scripted pass leave after the
  pillbox lost that much armour in the pass. With 5fc9718, the pass and its
  dodge are on by default, with `finishCoolInterval` 15 and
  `burstRetryInterval` 25 (1963.5 on 768 arena episodes, seeds from 60000,
  `--hit-seconds 3`). No setting of `takePassHits` (2, 3, 4 or 6), with
  retry waits of 25, 50 or 80 and finish waits of 15 or 30, beat it. The
  best was 6 hits with waits of 25 and 15 (1962.8), which plays almost as
  the pass without it. With 3 hits and waits of 50 and 30, the tank took 3.0
  hits on a full calm pillbox against 4.9, but the take lasted 57.0 s
  against 31.4 s.
  - The traces of 113 full calm takes: the pass without a hit limit used 2.1
    passes of 193 ticks and took 2.3 hits in each pass. With 2 hits, the tank
    used 3.0 passes of 176 ticks and took 1.7 hits in each. Each pass took
    the pillbox's armour down by 4 or 5, not 2, because the tank's shells
    still land after the pass decides to leave.
  - Each pass costs about 3.5 s of driving in and out, and about 1.5 hits,
    however few shells the tank fires: the gun reaches less far than the
    pillbox, so the tank must stand in range to fire. So more, shorter passes
    cost more than they save. `takePassHits` is 0 by default.

- **When the pass leaves, and when the tank goes back in.** A full calm
  pillbox took 50 s, but the tank fired for only about 4 s of it. After one
  hit at 35 armour, the pass left at `takeNetLeave` (30). The pillbox's fire
  interval falls from 100 to 6 ticks within 4 hits and comes back by 1 tick
  in 32 ticks, and the brain waits until it is back to `burstRetryInterval`
  (30), or to `finishCoolInterval` (50) when the next pass can finish the
  pillbox. No hit landed on a tank that faced away from the pillbox, so the
  way out costs little. These are existing parameters, so a sweep needs no
  code. On 768 arena episodes (seeds from 60000, `--hit-seconds 3`, scripted
  pass with the 10-tick dodge):

  | `finishCoolInterval`, `burstRetryInterval`, `takeNetLeave` | Deaths | Mean score | Full calm s | Full angry s | Damaged s | Calm hits |
  |---|---|---|---|---|---|---|
  | 50, 30, 30 (now) | 1 | 1951.9 | 48.0 | 57.7 | 17.7 | 4.1 |
  | 25, 30, 30 | 0 | 1959.8 | 40.9 | 56.3 | 17.7 | 4.1 |
  | 15, 25, 30 | 0 | 1963.5 | 31.4 | 43.8 | 14.4 | 4.9 |
  | 20, 25, 35 | 0 | 1962.1 | 34.6 | 49.5 | 17.4 | 3.7 |
  | 12, 25, 30 | 5 | 1951.9 | 29.5 | 41.8 | 12.4 | 5.3 |
  | 25, 20, 30 | 7 | 1945.3 | 34.6 | 46.4 | 17.7 | 4.3 |
  | 50, 30, 20 | 72 | 1595.8 | 25.1 | 25.6 | 5.6 | 7.2 |

  - A lower leave armour is much worse. A tank that stays takes many more
    hits from the angry pillbox. A wait of 20 or less for a retry also
    gives deaths.
  - The takes with walls kill in one sortie, so these waits do not change
    them (1972.9 with each setting).
  - Everard take range, 4 seeds of each pillbox: the brain with walls
    122.3 s and 17.2 armour, the pass now 125.0 s and 23.3 armour, the pass
    with 15, 25, 30 116.6 s and 25.1 armour, and with 20, 25, 35 119.2 s and
    21.4 armour.
  - Duels, 256 games of 30 minutes (`everard-duel-long.json`,
    `--vary-starts`): a robot with the pass (`takeNet` 1, the 10-tick dodge,
    15, 25) against the current brain. Pillboxes held over the game
    −0.06 ± 0.07, bases held over the game −0.11 ± 0.16, deaths 3458
    against 3304. This is level, within the noise.
  - Duels as above, of the brain with walls and only the shorter waits (15,
    25) against the current brain: pillboxes held over the game
    −0.01 ± 0.07, bases held over the game −0.00 ± 0.16, deaths 3402
    against 3343. Also level.
  - The duels probably do not show a faster take, because a take is a small
    part of a 30-minute game. The pass is faster on the arena and on the
    Everard range, so 5fc9718 turns it on.

- **The second steered network, and an angled approach.** The second
  steered run (100 generations, `--sigma 0.05`, `--hit-seconds 3`) gave the
  network the miss distance of each drive as three more inputs. Its check
  score stayed at 1949–1954 for all 100 generations. On the 1536 test
  episodes, its best network has 1532 kills, 4 deaths, a mean score of
  1948.7 and 3.4 hits for each take, level with the scripted dodge pass
  (1949.1). In each generation, the candidates scored about 1820 on average
  and the best about 1950, so most changes to the weights made the pass
  worse. The log is in `Simulator/Results/take-pass-steer2-2026-12-29`.
  - By the distance at the time of the shot, 229 of 702 hits came from shots
    at a tank that drove straight in at 7–8 tiles (0.86 of those shots hit),
    and 0 of 525 shots at a tank that moved across the line at that distance.
  - `takeApproachAngle` makes the scripted pass drive in at an angle beyond
    `takeApproachDistance`, and brake on its speed towards the pillbox. On
    384 episodes it did not help: at 45° and 7.5 tiles, 1 death, 1945.0 and
    3.5 hits, against 0 deaths, 1954.4 and 3.4 hits for the straight
    approach. At 7.0 tiles, or without the brake, it had 28–47 deaths. The
    hits at 7–8 tiles moved to 6–7 tiles. So these shells probably land
    after the tank stops to fire, and the distance at the time of the shot
    does not show where the tank takes the hit. `takeApproachAngle` is 0 by
    default.
  - The gun reaches `kMaxRange` less a margin, so the tank cannot fire from
    farther than about 6.8 tiles and give a dodge more time.
  - All the versions without walls take about 3.4 hits for each take. The
    hits probably come from the time that the tank stands to fire, which no
    dodge so far shortens.

- **A steered pass network, and tests of dodges.** `SteeredTakePass`
  (`Foundation/SteeredTakePass.swift`) gives the network two outputs: a
  change of the bearing of the scripted pass (up to `takeSteerTurn`, 90°)
  and a change of its speed. A fixed driver presses the keys, and the tank
  fires and leaves as in the scripted pass. The controller holds each output
  for `takeSteerHold` (5) ticks. Below `takeSteerDeadZone` (0.1), an output
  does not change the scripted pass: without the dead zone, a small constant
  output turned the tank a few degrees off the pillbox, the gun never aimed,
  and most candidates did not kill. The inputs are the shell paths at the
  present velocity (the time and the signed miss distance of the two nearest
  shells), the ticks since the last shot of the pillbox and until its next,
  the speed towards the pillbox and across the line to it, and the targets of
  the scripted pass. The shape of the network picks the controller
  (`TakePassNetworks.load`), so the old networks still load. On 1536 arena
  episodes (seeds from 60000, `--hit-seconds 3`, with the 10-tick dodge):

  | Version | Kills | Deaths | Mean score | Full calm s | Full angry s | Hits |
  |---|---|---|---|---|---|---|
  | Scripted dodge pass | 1532 | 4 | 1949.1 | 48.1 | 59.6 | 3.4 |
  | Steered, all outputs 0 | 1530 | 6 | 1946.1 | 49.8 | 59.9 | 3.4 |
  | Steered, trained 100 generations (`--sigma 0.05`) | 1531 | 5 | 1947.7 | 48.3 | 57.9 | 3.4 |
  | Model speed dodge with the 10-tick dodge | 1484 | 52 | 1882.9 | 56.9 | 60.1 | 4.1 |
  | Model speed dodge alone | 1312 | 224 | 1670.1 | 56.2 | 44.8 | 4.8 |
  | Weave of 90°, waiting for the gun | 452 | 111 | 1389.9 | 116.8 | 114.3 | 8.6 |

  - The trained steered network is level with the scripted dodge pass. Its
    check score stayed at 1949 ± 5 for all 100 generations.
  - With `takeDodgeModel`, the scripted pass takes the drive (brake, keep or
    accelerate) that makes the shells miss by the most (`ShellDodger`), when
    its own drive lets a shell hit. This is much worse. A shell from a
    pillbox ahead flies along the line to the tank, so a change of speed
    along that line does not make it miss, and it costs time.
  - A weaving tank kept its speed and swung from side to side, to fire as it
    swung through the pillbox. It fired too rarely and took about 9 hits for
    each take, so I removed it.
  - The shots of the pillbox, from the traces of 192 episodes of the scripted
    dodge pass: 4684 shots and 702 hits (0.15 for each shot). Of the shots at
    a stopped tank, 0.36 hit, and of the shots at a tank that drives towards
    or away from the pillbox, 0.33. Of the 2691 shots at a tank that moves
    across the line, only 12 hit. These shots are probably mostly at a tank
    that leaves, so that the shell falls short. In a weave, 0.23 of the shots
    at a tank that moves across the line hit.
  - The tank fires only along its heading, so a tank that fires drives
    towards the pillbox or stands still. From a stop, a turn of 90° takes
    0.63 s and a move of 0.6 tiles another 0.7 s, but the shell of a pillbox
    at 6.8 tiles flies for about 1 s. So a tank at its firing distance probably
    cannot dodge a shell after the pillbox fires it.
  - The second steered run has the miss distance of each drive as three more
    inputs (27 inputs).
  - The log of the first steered run is in
    `Simulator/Results/take-pass-steer-2026-12-29`.

- **The pass network, trained from the scripted dodge with a cost for
  hits.** The third run of `train-take-pass.py` (100 generations) started
  from the scripted pass with the 10-tick dodge (`takeDodgeTicks` 10,
  `takeDodgeAngle` 90). With `--hit-seconds 3`, each hit on the tank cost
  3 seconds in the score of a kill. The check score was 1949.2 at every
  check, the same as the scripted dodge pass. On 1536 new arena episodes
  (seeds from 60000), with the same hit cost:

  | Version | Kills | Deaths | Mean score | Full calm s | Full angry s | Damaged s | Hits |
  |---|---|---|---|---|---|---|---|
  | Scripted dodge pass | 1532 | 4 | 1949.1 | 48.1 | 59.6 | 17.4 | 3.4 |
  | Network of the second run | 1527 | 9 | 1941.0 | 49.8 | 60.3 | 18.0 | 3.5 |
  | Network of this run | 1532 | 4 | 1949.1 | 48.1 | 59.6 | 17.4 | 3.4 |

  - The network of this run plays exactly as the scripted dodge pass. Its
    outputs never become large enough to change a key. In each generation
    the current network scored about the same as the best candidate, and
    the candidates scored lower on average. So each change of the keys that
    the candidates tried cost more than it gained, and the training moved
    the network away from all of them.
  - The scripted dodge pass is a local optimum for this score and for
    small changes of the weights. To find a better dodge, a run needs
    larger steps (a larger `--sigma`), or a network with more control over
    the keys than an addition to the scripted choice.
  - The network of the second run did not train with the dodge, and it is
    worse in this build: 9 deaths, 7 of them on angry pillboxes.
  - The log is in `Simulator/Results/take-pass-dodge-2026-12-29`.

- **The pass network, trained for 100 more generations.** The second run
  resumed from generation 100 and stopped at generation 200. The check
  score went above 1964 only by noise: its best was 1970.0, at generation
  150, and generation 200 scored 1959.3. On 1536 new arena episodes
  (seeds from 60000), in the build with the lane approach:

  | Version | Kills | Deaths | Mean score | Median s | Full calm s | Full angry s | Damaged s | Hits |
  |---|---|---|---|---|---|---|---|---|
  | Scripted pass, without walls | 1530 | 6 | 1956.2 | 46.5 | 50.6 | 57.4 | 17.8 | 3.8 |
  | Second network, generation 100 | 1533 | 3 | 1964.7 | 28.4 | 47.0 | 56.8 | 17.7 | 3.7 |
  | Second network, generation 150 | 1527 | 9 | 1957.5 | 28.3 | 47.1 | 56.8 | 17.4 | 3.7 |

  - The extra generations did not improve the network. Generation 150 has
    the best check score, but on new seeds it dies more often than
    generation 100.
  - The median of all kills is misleading. The calm and angry pillboxes
    take about 50 s, the damaged ones about 17 s, and the median falls in
    the gap between them, so a small shift moves it far. Within each kind
    of pillbox, the network is only about 3.6 s faster than the scripted
    pass on calm pillboxes, and the same on the others. So the earlier
    report of “14 s faster at the median” was wrong.
  - The network beats the scripted pass by a small margin: fewer deaths
    and a little less time on calm pillboxes. It did not learn to avoid
    shells: its hits are 3.7 against 3.8.
  - The log of all 200 generations is in
    `Simulator/Results/take-pass-lane-2026-12-28`. `best.json` there is
    still generation 100.

- **The pass network, trained with the lane approach.** The second run
  of `train-take-pass.py` (100 generations, from the scripted pass) used
  a build with the lane approach, so that the training sees the fast,
  straight entry into the range. The check score stayed between 1950 and
  1956 until generation 80, and rose to 1964.3 at generation 90. The
  network and the log are in `Simulator/Results/take-pass-lane-2026-12-28`.
  Arena, 384 episodes, in the build with the lane approach:

  | Version | Kills | Deaths | Mean score | Median s | Full calm s | Full angry s | Hits |
  |---|---|---|---|---|---|---|---|
  | The brain, with walls | 384 | 0 | 1974.3 | 29.3 | 31.4 | 31.5 | 0.6 |
  | Scripted pass | 381 | 3 | 1949.3 | 42.1 | 50.6 | 57.2 | 3.9 |
  | First network | 368 | 16 | 1888.9 | 26.0 | 27.1 | 47.1 | 3.9 |
  | Second network | 382 | 2 | 1958.2 | 27.8 | 46.9 | 56.6 | 3.7 |

  - The training on the lane entry removed most of the deaths: 2 against
    16. But the second network kills full pillboxes about as slowly as the
    scripted pass, and the first network was 20 seconds faster on calm
    ones. The fast take of a full pillbox came only late in the run, so
    the run may have stopped before it converged.
  - Neither network beats the walls in the arena, so the Everard checks
    and the duels did not run for the second network.

- **A scripted dodge in the pass.** Before more training aims the
  network at shells, this test asks whether a tank can dodge a pillbox
  shell at all. With `takeDodgeTicks` above 0, the scripted pass turns
  until the pillbox is `takeDodgeAngle` degrees to one side and
  accelerates, while a shell that flies at the tank lands within that many
  ticks. Arena, 384 episodes; the pillbox shots and hits come from the
  events of the runs:

  | Dodge ticks, angle | Kills | Deaths | Median s | Hits | Hits a pillbox shot |
  |---|---|---|---|---|---|
  | No dodge | 381 | 3 | 42.1 | 3.9 | 0.16 |
  | 8, 90° | 383 | 1 | 41.8 | 3.5 | 0.15 |
  | 10, 90° | 383 | 1 | 41.9 | 3.4 | 0.14 |
  | 12, 90° | 384 | 0 | 47.1 | 3.4 | 0.14 |
  | 15, 60° | 384 | 0 | 50.0 | 3.2 | 0.12 |
  | 20, 90° | 371 | 13 | 56.3 | 3.8 | |
  | 25, 90° | 337 | 47 | 59.0 | 4.8 | 0.17 |
  | 40, 90° | 244 | 108 | 69.1 | 7.7 | |

  - A short dodge works: at 10 ticks the kill takes the same time with
    about 12% fewer hits, and at 15 ticks about 25% fewer hits a shot, for
    8 seconds more. In 15 ticks the tank turns only about 43°, so 60° and
    90° give the same result.
  - A long dodge turns the tank away from the pillbox for too long. The
    pass then lasts longer, the pillbox fires more, and the tank dies more.
  - Even without a dodge, only about 1 pillbox shot in 6 hits, because the
    pillbox aims for the tank’s present velocity and the tank changes it.
    So a better dodge can save perhaps 0.5 to 1 hit a take.

- **A pool of opponents.** `Simulator/pool.sh` plays one robot against six
  opponents in 30-minute duels on Everard. The opponents are the tuning
  robot with a parameter file from `Simulator/Pool` or a play style: the
  standard brain, pillboxes first (`ratioWithOpponents` 1), a raider
  (`holdCore` 2, `corePills` 1), the fortifier, the thief and the hunter.
  `duel.py --a-env` and `--b-env` now give each robot its own variables in
  both seats. The current brain against the pool, 64 games each:

  | Opponent | Pillboxes held over the game | Bases held over the game | Deaths, ours against theirs |
  |---|---|---|---|
  | Standard | −0.00 ± 0.20 | −0.00 ± 0.43 | 429 against 429 |
  | Pillboxes first | +0.41 ± 0.21 | +3.34 ± 0.23 | 290 against 471 |
  | Raider | −0.01 ± 0.21 | +0.04 ± 0.42 | 409 against 437 |
  | Fortifier | +0.16 ± 0.22 | +1.17 ± 0.40 | 352 against 442 |
  | Thief | +2.91 ± 0.16 | +7.41 ± 0.17 | 228 against 171 |
  | Hunter | −0.10 ± 0.18 | −0.09 ± 0.42 | 458 against 404 |

  No opponent of the pool beats the brain. The brain loses only 0.2 to 0.4
  pillboxes a game to them, and its defence rules seldom start: in 64 games,
  8 to 66 drives to repair a pillbox and 0 to 16 drives home. So the pool
  cannot yet measure the defence of pillboxes.

- **A search for a stronger opponent.** `Simulator/evolve-opponent.py`
  changes the play style and 31 take parameters of the opponent, and plays
  each candidate in 32 duels against the shipped brain. A candidate that
  scores higher than the champion must win again on 32 new duels before it
  becomes the champion. The search had 12 candidates in generation 0 and 12
  generations of 6 mutants each: about 3,300 duels in all. The log and the
  champion are in `Simulator/Results/opponent-search-2026-12-29`.

  The champion is a hunter with low attack armour (`minArmour` 23) and a
  high death cost (340). In 64 new duels the brain was level with it:
  +0.08 ± 0.16 pillboxes and +0.26 ± 0.45 bases held over the game. The
  brain lost 0.12 pillboxes a game. No candidate in the search was clearly
  stronger than the brain. The parameters change how the robot weighs its
  goals, but they do not add a goal, so this opponent seldom attacks the
  pillboxes of the brain.

- **An attacker of enemy pillboxes.** After 30 minutes, about 10 of the 16
  pillboxes are still neutral, so a robot seldom attacks an owned pillbox.
  Two new parameters, both off by default, make an opponent go after them:
  `enemyPillTiles` makes a pillbox of another player count as that many
  tiles nearer, and `besiegePills` 1 sends the tank back to the enemy
  pillbox that it attacked last until it falls, and to refuel for it. The
  log of a target now gives the owner of the pillbox. In 32 duels each,
  with pillboxes first (`ratioWithOpponents` 1):

  | Opponent | Pillboxes held, brain minus opponent | Pillboxes lost by the brain a game |
  |---|---|---|
  | `enemyPillTiles` 0 | +0.55 ± 0.36 | 0.22 |
  | `enemyPillTiles` 150 | +0.61 ± 0.35 | 0.28 |
  | `enemyPillTiles` 80 and siege | +0.65 ± 0.36 | 0.31 |
  | The same, against a brain without `homeDefence`, `repairTrips` and `defendFromBuilders` | +0.66 ± 0.34 | 0.31 |

  The opponent now attacks the pillboxes of the brain 2 to 3 times a game,
  but it seldom takes one. Of about 100 attacks on them, 21 ended in a fight
  with the brain's tank, 10 in a trip for trees, and about 13 at once,
  because the attack refused the target. The defence rules of the brain did
  not change its losses, so the weakness is in the attack.

  With `besiegePills` 1 the tank now also stays on the attack: it does not
  leave it to defend or for a fight that it need not take. In 64 duels the
  brain still lost 0.30 pillboxes a game, and held +0.47 ± 0.26 pillboxes
  and +3.34 ± 0.28 bases more over the game. The opponent died 460 times
  against 293. Of 156 attacks on the pillboxes of the brain, 71 started on a
  full pillbox and 37 on a dead one. 28 ended in a trip for trees, 22 in a
  fight that the tank had to take, and 47 in a sortie that ended without the
  pillbox. The pillboxes of the brain stand in pairs that cover each other,
  and the attacker cannot take them with the take that the brain uses on a
  neutral pillbox.

- **Spikes.** A pillbox shell hits every pillbox in its way, and it flies
  over bases. So a friendly pillbox that stands behind an enemy pillbox, in
  range of the enemy base, fires at the enemy tank when that tank refuels,
  and each shell hits the enemy pillbox first. With `spikePills` 1, a tank
  that holds a defended base keeps a spare carried pillbox. It puts it down
  behind a live enemy pillbox that covers an enemy base, from a stand tile
  outside the range of every hostile pillbox, because pillboxes do not fire
  at builders. It makes the spike angry when an enemy tank comes near, and
  the normal rules pick up the dead enemy pillbox. In the drill
  `pill-pair-spike` with one carried pillbox and the spike kept from the
  start, the attacker killed 0.56 of the 2 enemy pillboxes in 16 runs,
  against 0.06 without the spike. In seed 4 the spike killed one enemy
  pillbox, the tank put that pillbox down as a second spike, and the tank
  ended with all three.

  In 64 duels against the brain without it, the first version held −0.37 ±
  0.18 pillboxes over the game. It started 384 spikes and placed 31: the
  wait on the stand tile counted as stuck, so the tank dropped the spike and
  started it again. The wait no longer counts, a dropped spike tile waits 3
  minutes, and the tank keeps a pillbox for a spike only once a friendly
  pillbox covers a friendly base. Then, in 64 duels each:

  | Opponent | Pillboxes held over the game | Bases held over the game | Spikes started / stood |
  |---|---|---|---|
  | The brain without the spike | −0.16 ± 0.18 | −0.26 ± 0.41 | 57 / 23 |
  | Pillboxes first | +0.12 ± 0.18 | +3.01 ± 0.22 | 107 / 31 |

  The spike stays off by default until it wins.

- **A higher price for pillbox fire on paths.** At full armour a path tile
  next to a hostile pillbox cost at most 3 road tiles, so the planner took a
  crossing of 10 tiles of fire before a detour longer than about 10 tiles.
  `fireDanger` is now that extra cost (2 before); it still rises with the
  square of the armour that the tank lacks, and the price of 500 below 5
  armour stays. With `hurries` 1, a tank that drives to pick up a dead
  pillbox, or that an enemy tank chases on its way to refuel, prices the
  fire as at full armour. In 64 duels each against the brain without them:

  | Version | Deaths, ours against theirs | Pillboxes held over the game | Bases held over the game |
  |---|---|---|---|
  | `fireDanger` 6 | 393 against 421 | −0.08 ± 0.16 | −0.02 ± 0.44 |
  | `fireDanger` 12 | 378 against 454 | −0.20 ± 0.15 | −0.09 ± 0.35 |
  | `fireDanger` 6, `hurries` 1 | 399 against 420 | −0.11 ± 0.15 | −0.04 ± 0.44 |
  | `fireDanger` 12, `hurries` 1 | 379 against 439 | −0.28 ± 0.16 | −0.24 ± 0.35 |

  A higher price saves deaths, about 1.2 a game at 12, but the tank holds
  fewer pillboxes: the detours cost time. The hurry rule did not help. Both
  stay at the old values (`fireDanger` 2, `hurries` 0).

- **An agenda of dead, weak and damaged pillboxes.** In a game against the
  user, the brain shot neutral pillbox 8 dead beside the user's pillbox 7 at
  4 armour, fought the user's tank, and then drove off to explore with 40
  armour and 14 shells. The user picked up pillbox 8. Nothing brought the
  tank back after the fight, a live pillbox needs 20 shells, and the tank
  does not go for a dead pillbox that a live one covers. With `agenda` 1, a
  free tank first does the best entry of an agenda, by its value less the
  drive in tiles: a dead pillbox to pick up (100, or 50 when an enemy tank
  is nearer), a pillbox of 8 armour or less to finish (up to 80, and 60 more
  for each dead pillbox in its range), and a friendly pillbox of 7 armour or
  less to repair (50, and 40 more when an enemy tank is within 15 tiles). A
  finish needs the armour of the pillbox plus 4 shells, and 20 armour. An
  entry that starts 4 times in a minute without a change of the armour of
  its pillbox pauses for a minute. The drill `pill-weak-dead` puts a
  pillbox of the opponent at 4 armour beside a dead neutral pillbox; both
  versions take the pair in about 40 seconds, because the tournament game
  makes the tank refuel first. In 64 duels each:

  | Opponent | Pillboxes held over the game | Bases held over the game | Agenda starts |
  |---|---|---|---|
  | The brain without the agenda | +0.01 ± 0.20 | −0.04 ± 0.46 | 296 |
  | Pillboxes first | +0.51 ± 0.23 | +3.38 ± 0.22 | 581 |

  Against pillboxes first the brain without the agenda held +0.41 ± 0.21
  and +0.55 ± 0.36 in earlier rounds, so the agenda is level in duels. It
  stays off by default, and the play-test app has it on.

- **A game in phases: settle, secure, expand.** The user's plan is to take
  three bases, cover them with pillboxes, and then take other bases. With
  `homeBases` 3, a player with opponents settles (takes neutral bases near
  each other, and explores for them), secures (takes the pillboxes near its
  open home bases, puts each one down before the next attack, and refuels
  for a pillbox instead of a raid), and expands when live pillboxes cover
  `homeCover` home bases. A home base that loses its cover starts the second
  phase again. `secureMinutes` limits that phase. In 64 duels each against
  the brain without phases, seeds from 101, and then from 501:

  | Version | Pillboxes held | Defended bases held | Bases held | Deaths |
  |---|---|---|---|---|
  | 3 bases, cover 3 | +0.49 ± 0.24 | +0.21 ± 0.14 | −3.65 ± 0.21 | 402 against 317 |
  | 3 bases, cover 2 | +0.23 ± 0.21 | +0.11 ± 0.13 | −3.01 ± 0.28 | 422 against 348 |
  | 3 bases, cover 2, 3 minutes | +0.04 ± 0.22 | −0.02 ± 0.14 | −2.76 ± 0.32 | 441 against 338 |
  | 5 bases, cover 3, 5 minutes | −0.09 ± 0.21 | −0.16 ± 0.15 | −2.17 ± 0.31 | 443 against 293 |
  | 3 bases, cover 2, 5 minutes, `agenda` 1 | +0.06 ± 0.19 | +0.02 ± 0.13 | −2.99 ± 0.27 | 425 against 338 |
  | 3 bases, cover 3, new seeds | +0.03 ± 0.22 | −0.08 ± 0.14 | −3.79 ± 0.20 | 425 against 332 |
  | The same with `agenda` 1 and `spikePills` 1, new seeds | −0.31 ± 0.21 | −0.31 ± 0.13 | −4.08 ± 0.18 | 454 against 317 |

  - The gain in pillboxes of the first round did not repeat on new seeds.
  - The opening changes as planned: the first neutral pillbox comes at 2.5
    to 2.9 minutes against about 7, and the player takes about twice as many
    neutral pillboxes in the first 10 minutes (1.11 against 0.47, and 0.94
    against 0.53).
  - The lead does not last. All three home bases had cover at some time in
    only 27 and 21 of 64 games, and most deaths (4.8 of 6.3 a game) come in
    the second phase. Three bases also run out of shells.
  - The phases stay off by default.

- **The phases with a race, quick raids and a growing home.** The user's own
  games against the brain gave the target: 5 or 6 bases in the first 3
  minutes, then a pillbox each 1 to 3 minutes, and about 20 raids a game on
  bases that were already weak and that the enemy tank was far from. At 30
  minutes the user held 7.5 bases (6.5 with cover) and 11.5 pillboxes.

  In 9 traced duels of the phases as first built, the enemy tank did all or
  part of the damage in 47 of 60 deaths, and 24 deaths came with fewer than
  10 shells. Three bases do not feed the tank. So the phases have new
  parameters, all off by default: `raceMinutes` (neutral bases come first,
  the nearest first), `cheapRaidArmour` and `cheapRaidTiles` (raids during
  the second phase on enemy bases that no pillbox and no visible tank
  protects), `growHome` (each held base joins the covered home, so the
  player never stops), `frontierTiles` (raids near the home come first) and
  `forwardPills` (a carried pillbox goes beside an enemy base, and then the
  tank takes the base). The best version is `homeBases` 3, `raceMinutes` 10,
  `cheapRaidArmour` 90, `cheapRaidTiles` 40, `coverDrives` 0, `growHome` 1,
  `frontierTiles` 0.5, `missedShellTicks` 80, `forwardPills` 2. Against the
  brain without phases:

  | Version | Duels | Pillboxes held | Defended bases held | Bases held |
  |---|---|---|---|---|
  | The phases as first built, seeds 501 | 64 | +0.03 ± 0.22 | −0.08 ± 0.14 | −3.79 ± 0.20 |
  | Without `forwardPills`, screen, seeds 801 | 32 | +0.88 ± 0.23 | +0.62 ± 0.20 | +0.37 ± 0.46 |
  | Without `forwardPills`, seeds 501 | 64 | +0.30 ± 0.19 | +0.28 ± 0.14 | −0.14 ± 0.40 |
  | Without `forwardPills`, 50 minutes, seeds 901 | 48 | +0.30 ± 0.47 | +0.25 ± 0.29 | −0.90 ± 0.50 |
  | The best version, seeds 1001 | 40 | +0.23 ± 0.25 | +0.19 ± 0.20 | −0.22 ± 0.61 |
  | The best version, seeds 1301 | 64 | −0.00 ± 0.21 | +0.07 ± 0.16 | −0.28 ± 0.47 |

  - The new version no longer loses bases, but it does not win. The seeds
    from 801 chose the settings, so their gain does not count.
  - The pillbox rate is the gap: about 2.5 pillboxes at 30 minutes, against
    11.5 for the user. The time in range for a take is about the same (14
    seconds, against 15 to 20).
  - After minute 6 the tank has the stocks for a pillbox attack only 25% of
    the time, and it attacks in only 39% of that.
  - The forward pillbox is rare: about 10 plans in 20 games.
  - Level or worse, and removed: pillboxes on the way during the race, and
    short raids only when the tank is ready for a pillbox. No gain from an
    attack at 25 armour, fewer fights, or the agenda.
  - The scenario `everard-duel-50` is the duel of 50 minutes.

- **Why the tank takes so few pillboxes: the enemy, not the take.** Traced
  duels of the best version of the phases, after minute 6 (24 minutes a
  game):

  | | Against the previous brain | Alone (12 games, no phases) |
  |---|---|---|
  | Pillboxes taken in 30 minutes | 3.8 | 13.8 |
  | Shells gained in a game | 389 | 435 |
  | Shells used on pillboxes | 83 | 287 |
  | Shells lost in deaths | 106 (7.1 deaths) | 29 (1.2 deaths) |
  | Minutes in pillbox attacks | 4.0 | 14.6 |
  | Minutes on the way to or at enemy bases | 6.6 | 0 |
  | Minutes that the tank refuels or drives to refuel | 9.4 | 5.4 |

  - The supply is enough: the bases of the player hold about 355 unused
    shells. In the user's games, the user got about 145 shells each 10
    minutes, against 103 for the robot.
  - A tank with 40 armour and 10 to 19 shells left an empty base as ready
    ("goOnShells" is 10), but an attack needs 20 shells, so it explored: 22
    short runs a game. `readyRefuel` sends it to a base that can fill it, and
    keeps it from a change to a nearer empty base on the way. The choices to
    explore during the second phase fell from 16.7 to 1.4 a game, and the
    duels stayed level.
  - `readyPillsFirst` takes a pillbox before a quick raid when the tank has
    the stocks. With a race of 3 minutes the tank took 5.9 pillboxes a game,
    but it lost bases, and the enemy took 1.4 of its pillboxes.

  40 duels each, seeds from 1001, against the brain without phases:

  | Version | Pillboxes held | Bases held |
  |---|---|---|
  | The best version of the phases | +0.23 ± 0.25 | −0.22 ± 0.61 |
  | + `readyRefuel` | +0.07 ± 0.26 | −0.38 ± 0.60 |
  | + `readyRefuel`, `readyPillsFirst` | +0.15 ± 0.25 | −0.75 ± 0.56 |
  | + `readyRefuel`, raids within 60 tiles | +0.05 ± 0.22 | −0.21 ± 0.62 |
  | + `readyRefuel`, race of 3 minutes | +0.30 ± 0.27 | −1.42 ± 0.53 |
  | + `readyRefuel`, `readyPillsFirst`, race of 3 minutes | −0.12 ± 0.31 | −2.18 ± 0.48 |

  Both parameters are off by default.

- **Fewer deaths: a new tank has no shells.** Traced duels of the phases with
  `readyRefuel` (12 games, 89 deaths, 7.4 a game): the enemy tank did the
  damage in 51 deaths, a pillbox in 26, both in 9. After 29 of 83 respawns, the
  tank died again before it had 20 shells. In one game, it died about 8 times
  at the same base, under the fire of a neutral pillbox.

  - `emptyCare`: a tank with fewer shells than this keeps its paths away from
    the enemy tanks and refuels before its other goals. In the race for bases,
    a neutral base still comes first.
  - `deadlyBaseMinutes`: the tank does not go back to refuel under the fire of
    a pillbox at a base near which it died.
  - `breakOffHits`: the tank leaves a fight that it loses. It gave fewer
    deaths at 2, but no gain in pillboxes or bases.
  - With `emptyCare` 10 and `deadlyBaseMinutes` 5 (before the exception for
    the race), 18 of 64 respawns ended before 20 shells, and pillbox deaths
    fell from 24 to 14 in 12 games.

  Against the brain without phases. The first four rows are 40 duels each,
  seeds from 1501. The last three are 64 duels each, unseen seeds from 1701:

  | Version | Pillboxes held | Covered bases held | Bases held | Deaths, ours against theirs |
  |---|---|---|---|---|
  | Phases with `readyRefuel` | +0.07 ± 0.25 | +0.09 ± 0.21 | −0.20 ± 0.48 | 283 / 252 |
  | + `emptyCare` 10, `deadlyBaseMinutes` 5 | +0.30 ± 0.29 | +0.33 ± 0.21 | −0.58 ± 0.51 | 234 / 244 |
  | + `breakOffHits` 2 as well | +0.10 ± 0.29 | +0.27 ± 0.20 | −0.70 ± 0.49 | 208 / 239 |
  | + `breakOffHits` 3 as well | +0.14 ± 0.29 | +0.20 ± 0.22 | −0.65 ± 0.57 | 229 / 266 |
  | Phases with `readyRefuel` | +0.28 ± 0.24 | +0.31 ± 0.18 | −0.15 ± 0.46 | 425 / 399 |
  | + `emptyCare` 10, `deadlyBaseMinutes` 5 | +0.38 ± 0.23 | +0.38 ± 0.18 | −0.33 ± 0.47 | 373 / 411 |
  | + `readyPillsFirst` as well | +0.42 ± 0.24 | +0.32 ± 0.18 | −1.02 ± 0.43 | 390 / 332 |

  The two rules cut the deaths in both sets. Their own gain in pillboxes over
  the phases is within the noise. All three parameters are 0 by default, and
  default play is unchanged (4 games, the same events).

- **Where the bases go, and refuelling at a covered base.** Traced duels of
  the phases (24 games): each side took about 21 bases a game from the other
  and lost as many. The median hold of an uncovered base was 43 to 50
  seconds. The phases lost 1.67 uncovered bases for each 10 base-minutes,
  against 0.12 covered ones. Each placed pillbox already covered a base, so
  the number of pillboxes limits the cover, not their places.

  - The tank spent 3.1 of its 5.4 minutes a game on bases at bases with less
    than 10 armour. In 34 waits of 15 seconds or more at an empty base, no
    other open base of the player had 15 shells, but it nearly always held
    full bases that a live pillbox covers.
  - `calmRefuelTiles`: a tank with few shells and at least 30 armour refuels
    at such a base while the pillbox is calm. It leaves with 30 shells, or at
    20 armour. A base gives armour faster than a calm pillbox takes it.
  - `shelterWalls` (the user's idea): the builder puts walls between the
    pillbox and the base while the tank waits out of range, and then a weak
    tank refuels behind them. The far wall goes up first, because the near one
    stops the builder. The tank first gets the trees when it has too few. In 60
    games, 10 shelters were planned and 7 stood.
  - Repeated refuel drives: the estimate of a base's stocks can be wrong, or
    the way can be blocked, and the tank started the same drive up to 404
    times in a game. After 3 drives in a minute, the base does not count for a
    minute. This needs `readyRefuel`.

  Against the brain without phases, unseen seeds from 2201, 64 duels each:

  | Version | Pillboxes held | Covered bases held | Bases held | Deaths, ours against theirs |
  |---|---|---|---|---|
  | Before (`emptyCare` 10, `deadlyBaseMinutes` 5) | +0.10 ± 0.21 | +0.23 ± 0.14 | −0.30 ± 0.40 | 354 / 421 |
  | + `calmRefuelTiles` 30, `shelterWalls` 2 | +0.17 ± 0.18 | +0.20 ± 0.13 | −0.38 ± 0.40 | 356 / 413 |
  | + `cheapRaidTiles` 80 as well | +0.19 ± 0.17 | +0.21 ± 0.13 | −0.16 ± 0.40 | 343 / 463 |

  The differences between the versions are within the noise. In the screens (40
  duels each), `calmRefuelTiles` alone gave −0.48 ± 0.50 bases, and
  `emptyCare` 5 instead of 10 gave −0.42 ± 0.54 and more deaths. The new values
  are 0 by default, and default play was unchanged (4 games, the same events).

- **New rules are on by default now.** The user decided (2026-12-30) that a
  rule goes on by default unless it is significantly worse in duels: the
  opponent has the same weaknesses as the brain, so level duels say little
  about good play. This replaces each “stays off” above for these rules:

  - The phases with their best values (`homeBases` 3 and the values of the
    entry above, with `cheapRaidTiles` 80), the rules against deaths, and the
    refuel rules (`calmRefuelTiles` 30, `shelterWalls` 2).
  - `agenda` 1, `spikePills` 1, `focusTiles` 20.
  - The tree and mine rules: `mineEnemyBases` 3, `greedyTrees` 1,
    `pillTreeStock` 24, `treeDetourTiles` 6, `leaveDrainedBases` 1,
    `forestBaseTiles` 5, `treeStock` 32, `treeStockTiles` 10,
    `aheadTreeReach` 5, `baseTreeFill` 1, `baseForestTiles` 8.

  Against the earlier defaults, 40 duels for each group (seeds from 2401) and
  then the full set on unseen seeds from 2601:

  | Version | Pillboxes held | Covered bases held | Bases held | Deaths, ours against theirs |
  |---|---|---|---|---|
  | Phases | +0.15 ± 0.23 | +0.17 ± 0.18 | −0.14 ± 0.42 | 217 / 278 |
  | + agenda, spike, focus | +0.19 ± 0.24 | +0.24 ± 0.19 | −0.23 ± 0.43 | 225 / 287 |
  | + tree and mine rules | +0.17 ± 0.28 | +0.18 ± 0.20 | −0.03 ± 0.44 | 207 / 278 |
  | + `fireDanger` 6, `hurries` 1, `wallReturn` 2 | −0.18 ± 0.24 | +0.00 ± 0.17 | −0.94 ± 0.53 | 225 / 259 |
  | Full set without the last group, `coverDrives` 0, 64 duels | +0.29 ± 0.21 | +0.25 ± 0.17 | −0.08 ± 0.45 | 324 / 431 |
  | The same with `coverDrives` 1 (the default), 48 duels | +0.06 ± 0.23 | +0.10 ± 0.18 | −0.42 ± 0.55 | 265 / 303 |

  Alone (16 games each, `coverDrives` 0), the full set took 13.56 pillboxes
  with 0.69 deaths, against 13.88 with 1.44.

  - Off because they were significantly worse: the group with `fireDanger` 6,
    `readyPillsFirst`, `pillsFirst`, `homePillTiles`, `hostileShellReserve`,
    `treeRefill`, `fireDanger` 12.
  - Off for other reasons: `breakOffHits`, `safeBaseBonus`, `duelWallShells`
    and `fightMinShells` did not do what they are for, or cost deaths.
    `holdCore` and `refuelForPills` do the work of the phases in another way.
    `deforestTiles` leans to a loss and doubles the waits for the builder.
  - `Simulator/Pool/standard.json` now holds all the values of the earlier
    defaults, and the other pool files build on them. Add each new parameter
    to these files with its “off” value, or the pool opponents change.

- **Pillboxes beside our bases first, and trees that arrive.** The user beat
  the brain 11 bases to 0 in 44 minutes (2026-12-30). The brain held 8 bases at
  minute 8, but never covered more than one. It attacked pillbox 10 of the
  user again and again without walls, and the user repaired it each time.
  Pillbox 10 hit the tank 33 times, while the user took the neutral
  pillboxes. The causes and the changes, all on by default:

  - **Trees:** a trip for trees ended as soon as the tank crossed the range of
    any pillbox, and then no trip started for 30 seconds. So the tank had 0
    trees from minute 10 to 20. Now it drives on (`treeTripCrossing`). In the
    new scenario `trees-past-pill`, the first trip brings 24 to 32 trees, not
    0, in 4 seeds.
  - **Walls:** a tank without the trees for walls does not attack a pillbox of
    another player that half a sortie cannot finish (`wallTreesRequired`).
  - **Repairs:** each repair by the owner in the last 5 minutes makes a
    pillbox count as 40 tiles farther (`repairedPillTiles`, `PillRepairWatch`).
  - **Choice:** a neutral pillbox that covers a friendly base counts as 40
    tiles nearer (`opensBaseTiles`), and comes before a quick raid
    (`openingPillsFirst`). Bases 0, 2 and 5 were full for most of the
    game under such pillboxes.
  - **Race:** the race for bases ends when only raids are left
    (`raceEndsWithBases`), not always after 10 minutes.

  Duels against the brain before these changes:

  | Version | Games | Pillboxes held | Covered bases held | Bases held | Deaths, ours against theirs |
  |---|---|---|---|---|---|
  | Trees and walls only | 40 | +0.15 ± 0.22 | +0.06 ± 0.19 | +0.04 ± 0.58 | 216 / 240 |
  | All without `openingPillsFirst` | 64 | +0.21 ± 0.19 | +0.20 ± 0.15 | −0.20 ± 0.36 | 379 / 369 |
  | All | 64 | +0.42 ± 0.16 | +0.25 ± 0.12 | −0.86 ± 0.32 | 377 / 358 |

  With all changes the brain captured 1.53 pillboxes in the first 10 minutes,
  against 0.75. It holds fewer bases, significantly. It is on because the
  user counts pillboxes more, and their games show the same.

  Not fixed: a tank can drive onto a dead pillbox beside a hot one, die, and
  do it again (6 times in one seed of the scenario). In duels a second death
  at the same pillbox came in 4 of 120 games. The brain also still explores
  with few shells late in a lost game, and stands still with no way to refuel.

- **Refuelling under fire, and targets that nobody contests.** The user won
  a game in 29 minutes. The tank had fewer than 10 shells for 24 of them, and
  for 18 of those it owned a base with 60 shells or more. It left full bases
  at once because its armour was 20 or less, and the shell dodge drove it off
  the base. It also took one base from the user nine times.
  - `staysWhileGaining`: the tank stays under one calm pillbox while the base
    gives armour faster than the pillbox takes it.
  - `holdsBaseUnderFire`: it does not dodge there. It parks on the side of
    the pillbox, faces it, and drives back after each hit.
  - `raidShells` 20: it refuels before a raid.
  - `contestedChanges` 3: it leaves an enemy base that changed hands 3 times
    in 5 minutes. `enemyClaimTiles` 30: a base or a healthy pillbox that an
    enemy tank is nearer to costs more. A weak or dead one does not.
  - Drill `base-under-fire` (start with 12 or 20 armour and 2 shells): never
    20 shells before, now after 23 and 19 seconds. With 35 armour and no
    shells: 17 seconds before, now 15.
  - Duels against the version without these rules, 32 games each, seeds 3001:

    | Rules | Pillboxes held | Covered bases held | Bases held | Deaths |
    |---|---|---|---|---|
    | Refuelling only | +0.19 ± 0.29 | +0.16 ± 0.23 | +0.10 ± 0.37 | 160/168 |
    | Contest only | +0.10 ± 0.27 | +0.06 ± 0.20 | -0.02 ± 0.35 | 153/158 |
    | All | +0.29 ± 0.30 | +0.26 ± 0.22 | -0.16 ± 0.40 | 155/162 |

  - Open: the shelter walls were still rare, although one neutral pillbox
    covered each of the user's full bases.
- **A gap in the wall ring at pillbox 9.** Walls ring the lake round
  pillbox 9, so the builder can reach few wall sites. A rule that shot up to
  2 or 4 gaps in the ring made takes worse on each pillbox alone: 45 or 46
  takes of 64 against 50, and pillbox 9 fell from 4 of 4 to at most 1 of 4.
  Alone, the brain already takes pillbox 9 without gaps: its builder lays
  road over the lake from the north. The rule is not kept.

- **Blockers given away.** In 70 recorded duel sets, the brain placed 2,339
  blocker pillboxes. It picked 1,407 up again and kept 874 to the end. The
  enemy took 56 (2.4%), and only 17 of those within 60 s of the placement.
  So the enemy brain seldom steals blockers, and a rule to be careful with
  blockers near an enemy has little to gain against it. A person may steal
  them more often.

- **Refuel for a pillbox instead of a revisit.** The brain skips live
  pillboxes while the tank has fewer than 20 shells or less than 35 armour,
  so it fell through to a visit of old places. With `refuelForPills` 1 the
  tank refuels instead, when a safe base can refuel it. In 8 duels with the
  decision log, the rule replaced every revisit of the robot that had it.
  At those decisions the tank usually sat on drained bases with about 9
  shells: with 2 players a base gains a shell each 500 ticks. In 32 duels
  of 30 minutes against the brain without it: +0.03 ± 0.21 pillboxes and
  +0.03 ± 0.43 bases held over the game, 426 deaths against 420. The
  revisits cost little, so the rule stays off.

- **Hardliner takes on each pillbox alone.** With walls switched off, the
  tank took 7.3 hits a take (median 106 s), against 2.9 hits (122 s) with
  walls. In each pass it stops at 7 tiles, takes about 1.3 hits while it
  fires and 1.9 after its last shot, and its exit starts from zero speed.
  None of these changed the hits: a turn out at 30° or 90° instead of 60°,
  an exit at the first hit (6.8 hits, 111 s), an exit when a shell in flight
  will hit (7.0, 121 s), fire from 6.5 tiles (7.6), and a second pass at 15
  armour (7.3).

  Two new parameters, both off: `hardlinerFirst` makes the first sortie on
  an undamaged neutral pillbox go without walls while no enemy tank is
  within 25 tiles, and `coolWalls` has the builder build the walls for the
  next sortie while the pillbox cools (floor `coolWallArmour`). Together they
  took 129 s and 5.8 hits a take against 122 s and 2.9 hits, because most
  first passes end when the hits push the tank out of reach, so the walls
  while cooling started in only 9 of about 50 takes.

- **Three learned models, all off by default.** Tuning builds write
  training logs (`XBDANGERLOG`, `XBMOTIONLOG`, `XBFLIGHTLOG`; see the
  simulator README), and three tools fit small models from them.
  - **The chance of a pillbox hit** (`PillHitModel`, `train-danger.py`).
    Fitted on 120 games of 30 minutes alone on Everard Island, without the
    ticks of attacks: on 24 held-out games its log-likelihood of the hits is
    −0.01359 per tick, against −0.01458 for `hitChance(atDistance:)`. From 5
    to 8 tiles, 1 shell in 5 hits, not 1 in 10, and forest that does not
    hide the tank halves the chance. Most hits at 7 to 8 tiles come during
    attacks on hot pillboxes, which paths leave out. With the speed and the
    direction of the tank, the fit is −0.01323: a tank that moves across the
    line of fire is hit much less. In the expected cost of hits on paths
    (`hitCostPaths` 1, `learnedHits` 1), against the brain before, alone for
    30 minutes in 96 paired games on each of two seed sets:

    | Version | Seeds | Pillbox captures | Deaths | Hits |
    |---|---|---|---|---|
    | Learned chance | 101–148 | +0.69 ± 0.24 | +0.18 ± 0.16 | +2.97 ± 2.20 |
    | Learned chance | 201–248 | +0.35 ± 0.25 | +0.04 ± 0.13 | +4.34 ± 1.68 |
    | Hand curve (`hitCostPaths` 1) | 101–148 | +0.28 ± 0.26 | +0.19 ± 0.14 | +2.47 ± 2.10 |
    | Hand curve (`hitCostPaths` 1) | 201–248 | −0.09 ± 0.32 | +0.17 ± 0.14 | +1.45 ± 1.95 |
    | Learned fall of the danger (`learnedHits` 2) | 101–148 | +0.11 ± 0.27 | −0.06 ± 0.13 | +1.44 ± 2.20 |

    In duels with varied starts it did no harm: 256 tournament duels of 10
    minutes gave +0.02 ± 0.03 pillboxes and −0.13 ± 0.19 bases held over the
    game (568 deaths against 607), and 128 duels of 30 minutes +0.19 ± 0.14
    pillboxes and −0.19 ± 0.33 bases (728 deaths against 797). It is off
    until the user decides.
  - **Where an enemy tank goes** (`MotionModel`, `train-motion.py`). In the
    motion logs of 96 duels, the arc of the aim (speed and turn rate kept)
    predicts the place of an enemy worse than a straight line at every
    horizon. Within a tank radius after 0.4, 0.6 and 0.8 seconds in fights:
    arc 73.5%, 48.9% and 36.4%; line 74.9%, 50.2% and 37.5%; line with 0.9 of
    the velocity 77.3%, 53.1% and 39.2%; learned offsets on the line 79.7%,
    54.4% and 36.9%. In 256 arena fights none of it changed the hits per
    shell (about 0.62): the learned lead (`learnedLead` 1) scored 0.504 ±
    0.010, the line 0.474 ± 0.010, and the line with 0.9 of the velocity
    0.490 ± 0.011. Better predictions of the place do not give more hits in
    the arena, so the aim stays.
  - **A fight or a retreat** (`train-flight.py`). With
    `XBFLIGHTEXPLORE` 0.3, 512 tournament duels of 10 minutes swapped 30% of
    11,687 choices at random for 3 seconds. Value: the chance that the enemy
    tank dies within 10 seconds minus the chance that the tank dies.

    | Advice of the rules | Followed | Choices | Own death | Enemy death | Value |
    |---|---|---|---|---|---|
    | Retreat | retreat | 3551 | 0.402 ± 0.008 | 0.101 ± 0.005 | −0.301 ± 0.010 |
    | Retreat | fight | 1454 | 0.402 ± 0.013 | 0.122 ± 0.009 | −0.281 ± 0.015 |
    | Fight | fight | 4643 | 0.211 ± 0.006 | 0.478 ± 0.007 | +0.267 ± 0.010 |
    | Fight | retreat | 2039 | 0.176 ± 0.008 | 0.326 ± 0.010 | +0.150 ± 0.014 |

    A retreat from a hunter does not save the tank within 10 or 20 seconds,
    and the fights of the rules are right. On held-out games, by inverse
    propensity, a fight for every choice gives +0.027 ± 0.019 against the
    rules, and the policy of a logistic model of both deaths +0.013 ± 0.016,
    so the model does not beat the rules. The errors treat the choices of one
    game as independent. The duels do not measure what a retreat gives later,
    such as a refuel.

- **A search for the weights of the target choices.** Nine weights of the
  choice of bases, pillboxes and refuel bases are now take parameters with
  their old values. `tune-targets.py` searched them for 10 generations of 8
  candidates, each in 48 duels of 30 minutes against the normal build, with
  a fitness of 2 × pillboxes plus bases held over the game. The mean moved to
  11 tiles (from 40) for each pillbox that covers a base, 0 (from 0.5) for
  each armour point of a base, 0 (from 30) for an unfinished pillbox, 3.5
  (from 2) for each armour point of a pillbox, 52 (from 40) for each pillbox
  that covers a pillbox, 1.6 (from 1) for the path, and about 19 ticks (from
  40) for each missing shell or armour point at a refuel base
  (`build/bench/target-search/mean.json`). In generations 6 to 10 the mean
  led by +0.1 to +0.4 pillboxes and +0.2 to +0.7 bases, but in 256 duels on
  new seeds it was level: −0.11 ± 0.10 pillboxes and +0.26 ± 0.24 bases held
  over the game. The weights stay as they were.

- **Deaths of the pillbox-first version, and safe bases.** In 4 traced
  duels of the pillbox-first version, 27 of 36 deaths came from the enemy
  tank: 12 on the way to refuel, 6 in fights and 5 on a base. Pillboxes 5,
  no hit seen 4. The version lost only 4 pillboxes, but it held 1 or 2 from
  minute 10 on: the ratio allows few pillboxes to a player with about 4
  bases. With `safeBaseBonus`, a tank that needs a safe refuel while an
  enemy tank is within 25 tiles counts a defended base as nearer. In 32
  duels of 30 minutes each:

  | Version | Against | Deaths, A against B | Pillboxes held over the game | Bases held over the game |
  |---|---|---|---|---|
  | 15 tiles | current | 437 against 399 | +0.01 ± 0.21 | −0.09 ± 0.42 |
  | 30 tiles | current | 446 against 391 | −0.03 ± 0.21 | −0.08 ± 0.42 |
  | Pillbox-first, 30 tiles | pillbox-first | 343 against 351 | +0.05 ± 0.25 | +0.05 ± 0.16 |

  The rule stays off.

- **Decision log.** With `XBDECISIONS=1` the brain records each new goal,
  and the simulator writes it to `events.jsonl` as a `decision` event
  (`BaseCollectorBrain+Decisions.swift`, `DecisionLog.swift`). A record
  holds the goal, the rule of the scan that chose it, the other goals with
  the costs of the brain's first ranking (bases as in `pickTargetBase`,
  pillboxes before the search for a way to shoot, refuel bases as in
  `rankedRefuelBases`, enemy tanks with their estimated armour), and the
  situation: stocks, carried pillboxes, tank tile, builder, minute, bases
  and pillboxes of each side, the nearest enemy tank, and whether it hunts
  the tank. In 32 duels of 30 minutes the trace hashes with and without the
  log were the same. A game has about 170 decisions. The costs of target
  bases are now methods (`baseTargetCost`, `hostileTargetCost`), with the
  same play.

- **What the brain chooses.** `Simulator/decisions.py` reads the records.
  In 48 distinct games of 30 minutes (8059 decisions):

  | Minutes | Neutral base | Enemy base | Pillbox | Refuel | Fight | Explore | Other |
  |---|---|---|---|---|---|---|---|
  | 0–3 | 44% | 8% | 5% | 18% | 8% | 15% | 2% |
  | 3–10 | 3% | 28% | 7% | 19% | 13% | 21% | 9% |
  | 10–20 | 0% | 19% | 8% | 22% | 9% | 28% | 14% |
  | 20–30 | 0% | 18% | 7% | 14% | 7% | 40% | 13% |

  Visits to old places (`revisit`) are 25% of all decisions. At those
  decisions the tank has a median of 10 shells and 40 armour, it is never
  ready to attack a pillbox, and the player holds a median of 8 bases. So
  a tank that lacks shells for a pillbox drives around instead of
  refuelling. Of 1439 decisions with an open enemy base and a live
  pillbox to choose from while ready for pillboxes, the brain chose the
  enemy base 42% of the time and the pillbox 9%. In 555 of them the
  pillbox cost less in the first ranking, and the brain still chose the
  enemy base 169 times and the pillbox 69 times: a target base comes
  before a live pillbox in the scan whatever the costs.

- **Branch trials.** A game replays exactly: three runs of one seed gave
  the same trace hash, and in 80 of 80 decision points the replay of the
  robot's own goal repeated the play of the recorded game. So
  `Simulator/branch.py` replays a recorded game to a decision and makes the
  robot take another goal there (`XBFORCEGOAL=tick:kind:target`, kept from
  the opponent). The score of a branch is pillbox takes minus losses, plus
  the armour shot off pillboxes divided by 15, minus 0.5 for each death. A
  branch of 2 minutes from minutes 3 to 10 takes 10 to 24 seconds on a busy machine, mostly
  the replay. On 18 cores, 63 branches took 67 seconds. Forcing the
  robot's own goal again (a new path plan alone) changed no score in 20
  points. In the first trial the brain dropped 19 of 32 forced goals
  within 5 seconds (a retreat, an escape, or a pillbox attack without the
  stocks for it), so other goals now have to be ones that the brain could
  take, and count only when the robot keeps them for 5 seconds. In 60
  points between minutes 3 and 10 of 48 games:

  | Window | Points with a kept other goal | Other goal scores higher | Pillbox instead of enemy base (12 points) |
  |---|---|---|---|
  | 2 minutes | 39 | 17 | +0.57 ± 0.17 score, −0.75 ± 0.25 bases |
  | 4 minutes | 39 | 20 | +0.46 ± 0.35 score, −0.25 ± 0.33 bases |

  A refuel instead of an enemy base was level (+0.06 and −0.10 over 23
  points). The best branch differs from the brain's choice in about half
  of the points. Where the brain raids an enemy base and could attack a
  pillbox, the pillbox wins more pillbox armour and costs bases in the
  short term, the trade-off that the pillbox-first duels showed.

- **Samhain's focus rule.** With `focusTiles` above 0, a player who leads
  in bases and trails in pillboxes counts a raid on an enemy base as that
  many tiles nearer than a neutral base, and a player who leads in
  pillboxes and trails in bases counts a pillbox as that many tiles nearer
  than an enemy base (`BaseCollectorBrain+Focus.swift`). The focus holds in
  about 17% of decisions, but with 20 tiles it changed the goal only 92
  times in 64 games (50 raids, 42 pillboxes). In 32 duels of 30 minutes
  against the brain without it: deaths 441 against 402, +0.05 ± 0.21
  pillboxes and −0.14 ± 0.45 bases held over the game. The rule stays off.

- **Pillboxes first, mines at enemy bases and a stock of trees.** Four new
  parameters, all off by default (`BaseCollectorBrain+PillsFirst.swift`):
  `pillsFirst` takes a live pillbox before an enemy base, and a tank without
  the stocks for a pillbox refuels for it instead of a raid. With
  `mineEnemyBases`, the builder lays that many mines next to each enemy base
  that the tank passes and does not raid. `greedyTrees` gets trees next to
  the tank on the way up to a full stock, and `pillTreeStock` makes a trip
  for trees before an attack on a live pillbox when the tank has fewer. In
  32 duels of 30 minutes each against the brain without them (tuning build,
  `refuelForPills` 1 with pillboxes first):

  | Version | Deaths, A against B | Pillboxes held over the game | Bases held over the game | Bases lost a game, A against B |
  |---|---|---|---|---|
  | All four (3 mines, 24 trees) | 437 against 291 | −0.30 ± 0.26 | −2.91 ± 0.34 | 7.05 against 5.14 |
  | Pillboxes first and the refuel | 436 against 287 | −0.46 ± 0.27 | −2.73 ± 0.36 | 6.73 against 4.95 |
  | Trees (full stock, 24 before a pillbox) | 431 against 465 | −0.10 ± 0.19 | +0.19 ± 0.43 | 19.03 against 19.06 |
  | Mines (3 a base) | 418 against 450 | +0.10 ± 0.20 | +0.09 ± 0.45 | 18.77 against 18.77 |

  Pillboxes first did not take more pillboxes: 145 takes from 892 attacks
  on live pillboxes, against 158 from 859. Its tank died 118 times while it
  refuelled, against 9: without raids the enemy keeps its bases and its
  supply, and the tank waits on drained bases (1 shell each 500 ticks with
  2 players) where the enemy tank finds it. Both sides died about 190 times
  on the way to refuel. So the raids are the supply war, and in these
  duels the shells for pillboxes come from the bases that the raids win.
  The builder laid 193 mines in 64 games and made 55 trips for trees before
  pillboxes in 32: both were level. All four stay off.

- **Raids kept, with pillboxes, trees and drained bases.** Four more
  parameters, all off by default. `homePillTiles` takes a live pillbox
  within that many tiles of a friendly base before a raid.
  `leaveDrainedBases` makes a tank on a base without stock drive to a base
  that can give, and wait only when no base can. `treeDetourTiles` sends the
  trip for trees before a pillbox (`pillTreeStock`) only to safe forest
  that adds at most that many tiles to the drive, and then the attack goes
  on. `forestBaseTiles` counts a refuel base with safe forest within 5
  tiles as that many tiles nearer while the tank lacks trees. The first
  version of `leaveDrainedBases` drove off a drained base and turned back
  to it at once, thousands of times a game, because `betterBase` still
  ranked the drained base first. Now `betterBase` also skips bases that
  cannot give. In 32 duels of 30 minutes each against the brain without
  them:

  | Version | Deaths, A against B | Pillboxes held over the game | Bases held over the game |
  |---|---|---|---|
  | `homePillTiles` 10 | 469 against 325 | −0.18 ± 0.19 | −1.79 ± 0.31 |
  | `leaveDrainedBases` (fixed) | 413 against 433 | +0.08 ± 0.21 | +0.01 ± 0.44 |
  | Raids kept: leave, trees on the way (24, 6 tiles), forest bases (5), full stock, 3 mines a base | 444 against 421 | +0.01 ± 0.20 | +0.09 ± 0.43 |

  A pillbox before a raid lost bases again, also when the pillbox is near
  home. The other rules were level. The trip for trees on the way started
  only once in 64 games: most pillbox attacks start from other rules
  (siege, ratio, guard), which do not use `startLivePillAttack`, and with a
  full stock on the way the tank seldom has fewer than 24 trees. All stay
  off.

- **Deforestation in lulls, deny mines and the tree check before every
  pillbox attack are on by default** (`deforestTiles` 10, `denyMines` 20,
  `deforestLulls` 1, `treesBeforeAllPills` 1), by the choice of the user.
  Their duels were level. The pool opponents keep all four at 0. 54 of 59
  scenario runs pass, against 56 with the four rules off: seed 2 of
  everard-duel fails with 6 deaths against a limit of 5, and seed 2 of
  everard-duel-50 with 17 against 15. Both versions lose pill-behind-forest,
  pill-pair-defended and pill-pair-spike. To turn the rules off in a tuning
  build, use `{"treesBeforeAllPills":0,"deforestTiles":0,"denyMines":0,"deforestLulls":0}`.

- **Deforestation and deny mines only in lulls.** With `deforestLulls`,
  the builder cuts the forest of the enemy and lays deny mines only while
  the tank waits anyway, at less than 1 tile a second: on a refuel, while a
  pillbox cools, while it angers a pillbox, builds a boat or stands to
  defend. On a refuel the trip must also fit in the time that the refuel
  still needs (5 armour a second, then a shell each 8 steps), with a margin
  of 1 second. In the first version the rule never acted, because tree
  work needs `collectsTrees`, which holds only while the tank drives. With
  the rule, `collectsTrees` no longer gates this work. Off by default.

  In 64 duels of 60 minutes against the brain without the rule (with
  `deforestTiles` 10 and `denyMines` 20): +0.11 ± 0.30 pillboxes and
  +0.07 ± 0.38 bases held over the game, 752 deaths against 782, and
  1.69 builders lost a game against 1.66. In the 32 games in which our
  tank was robot A, the builder cut 75 forest tiles (34 while defending, 29
  on refuels) and laid 19 mines, about 3 a game. The waits for the builder
  after tree work stayed at 19.6 seconds a game, against 18.7 for the
  opponent. The tank seldom waits near the forest of the enemy, so the rule
  costs nothing and does little on Everard Island. It stays off.

- **Deforestation of the forest that enemies use, and mines that deny
  them.** Every 250 steps the brain compares the forest on its map with the
  last scan. Forest that became grass, and that its own builder did not
  work on, counts as an enemy harvest (shells that destroy forest count
  too). With `deforestTiles`, the builder now also cuts forest within half
  that many tiles of an enemy harvest of the last 5 minutes, before the
  forest near hostile bases. With `denyMines`, the builder lays up to that
  many mines in a game on the grass of its cuts near hostile bases and on
  rubble within 2.5 tiles of hostile pillboxes. An enemy builder that
  builds on a mine dies, and it does not see the mines of other players. A
  builder that cuts mined forest does not die. The brain saw enemy
  builders only about 30 times a game, so it does not watch them for
  harvests. Both rules are off by default.

  64 duels of 60 minutes against the brain without the rules (the counts
  are from the 32 games in which our tank was robot A, against the
  opponent):

  | Version | Our deaths, against theirs | Pillboxes held | Bases held | Builders lost a game |
  |---|---|---|---|---|
  | Cuts within 10 tiles | 859 against 740 | −0.69 ± 0.40 | −0.61 ± 0.48 | 1.38 against 0.86 |
  | Cuts and 20 mines | 838 against 722 | −0.40 ± 0.39 | −0.49 ± 0.46 | 1.44 against 1.02 |

  The builder cut about 64 forest tiles a game and laid about 8 mines. The
  tank waited about 108 seconds a game for its builder after tree work,
  against 17 to 18 for the opponent. The enemy's tree shortages (895 and
  860 in 32 games, against 899 and 822 for our tank) and its repairs did
  not change. So in these games the cuts cost time and builders, and the
  enemy did not lack trees. The rules stay off.

- **The timed harvest is on by default** (`aheadTreeReach` 5). It cut
  the waits right after a harvest from 3.4 to 1.4 seconds a game, and its
  duels were level. Seed 101 now plays a different game, which passes. 53
  of 58 scenario runs pass, against 51 with the rule off. Both lose the
  same four pillbox drills (pill-behind-forest, pill-pair-defended,
  pill-pair-spike, pill-weak-dead). To turn it off in a tuning build, use
  `{"aheadTreeReach":0}`.

- **A timed harvest that keeps the builder on its leash, and
  deforestation near enemy bases.** In the first timed harvest, 40 to 50%
  of the harvests with less than 1.3 seconds to spare came before a wait.
  The tank waits as soon as its builder is more than `builderLeash` tiles
  away, at any moment, but the check asked only whether the builder caught
  up at the end. Now the brain moves the tank along its path at top speed
  and the builder at its walk speed, through its start (0.2 s) and its
  work, and takes a forest only when the gap stays within 3.5 tiles until
  the work ends. With `deforestTiles`, the builder cuts forest within that
  many tiles of a hostile base when the tank passes, whatever trees the
  tank has (the tank drops the trees above 40), lone tiles and edges
  first. Both are off by default.

  On Everard Island, the bases at (86, 110) and (174, 122) have 122 and
  50 forest tiles within 8 tiles. The other bases have at most 1. Each
  tank holds those two bases about half the time, but pillboxes cover them
  (pillboxes 7 and 8 at 2 tiles, pillbox 3 at 7 tiles), so in 128 games
  the tanks refuelled there only once.

  64 duels of 30 minutes against the brain without the rules. The harvests
  and waits are from the 32 games in which our tank was robot A, against
  the opponent:

  | Version | Pillboxes held | Bases held | Harvests a game | Waits after tree work |
  |---|---|---|---|---|
  | Timed, 5 tiles | −0.01 ± 0.17 | −0.15 ± 0.44 | 14.2 against 17.1 | 8.8 s against 11.2 s |
  | Timed, 8 tiles | −0.05 ± 0.19 | −0.05 ± 0.47 | 17.0 against 13.7 | 11.0 s against 10.7 s |
  | Timed, 5 tiles, both base rules | +0.05 ± 0.19 | +0.47 ± 0.45 | 13.2 against 16.5 | 9.0 s against 12.2 s |
  | Deforestation, 10 tiles | −0.18 ± 0.18 | −0.44 ± 0.50 | — | 23.7 s against 11.0 s |
  | Deforestation, timed 5 tiles, both base rules | −0.10 ± 0.17 | −0.01 ± 0.45 | — | 26.6 s against 13.4 s |

  The 5-tile timing cut the waits right after a harvest from 3.4 to 1.4
  seconds a game, but the tank made fewer harvests. The builder cut about
  9 forest tiles a game near enemy bases, mostly at (174, 122) and
  (139, 125). That doubled the waits for the builder, and the tree
  shortages of the enemy did not clearly rise. All versions are within the
  noise, and deforestation leans to a loss. The rules stay off.

- **A timed harvest on the way, trees on bases and care of forest.**
  With `aheadTreeReach`, the builder chooses its forest on the way by
  time. For each forest within that many tiles, it adds its walk there by
  the terrain, 0.4 seconds of work and its walk on to one of the next 12
  tiles of the path, and compares that with the drive of the tank to the
  same tile at top speed. A forest qualifies when the builder is at most
  `builderLeash` tiles of walk late, so on road it leaves the trees. With
  `baseTreeFill`, the builder gets trees up to 40 while the tank waits on a
  friendly base. With `baseForestTiles`, it cuts forest within that many
  tiles of a friendly base only where at least 5 of the 8 neighbours are
  forest, because the engine grows a tree (about every 5 seconds with 2
  players) on the grass with the most forest neighbours. Near hostile bases
  it cuts lone tiles and edges first. All are off by default.

  On Everard Island no refuel base has forest within the reach of the
  builder: in 3 games the tank refuelled for about 20% of the game, mostly
  with fewer than 32 trees, and the nearest forest was always more than 10
  tiles away. So the base rules act almost never in these duels (0 to 12
  base harvests in 32 games).

  64 duels of 30 minutes against the brain without the rules:

  | Version | Our deaths, against theirs | Pillboxes held | Bases held |
  |---|---|---|---|
  | Timed, 5 tiles | 419 against 395 | −0.07 ± 0.18 | −0.17 ± 0.43 |
  | Timed, 8 tiles | 439 against 404 | +0.07 ± 0.17 | +0.09 ± 0.41 |
  | Timed, 5 tiles, both base rules | 388 against 402 | +0.03 ± 0.18 | +0.19 ± 0.43 |

  In the 32 games where our tank was robot A, the timed harvest made about
  as many harvests (547 to 633 against 527 to 555), and the tank died with
  more trees (11.7 to 13.4 against 9.8 to 11.4) and had 15 to 25% fewer
  tree shortages. But the waits for the builder after tree work went up,
  from 10 to 12 seconds a game to 13 to 15. The time model assumes that
  the tank keeps its path at top speed, and the slack of a leash may be
  too large. All versions are level. The rules stay off.

- **When a trip for trees pays: branch trials.** `Simulator/tree-branch.py`
  replays recorded games to decisions at which a short trip for trees is
  possible (`treeStock` in the options of the decision record: the tank
  is ready, and a path of cost 30 or less leads to safe forest within 10
  tiles). From each one it plays the robot's own goal and a forced trip
  for 32 trees (`XBFORCEGOAL=<tick>:trees:32`), and scores both by the
  pillboxes and bases held, against the opponent, over the next 5 and 10
  minutes. The trip lasted a median of 9 seconds. The brain also logs each
  wait for its builder with the last job of the builder, without a change
  in play.

  In 271 points from 300 games, the trip minus the own goal over 10
  minutes was +0.05 ± 0.04 pillboxes and −0.08 ± 0.08 bases. By the goal
  that the trip replaced:

  | Own goal | Points | Pillboxes | Bases |
  |---|---|---|---|
  | Enemy base | 137 | +0.05 ± 0.06 | −0.00 ± 0.11 |
  | Explore | 59 | +0.01 ± 0.11 | −0.05 ± 0.17 |
  | Landing work | 26 | −0.22 ± 0.12 | −0.16 ± 0.27 |
  | Pillbox | 22 | +0.24 ± 0.16 | +0.10 ± 0.19 |
  | Neutral base | 12 | +0.29 ± 0.17 | −0.93 ± 0.34 |

  The trees of the tank, its shells, the minute and the cost of the trip
  did not change the result beyond the noise. One split looked good: with
  an enemy tank within 25 tiles, +0.30 ± 0.11 pillboxes and +0.42 ± 0.19
  bases in 26 points, with fewer deaths. It was one of about 30 splits, so
  400 new games tested it alone: in 55 points it gave −0.13 ± 0.07
  pillboxes and −0.31 ± 0.20 bases. It was chance.

  So in these duels a short trip for trees is level in almost every
  situation. It costs bases when it replaces a neutral base, and pillboxes
  when it replaces landing work. No situation was found in which it pays.

  In 100 recorded games, the builder got trees on the way 32 times a
  game, and the tank waited for it after 17 of them, about 11 seconds a
  game (other builder work: about 9 seconds). The tank drove on road for
  56% of its moving time, on grass 32%, in forest 4% and on slow ground
  8%. The builder walks at road speed on grass and road, so it gains on
  the tank only off road.

- **Tree shortages, and a tree stock.** The brain now logs each spell
  in which too few trees stop a job (`hasTrees`), without a change in
  play. In 32 duels from seed 201 (paths past forest on against off), the
  spells per game were: a road 2.5 against 3.6, the walls of a pillbox
  attack 1.1 against 1.2, a carried pillbox near a base 0.25 against
  0.39, repairs 0.38 against 0.14, pillboxes near an enemy tank or before
  a death 0.11 against 0.28. About 1 pillbox attack in 7 went without
  walls for lack of trees.

  `treeStock` keeps a stock of trees before the tank knows what they are
  for: the builder gets trees on the way up to the stock, and with
  `treeStockTiles` the tank makes short trips to safe forest when it has
  nothing more urgent, shells, half its armour, and no enemy tank within
  15 tiles. The first version stopped next to forest and rolled into the
  range of a pillbox, which ended each trip at once. Now the forest, the
  path and the tiles near the tank must be out of pillbox range. In 32
  duels of 30 minutes each against the brain without it:

  | Version | Stock trips | Tree spells, A against B | Wall spells | Deaths | Pillboxes held over the game | Bases held over the game |
  |---|---|---|---|---|---|---|
  | Stock 32, trips of 6 tiles | 24 | 346 against 385 | 71 against 85 | 396 against 369 | +0.04 ± 0.18 | +0.01 ± 0.46 |
  | Stock 40, trips of 6 tiles | 27 | 322 against 349 | 72 against 72 | 417 against 388 | +0.01 ± 0.19 | −0.06 ± 0.47 |
  | Stock 32, trips of 10 tiles | 45 | 289 against 356 | 61 against 83 | 404 against 364 | +0.02 ± 0.19 | +0.02 ± 0.47 |
  | Stock 40, without trips | 0 | 342 against 366 | 76 against 74 | 411 against 399 | +0.00 ± 0.18 | −0.08 ± 0.47 |

  The stock with trips of 10 tiles cut the tree spells by a fifth and the
  attacks without walls by a quarter, but the results stayed level, with
  a few more deaths. Trees are not what limits these duels. The stock
  stays off.

- **Tree rules against the pool, and paths past forest in duels.** With
  `Simulator/pool.sh` (32 duels against each of the six opponents), the
  tree trips were level. The table gives the change in pillboxes held over
  the game against the build without the rules, against the same
  opponent. Each change has a noise of about ±0.27.

  | Opponent | Trees from the nearest forest | Trees on the way |
  |---|---|---|
  | standard | +0.03 | −0.10 |
  | pillfirst | +0.26 | −0.02 |
  | raider | +0.04 | −0.13 |
  | fortifier | +0.06 | −0.14 |
  | thief | +0.03 | −0.03 |
  | hunter | −0.06 | −0.10 |
  | Mean | +0.06 ± 0.11 | −0.09 ± 0.11 |

  Bases held over the game changed by +0.08 and +0.03 a game. So other
  opponents do not show a gain that self-play hides.

  `pastTreesWithOpponents` lets `routesPastTrees` act in games with
  opponents: while the tank has fewer trees than it wants, paths near
  forest cost less, and the builder gets trees on the way. In 32 duels of
  30 minutes each against the brain without it:

  | Version | Deaths, A against B | Pillboxes held over the game | Defended bases | Bases held over the game |
  |---|---|---|---|---|
  | Paths past forest | 370 against 445 | +0.20 ± 0.18 | +0.19 ± 0.12 | +0.06 ± 0.45 |
  | Paths past forest, stock of 40 | 383 against 435 | +0.13 ± 0.17 | +0.08 ± 0.12 | −0.01 ± 0.46 |

  The lead did not hold on new seeds. In 32 more duels from seed 201,
  paths past forest gave −0.04 ± 0.19 pillboxes and −0.61 ± 0.44 bases
  held over the game, with 428 deaths against 449. Against the pool, the
  change in pillboxes held over the game against the run without the rule
  was +0.20 (standard), +0.17 (pillfirst), +0.19 (raider), −0.29
  (fortifier), −0.17 (thief) and +0.37 (hunter): a mean of +0.08 ± 0.11.
  Bases held changed by +0.02 a game. The tank died less often against
  five of the six opponents, for example 362 deaths against 428 when the
  opponent is hunter. So the rule is level on pillboxes and bases, and it
  costs fewer deaths. It is now on by default (`pastTreesWithOpponents`
  1), for play tests against people.

- **Trees before every pillbox attack, and forest near refuel bases.**
  `treesBeforeAllPills` puts every new attack on a live pillbox that the
  scan chooses through the tree check, when the tank has fewer than
  `pillTreeStock` trees. With `treeDetourTiles` the trip goes to forest on
  the way, else to the nearest safe forest toward the pillbox. After the
  trip the attack goes on. Two faults kept the earlier rules from acting.
  First, the trip on the way rejected each forest because forest tiles are
  slow, so the path cost was always above the limit. Now the limit is
  `treeTripMaxCost`. Second, `forestBaseTiles` looked for forest within 5
  tiles with a builder walk from the base tile, and found none at any held
  base. Now it looks within `builderReach`. So the forest-base row of the
  entry above measured the rules without it. In 32 duels of 30 minutes each
  against the brain without them (stock 24, detour 6 tiles):

  | Version | Trips | Deaths, A against B | Pillboxes held over the game | Bases held over the game |
  |---|---|---|---|---|
  | Trees on the way | 66 | 435 against 430 | −0.10 ± 0.18 | +0.04 ± 0.46 |
  | Trees from the nearest forest | 188 | 419 against 411 | +0.03 ± 0.18 | +0.21 ± 0.43 |
  | On the way, forest bases 5 tiles nearer | — | 442 against 434 | −0.18 ± 0.18 | −0.00 ± 0.46 |
  | On the way, forest bases 15 tiles nearer | — | 422 against 423 | −0.14 ± 0.18 | −0.03 ± 0.47 |

  All were level. A trip for trees is about one trip in 2 games on the
  way, or 3 a game to the nearest forest, so trees do not decide these
  duels. All stay off.

- **Shells between refuels, and pillboxes first in duels.** In 4 traced
  duels the tank left each base with a median of 39 shells and reached the
  next one about 70 seconds later with 6. Of the shells: 20% were lost at
  deaths, 18% went to fights, 16% to pillbox attacks, 13% to walls on the
  way to bases, 10% to enemy bases and 9% to enemy walls near friendly
  pillboxes. While it had 20 shells and 30 armour, the tank attacked
  pillboxes 19% of the time; it chose an enemy base 119 times and a
  pillbox 55 times. From now on duels are judged first by pillboxes held
  over the game. With the base-to-pillbox ratio on in duels, against the
  build without it (32 duels of 30 minutes):

  | Version | Deaths, A against B | Pillboxes held over the game | Bases held over the game | First pillbox |
  |---|---|---|---|---|
  | 3 bases, then 2 pillboxes a base | 471 against 290 | −0.41 ± 0.21 | −3.34 ± 0.23 | 4.1 min |
  | 2 bases, then 2 pillboxes a base | 490 against 294 | −0.21 ± 0.21 | −4.23 ± 0.24 | 4.3 min |
  | 3 bases, then 3 pillboxes a base | 472 against 290 | −0.42 ± 0.22 | −3.39 ± 0.23 | 4.1 min |

  The tank takes its first pillbox at 4 minutes and takes more of them,
  but it dies far more often and holds fewer: the enemy, with more bases,
  takes them back. The ratio stays off in duels.

- **Refuel stops at drained bases.** Traces of 8 duels of 30 minutes
  showed refuel trips and stops as 40% of minutes 5 to 10: a trip every 70
  seconds, with a median gain of 5 shells and 0 armour. Of 85 stops, 20
  were at bases with fewer than 10 shells, while the player held full
  bases. A missing shell counted 15 ticks, less than a tile of driving, so
  a near drained base beat a full base about 20 tiles farther. With 40
  ticks for each missing shell and armour point:

  | | Stops before 15 min (4 traced duels) | Median shells a stop | Stops at drained bases | Ready for a pillbox, minutes 5 to 15 |
  |---|---|---|---|---|
  | 15 and 20 ticks | 44 | 10 | 11 | 32% |
  | 40 ticks | 43 | 19 | 5 | 33% |

  In 32 duels of 30 minutes it was level (−0.19 ± 0.42 bases held over the
  game, first pillbox at 10.7 against 11.7 minutes), and in 16 replays alone
  too (9.81 against 9.69 captures). Without the 20-tile reserve on defended
  bases, the duels were level too, and the stops did not change. The
  40-tick weights are on. The tank is still ready for a pillbox only a
  third of the time, so the stops are not what keeps it short.

- **Shells for pillboxes in duels.** Two rules keep shells for pillbox
  attacks when an enemy is in the game: `duelWallShells` shoots walls on
  the path only with 25 shells, and `fightMinShells` starts a fight that
  the tank need not take only with more than 25 shells. In 32 duels of 30
  minutes against the build without them:

  | Rule | Deaths, A against B | Bases held over the game | Pillboxes held over the game | First pillbox |
  |---|---|---|---|---|
  | Walls at 25 shells | 472 against 424 | −0.07 ± 0.43 | −0.12 ± 0.20 | 14.4 min |
  | Fights at 25 shells | 468 against 375 | −0.11 ± 0.46 | −0.12 ± 0.18 | 11.8 min |
  | Both | 508 against 384 | −0.05 ± 0.46 | +0.03 ± 0.19 | 12.5 min |

  Each rule costs deaths: a tank that does not fight is shot, and a tank
  that drives round walls is longer in the open. Both stay off.

- **Hold a core of bases, then raid.** With `holdCore`, a player who holds
  that many bases with `corePills` of its pillboxes each keeps to their
  area once an enemy is in the game: it takes neutral bases within 20 tiles
  of them and shoots down enemy bases within 30 tiles that no enemy
  pillbox covers. In 32 duels of 30 minutes against the build without it:

  | Core | Raids | Bases held over the game | Pillboxes held over the game |
  |---|---|---|---|
  | 2 bases, 2 pillboxes each | 31 | −0.01 ± 0.44 | +0.02 ± 0.20 |
  | 3 bases, 2 pillboxes each | 1 | −0.00 ± 0.44 | −0.00 ± 0.19 |
  | 2 bases, 1 pillbox each | 181 | −0.04 ± 0.44 | +0.02 ± 0.20 |
  | 1 base, 1 pillbox | 284 | −0.94 ± 0.47 | −0.17 ± 0.21 |

  The robots end these duels with about 2.7 pillboxes, so a core of
  defended bases seldom forms. With a core of 1 base, the raids cost
  bases. The style stays off until the brain takes pillboxes faster in
  duels.

- **Back in behind walls instead of refuelling.** In 16 replays, 76 of
  77 sorties that ended in a refuel trip left the tank with 20 armour or
  more; most of the trips came from the ratio refuel. With `wallReturn`, a
  tank with 20 armour, the shells to finish the pillbox and trees for
  walls goes straight back to that pillbox with a wall plan, at most N
  times between fill-ups:

  | | Captures | Deaths | Returns | Refuel trips | Time refuelling |
  |---|---|---|---|---|---|
  | Off | 9.69 ± 0.39 | 0.56 | 0 | 177 | 24% |
  | 2 returns | 9.69 ± 0.38 | 0.81 | 34 | 201 | 26% |
  | 4 returns | 9.75 ± 0.37 | 0.75 | 55 | 197 | 25% |

  One-hour games (31.5 against 31.7 minutes to all 16) and 32 duels of
  30 minutes (−0.06 ± 0.44 and +0.09 ± 0.44 bases held) were level. The
  returns did not save refuel trips: the tank refuelled after the return
  instead. The rule stays off.

- **Alliances, filling up, and pillbox readiness in duels.** Robot
  interface version 4 adds `alliancerequests` to the game state: a bit for
  each player who has asked to ally with this player and is not an ally
  yet. The brain accepts every request: it puts that player's name in
  `playersToAllyWith` once for each request. In a test duel where one
  robot asked (`askAlliances`, for tests only), the alliance formed at
  once, and neither tank fired on the other.

  In the 30-minute duels, both robots leave most pillboxes alone: in a
  traced duel, 11 of the 16 Everard pillboxes were still neutral at 30
  minutes. Fights, hostile bases and wall shots on the way to bases use
  most of the shells, so the tank seldom has the 20 shells and 30 armour
  for a pillbox attack.

  | Change, against the build before it | Captures alone | Deaths alone | Bases held over the game, in duels |
  |---|---|---|---|
  | Keep 20 shells after a hostile base (`hostileShellReserve`) | | | −0.94 ± 0.47 |
  | Shells for a damaged pillbox: its armour plus 7 | | | +0.04 ± 0.48 |
  | Leave a drained base only with 20 shells (`goOnShells`) | | 5.1 against 7.4 in duels | −0.04 ± 0.62 |
  | Fill to 40 on a base, unless a weak or dead pillbox waits (`fillToMax`) | 9.56 against 9.88 | 1.50 against 0.44 | +0.16 ± 0.53 |
  | Tree refill below 8 trees (`treeRefill`) | 10.44 | 0.44 | −1.13 ± 0.47 |

  Filling to 40 and the shell check for damaged pillboxes are on. The
  others are off. At the forest pillboxes 2, 3 and 10, the wall planner
  finds no plan: forest stops the tank's own shells, and the planner needs
  a clear line from the firing spot.

- **Builder landing drills and the moat.** The drills below create the
  landing and moat situations that duels seldom create.
  - **Clearing** (`Drills/jail.json`, `Drills/jail-ring.json`): the
    simulator kills the robot’s builder and walls the landing tile
    (`jail`), or every tile next to it (`jail-ring`). With the clearing
    rule, 4 of 4 new builders got home in each drill. Without it, 0 of 4
    got home. A builder that lands on a wall cannot leave it. The tank at
    first drove into that wall, and the stuck rule ended the work. The tank
    now shoots a wall on the landing tile from where it stands.
  - **Trap** (`range.py --trap`): the target tank drives away while its new
    builder is in the air. A trap of up to 8 walls was never finished,
    because the builder landed first. The trap is now one wall on the
    landing tile. In 32 games, 10 landing tiles were walled in, and 13 new
    builders were still on their landing tile after 30 seconds, against 9
    without the trap. The robot killed fewer builders (39 against 47),
    because its builder was busy.
  - **Moat** (`Drills/moat.json`): the shots never set off the mines. The
    time for a shot ran while the builder was out on other fort mines, and
    the general aim puts the range past the target. The moat shot now has
    its own aim, the shot time counts only the steps in which the tank can
    fire, and a tank that waits on its base also shoots. In the drill, 3
    shots dug 6 tiles in each of 4 games, and no shot failed. `fortMoat`
    stays 0 until duels measure it.
  - **Forest mines** are off (`forestMines` 0). A builder that takes trees
    from mined forest gets the trees, and the mine stays on the grass
    without a blast. A mine kills a builder only when the builder builds on
    it.
  - These changes are not yet measured in replays, thief games, one-hour
    games or duels.
- **Structure.** The brain is in seven files: the state machine, and one
  file each for exploration, pillboxes, fights, the builder, walls and
  boats.

### Engine fixes that change normal play

These fixes change the game in the app too:

- **Chat.** A chat message of 256 bytes or more made the server disconnect
  the player. The client now cuts the text.
- **Pillbox heat.** A hit on an owned base heated the allied pillboxes near
  it, but the server then limited the interval of pillbox −1, outside the
  array. So it wrote outside the array, and the interval of those pillboxes
  could fall below the minimum.
- **Builder default.** A robot command asked the builder for a tree at tile
  (0, 0) by default. It did nothing, but the default is now no task.

The engine does not count kills: `client.kills` stays 0, also in the app's
status panel. This report does not change that.

## What hits the tank

In 128 duels of the robot with the retreat at 10 armour against the robot
with boats and repairs, the `hit` events show these sources of the 5,327
hits on the robot:

| Source | Share of hits |
|---|---|
| A pillbox, with no enemy tank near | 54.5% |
| An enemy tank, with no pillbox near | 38.4% |
| Both near | 4.5% |
| Neither near, or a mine | 2.7% |

The largest groups are pillbox hits on the way to a base (27% of all hits),
tank hits during a retreat (14%) and tank hits in a fight (12%). Most
pillbox hits on the way to a base come from 1 to 4 tiles: the paths pass
near pillboxes, because the danger cost of a path is low at full armour.

### The switch to another pillbox

Two rules change the target of a pillbox attack: the attack on another
pillbox while the target cools (`coolPartners`), and the attack on a
pillbox that covers the way in (`shooterFirst`, off). The attack step saved
the old attack over the new one, so the tank went back to the first
pillbox. The step now saves its attack only while that attack is the
current one. The same fault brought back an attack that the step gave up.

| Fix against no fix | Result |
|---|---|
| Alone, 24 games of 30 minutes: pillboxes taken | 19.3 ± 0.9 against 18.5 ± 0.9 |
| Alone: deaths | 0.54 ± 0.13 against 0.46 ± 0.13 |
| 64 duels of 30 minutes: bases held | +0.12 ± 0.24 |
| 64 duels: pillboxes held | −0.04 ± 0.17 |

The play is level: the switch happens about once in two games.

### What a stuck tank gives up, and bases beside the way

A tank that got stuck marked the last base that it drove to as unreachable,
and its last interrupted exploration as failed, whatever its goal was. It now
marks only the target of its present goal, and the log names the goal.

A neutral base within 4 tiles became the goal also when no path led to it, and
the tank lost its path. The tank now keeps its goal and its path, and leaves
that base alone for 10 seconds. The scenario `island-base-on-the-way` shows it.
It did not happen in the duels.

| Fixes against no fixes | Result |
|---|---|
| Alone, 24 games of 30 minutes | the events of each game are identical |
| 64 duels of 30 minutes: bases held | −0.09 ± 0.26 |
| 64 duels: pillboxes held | +0.07 ± 0.19 |
| 64 duels: defended bases held | +0.06 ± 0.15 |
| 64 duels: deaths | 334 against 350 |

The play is level.

### One check to start and to go on

The logs showed goals that ended on the step after they started, and rules that
undid each other. `Simulator/log-check.py` counts them. The causes:

- **Different limits.** The agenda sent the tank to a weak pillbox with 20
  armour, and the attack gave up at 25. The tank went back in behind its walls
  with 20 armour, and stopped firing at 20. It stood and aimed through a gap
  that it never fires through, for the rest of the game.
- **A pause that one rule ignored.** A repair drive under fire paused the
  pillbox, and the agenda started the drive again.
- **Rules that undid each other.** A retreat and a fight, an escape in a boat,
  an angry pillbox or a pickup took over from each other on alternate steps.
  The tank drove to and fro between an open lane and a firing spot at the edge
  of the range of a pillbox. In 4 of 24 games alone, this took up a large part
  of the game.
- **A trip for trees that the tank had.** It started and ended at once.
- **A stuck tank** went back to the same repair, retreat or landing work.

A goal now uses one check to start and to go on, and `giveUpGoal` names what a
stuck tank leaves alone in each state.

| Findings a game, 6 games alone and 8 duels | Before | After |
|---|---|---|
| Loops | 13.4 | 0.5 |
| Goals that end within a second | 67.7 | 17.5 |
| Pauses of the agenda after starts without progress | 2.5 | 0 |
| Stuck again at the same place | 0.86 | 0.50 |

| With the checks against without | Result |
|---|---|
| Alone, 48 games of 30 minutes: pillboxes taken | 14.6 against 14.1 |
| Alone: deaths | 0.88 against 0.60 |
| 64 duels of 30 minutes: bases held | +0.11 ± 0.25 |
| 64 duels: pillboxes held | +0.09 ± 0.18 |
| 64 duels: defended bases held | +0.04 ± 0.14 |
| 64 duels: deaths | 363 against 355 |

The play is level. Three versions on the way were worse alone, with 1.0 to 1.5
deaths a game:

- An escape on land must give way to a retreat. Without that, a damaged tank
  died on its way out.
- A tank that has a firing spot must still take an open lane when it can.
- A tank that started on a weak pillbox with 20 armour and fired down to 10 died
  more often. That version also had the two faults above, so it shows little
  about the armour. The next section measures it alone.

### Less armour for a weak pillbox

The user's idea: the tank should go for a weak pillbox with less armour,
above all behind walls or when the pillbox is very weak. A fixed limit of 30
armour stood in the way.

- **The armour follows the expected hits.** `armourToAttack` takes the hits that
  the tank expects until the pillbox is dead, less the shells that the walls
  stop. `weakPillArmour` is the least, and 30 stays the most. A pillbox that
  others cover still needs 30, because the estimate does not count their hits.
- **Walls to finish.** A tank out of range with too little armour for a finish in
  the open gets walls and goes back in, instead of a drive to a base. It gives
  up when it gets no walls (`countsOnWalls`). It does not do this with an enemy
  tank near.
- **No second death at the same place.** A new tank went straight back to a weak
  pillbox that others cover, and died there up to 11 times in a game. The tank
  now leaves it alone for `deadlyPillMinutes` after a death near it.

Hits of the target on the tank for each attack, 96 games alone:

| Armour of the pillbox | No hit | Without walls | Behind walls |
|---|---|---|---|
| 1 | 77% | 0.7 | 0.2 |
| 2 | 61% | 0.7 | 0.3 |
| 3 | 70% | 0.7 | 0.2 |
| 4 | 36% | 0.8 | 0.1 |
| 5 to 8 | 17 to 36% | 1.4 to 2.9 | 0.0 to 0.4 |

| With the rules against without | Result |
|---|---|
| Alone, 96 games of 30 minutes: pillboxes taken | 14.7 against 14.7 |
| Alone: deaths | 0.86 against 0.83, at most 3 in a game against 6 |
| 128 duels of 30 minutes: bases held | −0.02 ± 0.22 |
| 128 duels: pillboxes held | +0.02 ± 0.14 |
| 128 duels: deaths | 676 against 707 |
| 128 duels: builders lost a game | 1.02 against 0.77 |

The play is level. The tank finishes with little armour about 1.5 times in a game
alone, but only about once in 4 duels. The first 64 duels had 1.12 builders lost against
0.66, and the next 64 had 0.92 against 0.88. No builder of the first 64 died during
such a finish, so the difference is likely chance, but it needs a look in later
duels.

### Water, trees, cover and carried pillboxes

A play test of `bcd18b6` showed these faults. The numbers come from 24 traced games alone unless the text gives another count.

- **Rivers.** The tank lost 65 shells a game in rivers, mostly with trees in stock, on drives that never built roads. All drives now build roads (`roadsOnAllDrives`), and a tank that stands in a river leaves it (`leaveWater`). The loss is 22 shells.
- **Dodging.** A dodge now leaves out shells that a wall, forest or a pillbox stops (`dodgeUsesCover`). It also compares the ground where it ends with the hit that it avoids: slow ground costs more under fire, and water costs more with more shells and less with carried pillboxes.
- **Way out of a pillbox's range.** The tank weighs the ground of each heading. Hits after the end of a sortie went from 0.86 to 0.68, and ways out with 3 hits or more from 16% to 9%. A turn on the spot next to slow ground (`turnOnFastGround`) gave 1.07 hits in one version, and stays off.
- **Maze walls.** A wall costs less, and needs fewer shells, with a full base near (`plentifulBaseTiles`).
- **Trees.** A tank with few trees stops at forest and fills up (`forestStopTrees`), and takes the nearest tree. The time with under 8 trees went from 22% to 14%.
- **Neutral bases.** Forest counts as cover for a base that the tank takes (`forestCoversBases`), and neutral bases count for a refuel (`refuelsAtNeutralBases`). Long refuel drives past a neutral base went from 1.9 to 0.3 a game.
- **Carried pillboxes.** A tank that carries a pillbox attacks only with walls or for a quick kill, and else puts it down first, also without opponents (`protectCarriedPills`). It wades through safe rivers to get away (`wadesWithPills`).
- **Pairs of pillboxes.** A spot in deep forest counts as in the fire of the other pillbox (`coversForestSpots`).
- **Standing walls.** A pillbox counts nearer while walls from the last attack stand (`preparedPillTiles`).
- **Repairs.** The builder repairs a pillbox of ours near a hostile one while the tank is out of range (`repairsBlockers`).

Alone, 48 games each, with one rule off (before the last dodge and water changes):

| Version | Pillboxes taken | Deaths |
|---|---|---|
| `bcd18b6` | 14.67 ± 0.20 | 0.81 |
| All rules | 13.25 ± 0.26 | 0.73 |
| Without `protectCarriedPills` | 14.35 ± 0.30 | 0.94 |
| Without `dodgeUsesCover` and `forestCoversBases` | 12.27 ± 0.33 | 1.12 |
| Without another single rule | 13.1 to 13.6 | 0.62 to 1.06 |
| The committed version | 13.33 ± 0.24 | 0.71 |

`protectCarriedPills` costs about one pillbox a game alone. Nearly all refusals are at pillboxes 9 and 0, where the planner finds no walls. The rule stays on: the user asked for it, and it saves deaths.

64 duels of 30 minutes against `bcd18b6`: −0.09 ± 0.31 bases held, −0.09 ± 0.21 pillboxes held, 364 deaths against 359, builders lost 1.00 against 0.86 a game (+0.14 ± 0.14).

### Driving with a prediction

The tank left its path at about 6 corners a game, and it braked before corners that it can take at speed. The game never slows a tank that touches a wall: the tank slides along it. The old steering did not know this.

`DrivePredictor` copies the movement rules of the game. In each step it tries some ways to drive (aim points, and moments to brake), follows each for 64 ticks, and takes the one that leaves the least time to the end of the path. Slow ground, water and mines off the path cost extra. The old steering stays in a boat, before water, where the path turns back, and near the end of a path that needs no exact stop.

| Drive | Before | Now |
|---|---|---|
| Maze corridor with turns | 520 ticks | 419 ticks |
| Wide corridor with turns | 471 ticks | 411 ticks |
| 10 bases, 28 starts, no pillboxes | 153.2 s | 147 s |
| Slow ground off the path, a game | 32 s | 18 s |

Three faults came with it or showed because of it:

- With the goal nearly behind the tank, a left and a right turn cost the same, and the tank changed between them in each step without turning. `turnBackCost` keeps the turn that it started. With this fault, 128 games had 2338 "Stuck" lines. Now they have 908, about as many as before the prediction (877).
- A tank with few shells circled at the lane of a pass. `runTakePass` now checks the armour and the shells before the drive to the lane.
- Beside the staging tile the tank braked blindly and stopped in swamp. It now steers while it brakes.

128 solo games of 30 minutes with varied starts:

| | Pillboxes taken | Deaths |
|---|---|---|
| Before | 13.10 ± 0.21 | 0.62 ± 0.07 |
| Now | 14.04 ± 0.17 | 0.75 ± 0.08 |

Paired, that is +0.94 ± 0.26 pillboxes and +0.13 ± 0.11 deaths. Three sets of 64 duels against the version before gave +0.33 ± 0.19, +0.27 ± 0.20 and +0.09 ± 0.19 pillboxes held. The last set is the final version; the first two are earlier versions of the same driving.

Everard Island has only 16 start positions. Solo games without `--vary-starts` share their openings, so one early death counts many times. Use `--vary-starts` for solo numbers.

### Waits, trees, bridges and blockers, from a play-test

The log of a game of the user showed the cause of most remarks. `Simulator/build-play.sh` now prints a command that saves the log, also when Travis drives the tank of the player.

| Remark | Cause | Now |
|---|---|---|
| Stands still in the open | With almost no armour, the tank waits for a pillbox to calm, and the time limit of the wait started again when it ended. | One wait of at most 40 s in a retreat. |
| Stands still for minutes with full stocks | It kept a carried pillbox as a blocker for a pillbox that it never attacked. | `releaseIdleBlocker`: with no other goal, it takes the pillbox to a base, or attacks. |
| Has no trees | A stop at forest ended when the next tree was in the range of a pillbox, and half of the stops ended within 2 s. Pillboxes fire only at tanks. | `builderCanCut`: the range does not count while the tank is out of it. With fewer than 8 trees, a trip goes up to `scarceTreeTiles`. |
| The builder walks far for trees | On a base, regrowth came before distance. | `nearestTreesFirst`: the walk time comes first, and regrowth counts for a tile or so. |
| Waits for a pillbox and leaves another one alone | A switch needed 30 armour, a return to the same pillbox 20. | `partnersAfterBurst`: 20 for both. |
| Attacks without cover with a pillbox on board | A fast pass on an open lane started before the plan for walls. | `plansCoverFirst`. |
| Repairs a blocker | The repair rule did not know blockers. | `mayRepair`: only near a friendly base, or when an enemy tank may take it. |
| Stops for bridges | The tank braked as soon as the builder went out. | `drivesToBridges`: it brakes only at the bank. It stands 0.7 s before a road on water, not 1.4 s. |

The full test found two loops, each in 1 of 128 games. In swamp against a wall with the path behind it, the tank changed between a left and a right turn (`keepTurningRound`). Behind a friendly pillbox, a tank that nothing can hit ended its sortie for its armour, and started it again.

Against the version before the new driving:

| | Before | Now |
|---|---|---|
| Pillboxes taken alone, 128 games with varied starts | 13.10 ± 0.21 | 14.02 ± 0.20 |
| Deaths alone | 0.62 ± 0.07 | 0.84 ± 0.08 |

64 duels: +0.51 ± 0.18 pillboxes held, +0.38 ± 0.14 defended bases, +0.22 ± 0.30 bases held, 378 deaths against 384, builders lost 1.14 against 1.08 a game.

Open: the deaths alone rose (+0.23 ± 0.10, paired), mostly at pillbox 9 (26 deaths in 128 games, 13 before the last changes), where the planner rarely finds walls.

### A review of the code: loops, and one place for each decision

The log check of 128 games alone and 64 duels showed goals that end and start again.

| Loop | Cause | Now |
|---|---|---|
| Deliver a pillbox, or attack the pillbox that covers the base | Two methods gave a different answer for the base. | `pillDelivery` gives the only answer. |
| Defend a base, or pick up a dead pillbox | Each rule interrupted the other. | The pickup goes on, and `InterruptionLog` lets the rule with the higher rank win when two rules undo each other. |
| Stuck on the way to a cover wall | The next wall lay past the same obstacle. | A pause for all cover walls. |
| “Stuck” while the tank waits for its builder, or turns against a wall | The stuck check counted both. | Neither counts. |
| Stuck at a pillbox that the builder just put down | Near its waiting tile, the tank steered straight at it. | It does so only when nothing stands between (`driveLineIsClear`). |
| 40 deaths in one game | The tank dropped pillboxes at sea, went back for them by boat, lost the boat on them and drowned. | After two deaths, it leaves a dropped pillbox alone, longer each time. A pillbox in deep water is not a goal. |

| 128 games alone, varied starts | Before | Now |
|---|---|---|
| Pillboxes taken | 14.02 ± 0.20 | 14.57 ± 0.13 |
| Deaths | 0.84 ± 0.08 | 0.88 ± 0.09 |
| Loops a game | 0.76 | 0.09 |
| Stuck again a game | 1.05 | 0.36 |

64 duels against the version before: level (+0.01 ± 0.17 pillboxes held, +0.02 ± 0.28 bases held, 392 deaths against 407).

The log check still counts loops in the state `exploring` in duels. They are not a fault: on a visit to a place that it has not seen for long, the brain chooses its goal again each second.

The restructure in the same round did not change the play: `TravisBrain.interruptions`, `pillDelivery`, `TurnMemory`, and the split of the builder and the pillbox attacks into smaller files.

### A second review: a lost builder, a closed way out, and the coast

This review looked for lost time and for deaths that a better choice prevents, in 128 games alone and in 14 games with a trace of each step.

| Fault | Cause | Now |
|---|---|---|
| The tank attacks for minutes without its builder, up to 12 minutes in one game. | It did not fetch a builder in the range of a hostile pillbox, and one failed start of a fetch ended the only try for a new builder. | It meets the builder out of range (`fetchStrandedBuilder`). During an attack it does so only for a builder more than 12 tiles away: a near one comes back at the firing spot. |
| 25 deaths in 140 sorties at pillbox 9 | The way out led along a walled road, 8 tiles in range. | The tank shoots a hole in the wall behind its firing spot before the attack (`opensWayOut`). 3 deaths in 151 sorties. |
| 13 drownings at (103, 154) | `DrivePredictor` stops before water on the path, so nothing kept the tank from deep water next to a road that the builder lays across a river. | The tank brakes before deep water (`brakesBeforeDeepWater`). |
| The tank goes back for a pillbox in the sea. | `liesInDeepWater` needed deep water on four sides. | Three sides are enough. |
| Long walks of the builder at the central lake | The tank did not wait next to a river. | It moves up over the new roads (`stagingNearRivers`). |
| A tile where the builder failed once stayed closed for the game, for roads and trees alike. | One set for both. | Two `Cooldowns`, 5 minutes each. |

128 games alone with varied starts, each switch alone and then all of them, minus the version before (14.57 taken, 0.88 deaths):

| Version | Taken | Deaths |
|---|---|---|
| `opensWayOut` | +0.09 ± 0.08 | -0.21 ± 0.06 |
| `fetchStrandedBuilder` | +0.17 ± 0.09 | -0.05 ± 0.06 |
| `brakesBeforeDeepWater` | +0.09 ± 0.08 | -0.09 ± 0.07 |
| `stagingNearRivers` | +0.09 ± 0.11 | -0.02 ± 0.07 |
| All | +0.34 ± 0.13 | -0.30 ± 0.08 |

Each version alone also has the changes without a switch: the failed tiles, the pillbox in the sea and the new builder.

Two sets of 64 duels against the version before, minus that version:

| Held over the game | Seeds 1901 on | Seeds 2001 on |
|---|---|---|
| Pillboxes | -0.02 ± 0.17 | +0.31 ± 0.20 |
| Bases | +0.01 ± 0.32 | +0.27 ± 0.32 |
| Builders lost | +0.28 ± 0.16 | +0.08 ± 0.18 |

Still open: on the north coast, the tank dies in the range of pillbox 6 on its slow way home over swamp with almost no armour.

### Save only a low defended base

A defended base counted as 20 tiles farther in the choice of a refuel base, whatever it held. Now only a base with less than 40 armour or shells at the arrival (`lowReserveStock`) costs more, and only 5 tiles (`reserveBaseTiles`).

64 duels against the version before (seeds 2101 on), minus that version: +0.12 ± 0.18 pillboxes held, +0.02 ± 0.29 bases held, 423 deaths against 399, and 1.14 builders lost a game against 0.86 (+0.28 ± 0.16).

Drives that go at least 15 tiles farther than the nearest own base, when that base is covered and clear of hostile pillboxes, a game:

| Stocks of the near base | Now | Before |
|---|---|---|
| 40 or more of both | 0.22 | 0.59 |
| 10 to 39 of either | 1.50 | 1.00 |

So the total stayed the same. The penalty was not the main cause of the long drives. The likely cause is the charge for each shell that a base cannot give: `missedShellTicks` is worth about 4 tiles a shell.

### Tank fire during an attack, lost fights, and bases behind cover

Three rules from a review of 371 deaths in 64 duels:

- `leavesPillsUnderTankFire`, on: the tank leaves its attack on a live pillbox when an enemy tank hits it, at any stage of the attack, and leaves that pillbox alone for 10 seconds. Most of these hits come on the way to the firing spot. A check that ran only while the tank fires never ended a sortie in 13 duels.
- `shelteredBaseTiles` 8, on: a base in the range of a pillbox counts for a refuel when walls or forest stop 5 or more of its shells.
- `breakOffHits` 2, off: a tank in a fight with 20 armour or less retreats when it is 2 hits behind. Of 308 such retreats, 189 reached a base, 17 ended in death on the way, and 86 went back to a fight.

64 duels each against the version before, the same seeds (2201 on), minus that version:

| Version | Pillboxes held | Bases held | Deaths, ours against theirs | Builders lost |
|---|---|---|---|---|
| All three | −0.42 ± 0.18 | −0.10 ± 0.26 | 377 / 346 | +0.27 ± 0.18 |
| Without `breakOffHits` | −0.16 ± 0.16 | +0.09 ± 0.29 | 375 / 375 | +0.16 ± 0.18 |

Alone (128 games), a build with an earlier form of the first and third rules and the same base rule took 15.05 pillboxes with 0.56 deaths, against 14.91 and 0.58.

The tank left an attack because of tank fire 0.36 times a game, and died soon after in 0.05. Still open: the tank stays in a lost fight down to about 10 armour, and then it dies soon after in about 70% of its retreats.

### Builder safety, earlier trees, and walls before a pass

Rules from a game against a person, all on:

- `predictsPillFire`: the builder stays in the tank while pillbox shells land on its way.
- `plannedMine`: a tile counts as mined from the order to the builder on. Before, the tank could drive onto its own new mine.
- `meetsParachute`: a free tank drives to the place where its new builder lands. A tank also goes on along its path when the builder walks back from ahead.
- `keptBlockers` 1: the tank takes its other carried pillboxes to a base before its next attack.
- `scarceTrees` 14 and `scarceTreeTiles` 40: below 14 trees, a stock trip goes up to 40 tiles for forest. These were 8 trees and 20 tiles.
- `wallsBeforePass`: a tank with the trees for walls plans them before a fast pass, also on open ground.
- A failed trip for trees blocks the next one for 30 seconds or 10 tiles (`TreeTripPause`).
- A weak pillbox that covers a neutral base comes before the base. A pillbox with 4 armour or less on an open lane needs at most 20 armour.
- The accurate driving stays on up to the base. At the maze base, the last 4 tiles take a median of 108 steps against 128.

Alone, 96 games of 20 minutes each from the same starts, with a tuning build. The first row has all the other rules:

| Version | Pillboxes at minute 5 | 10 | 20 | Deaths |
|---|---|---|---|---|
| Without the walls and tree rules | 1.88 | 4.60 | 10.00 | 0.36 |
| `wallsBeforePass` | 1.93 | 4.51 | 9.85 | 0.44 |
| And `scarceTrees` 14 | 1.93 | 4.47 | 9.91 | 0.43 |
| And `scarceTreeTiles` 40 | 2.32 | 5.02 | 10.45 | 0.41 |

So the longer trips for trees give the gain: +0.45 ± 0.10 pillboxes at minute 5 and +0.45 ± 0.20 at minute 20 against the first row. Walls before a pass made no measurable difference alone. They stay on because a pass often leaves a damaged pillbox behind. A table of the time per take had shown walls as much faster, but that did not hold over whole games.

64 duels against the version before (seeds 2401 on), minus that version: +0.04 ± 0.18 pillboxes held, +0.04 ± 0.29 bases held, −0.36 ± 0.34 bases at the end, 373 deaths against 370, and **−0.44 ± 0.16 builders lost a game** (0.77 against 1.20). An earlier build without the mine, wall and tree rules lost as many builders as the version before (1.19 each, seeds 2301 on).

A normal build ignores `XBTAKEPARAMS`. Use `Simulator/build-tuning.sh` to compare parameters.

### Enemy pillboxes in the home

In a 50-minute game, a person took each fort of Travis with a pillbox of their own inside it. Travis had no rule for such a pillbox: it stood next to one in its fire, and left another with 2 armour for a better firing spot. On a base, the builder did not repair a pillbox that the enemy pillbox covered.

Now, all on:

- `clearsIntruders`: an enemy pillbox that covers a friendly base comes before trees, raids and new bases, and a defence does not stand in its fire.
- `pointBlankArmour` 4: the tank fires at a nearly dead pillbox from any distance.
- `closeRepairTiles` 3: the builder repairs a pillbox next to the tank also with an enemy tank 5 to 10 tiles from it. On a base it also repairs in the range of a hostile pillbox, while the tank is out of that range.
- A spike needs the stocks for a pillbox attack, and ends after 8 seconds without a safe way for the builder.

`Drills/intruder.json`, 24 games of 4 minutes each: the enemy pillbox fell in 14 games against 4, with 2.71 deaths a game against 4.75. In the one failed game that was read in full, the tank had too few shells and died while it tried to refuel.

64 duels against the version before (seeds 2501 on), minus that version: +0.07 ± 0.17 pillboxes held, −0.06 ± 0.32 bases held, 359 deaths against 379, −0.05 ± 0.14 builders lost. The tank started to clear its home 1.45 times a game.

Still open: after a death the tank has no trees, so it cannot repair a pillbox until it finds some.

## What an enemy builder shows

In a game against a person, the enemy lost its builder four times and Travis never
used it. The person also hid in forest, and laid a mine that probably killed a
builder of Travis later. The person reports that Travis saw the builder both times.

**Rules.** An enemy without a builder: attack its pillboxes before trees and bases,
and fight its tank from farther away (`usesBuilderDeaths`). A tile on which an enemy
builder worked without a visible result counts as mined (`notesEnemyMines`). A tank
in forest counts as seen where its builder left it or went back into it
(`findsHiddenTanks`). The game passes its announcements on to robots, from the
version in `GAME_VERSION`.

**A rule that lost.** With `pillsBeforeSearch`, a known pillbox came before every
search for unseen targets. The tank then stopped looking for bases in the opening:
−0.96 ± 0.31 bases held over 64 duels (seeds 2601), and a base behind from minute 3.
The rule now waits until the player has seen every base.

**Duels against the version before**, 64 for each row:

| Version | Bases held | Pillboxes held | Builders lost |
|---|---|---|---|
| Builder deaths, corrected search rule (seeds 2701) | +0.04 ± 0.25 | +0.06 ± 0.20 | 1.05 against 1.05 |
| The same with mines and hidden tanks, hidden mines on (seeds 2801) | +0.11 ± 0.32 | −0.05 ± 0.20 | 0.61 against 0.62 |

The guesses are right: all 36 suspected mines had an order in the log of the
opponent, and 54 of 56 hidden tanks showed themselves within 2 tiles of the guess.
No builder death was noted in the 28 games without one. The duels do not show that
the rules win more.

**Use `--hidden-mines` in duels.** The simulator shows all mines by default, but the
game against a person hid them. Duels before this section had visible mines.

## Keep more bases

A person won a game by taking the bases of Travis without a pillbox, and then the
others with spikes. In 64 duels (seeds 2801), Travis lost 6.2 bases a game without
cover and 0.09 with a pillbox near them.

**Cover each base first.** Outside the phase that secures the home, all carried
pillboxes went to one fort base. Travis put 1.1 second pillboxes a game at a base
while another one had no cover. With `coversEachBase`, a covered base gets no second
pillbox while a base within 45 tiles has no cover and has room.

**Hidden mines stopped the builder.** In a game that hides mines, the builder went
only to tiles that the tank had driven over in the last minute, because each other
tile could hold a mine. So it refused most pillboxes, trees and repairs. The person
hosts with hidden mines, and the duels showed all mines, so no test found it. With
`trustsSeenMines`, the builder avoids only the mines that the player sees or
suspects (`SuspectedMines`). It can now die on a mine laid out of sight.

**64 duels against the version before, with hidden mines (seeds 3001):**

| Per game | New | Before | Difference |
|---|---|---|---|
| Bases at the end | 5.95 | 5.00 | +0.95 ± 0.46 |
| Bases held over the game | | | +0.30 ± 0.31 |
| Covered bases held over the game | | | +0.34 ± 0.14 |
| Pillboxes held over the game | | | +0.09 ± 0.19 |
| Builders lost | 0.78 | 0.95 | −0.17 ± 0.15 |
| Deaths | 5.84 | 5.61 | |
| Orders for trees on a base or a trip (“trees at”) | 43.9 | 20.3 | |
| Repairs of pillboxes | 2.86 | 0.62 | |
| Second pillboxes while a base had no cover | 0.48 | 1.03 | |

The duels measure both rules together. Alone, the first rule changed 2 of 14 short
games, because the builder refused the open bases.

**Open:** at minute 20, 2.7 of the 5.6 bases still have no cover. Travis owns 3.7
pillboxes then, so it needs more pillboxes sooner.

## Take pillboxes sooner

In the first 20 minutes of the 64 duels above, Travis started 15.8 attacks a game
and captured about 4.5 pillboxes. He made 12.5 drives to refuel.

**The builder passes the corner of a river tile.** The line from the tank to a planned
wall often touched only the corner of a river tile. `builderCanWalk` refused that
line, and `causewayTiles` found no water to bridge, so the attack dropped its walls:
1.3 to 1.6 times a game. The game moves a builder round such a corner. The builder now
goes to the wall when there is no water to bridge. A nearer waiting tile must also
keep the reach on foot that the planned one has.

**Old walls do not take the shells of an attack.** In 14 duels of 20 minutes, Travis
gained 318 shells a game and fired 76 of them in pillbox attacks. Landing work, mostly
shots at walls that are cover against a friendly pillbox, took 33. With
`coverKeepsShells`, 20 shells must be left after such a wall, unless an enemy tank is
within 20 tiles of a friendly pillbox.

**64 duels against the version before, with hidden mines (seeds 3401):**

| Per game | New | Before | Difference |
|---|---|---|---|
| Attacks with all walls built | 9.36 | 7.70 | |
| Attacks in the open | 5.02 | 5.72 | |
| Captures by minute 15 | 3.44 | 3.16 | +0.28 ± 0.18 |
| Captures by minute 20 | 4.44 | 4.25 | +0.19 ± 0.26 |
| Captures by minute 30 | 6.12 | 6.03 | +0.09 ± 0.43 |
| Pillboxes held over the game | | | +0.04 ± 0.18 |
| Bases at the end | 5.59 | 5.41 | +0.19 ± 0.34 |
| Builders lost | 0.72 | 0.88 | −0.16 ± 0.13 |
| Deaths | 5.83 | 5.55 | |

The attacks use more walls, but the duels do not show that Travis takes pillboxes
sooner. The gain of 0.3 to 0.5 in 28 short duels did not hold.

**Open:** a death loses 61 shells a game, the largest loss outside pillbox attacks.
About a third of the time goes to refuelling.

## Deaths by pillboxes near enemy bases

In the 64 duels above, Travis died 5.83 times a game. The last hit came from a pillbox
1.88 times, and from a tank or an unknown source 3.91 times. In 70 of 101 deaths with 3
or more pillbox hits, the pillbox was hot. The median time between its hits was 11
ticks, so it takes 40 armour in less than 2 seconds.

**Raids on covered bases.** Travis raids only bases that no pillbox covers. But a player
sees a pillbox that an enemy moved only from near. Travis saw it on the way, and went on.
Each hit on a base heats the pillboxes of its owner near it. He attacked a covered base
0.51 times a game and died within 10 seconds in 77% of these attacks, against 1% at
other bases. With `dropsCoveredBases`, he leaves the base when he sees the pillbox.

**Hot pillboxes.** With `leavesHotFire`, the tank leaves the range of a hot pillbox that
it does not attack as soon as the pillbox can fire at it. Alone, it did not cut deaths
(+0.25 ± 0.42 in 56 duels of 20 minutes): the tank is often too deep in the range. A
first version also ran in the step between two goals and interrupted attacks.

**64 duels against the version before, with hidden mines (seeds 3801):**

| Per game | New | Before | Difference |
|---|---|---|---|
| Attacks on covered bases | 0 | 0.50 | |
| Deaths by a hot pillbox outside an attack | 0.43 | 0.96 | |
| Deaths by a hot pillbox in an attack | 0.31 | 0.16 | |
| Deaths | 5.91 | 6.03 | −0.12 ± 0.50 |
| Bases at the end | 5.31 | 5.69 | −0.38 ± 0.38 |
| Bases held over the game | | | −0.17 ± 0.26 |
| Pillboxes held over the game | | | +0.04 ± 0.19 |
| Builders lost | 0.94 | 1.00 | −0.06 ± 0.15 |

The rows on covered bases and hot pillboxes count the first robot of each duel, 32 games
for each version. These deaths fell, but the duels do not show fewer deaths in all.

**Open:** two thirds of the deaths end with a hit by a tank or an unknown source. In
about half of the deaths in a tank fight, the tank had 5 armour or more less than the
enemy when the fight began.

## Fights that the tank need not take

In the 64 duels above, each tank had 8.8 fights a game with an enemy tank. A tank that
chose a fight at 15 or more armour behind died in 68% of them (0.80 a game), against 22%
of the level fights that it chose (0.56 a game). A fight that it had to take, because the
flight cost more than its armour, ended in death in 94% (0.78 a game).

With `declineHits` 2, the tank does not start a fight that it need not take when the
enemy can take 2 hits more. With `declineRefuelTiles` 20, it also goes to a near base.

**56 duels of 20 minutes for each version, with hidden mines (seeds 3901):**

| | Deaths | Pillboxes captured | Bases held |
|---|---|---|---|
| Declines and goes on | +0.71 ± 0.26 | −0.11 ± 0.21 | −0.08 ± 0.12 |
| Declines and refuels | +0.96 ± 0.26 | −0.21 ± 0.19 | +0.02 ± 0.09 |

Both versions died more often, so the rule is off. In the 20 seconds after a declined
fight, the tank refuelled in about 5% of the cases. It died in about a quarter, fought
all the same in 15 to 30%, and nothing followed in about half. A fight from behind is
probably a sign that the tank met the enemy with little armour.

## Pillboxes away from the enemy tank

A tank that began a fight with less than 30 armour had lost the largest share of its
armour, 38% of the hits, to a pillbox that it attacked. In 128 duels, Travis attacked a
pillbox 2.2 times a game with the enemy tank less than 25 tiles away. He then died within
40 seconds in 33% of these attacks and took the pillbox in 31%. With the enemy farther
away, he died in 9% and took the pillbox in 46%.

A player sees only 14 tiles from its tank. `EnemySightings` remembers the last place of
each enemy tank. With `nearEnemyTiles` 40, a pillbox within 22 tiles of a sighting in the
last 20 seconds costs 40 tiles more. A weak pillbox does not cost more.
`skipsNearEnemy` leaves such a pillbox out. In 56 duels of 20 minutes it did not clearly
cut deaths (−0.07 ± 0.31) and leaned to fewer pillboxes (−0.29 ± 0.22), so it is off.

**64 duels against the version before, with hidden mines (seeds 4101):**

| Per game | New | Before | Difference |
|---|---|---|---|
| Deaths | 5.59 | 5.97 | −0.38 ± 0.26 |
| Bases at the end | 5.64 | 5.36 | +0.28 ± 0.30 |
| Pillboxes held over the game | | | +0.10 ± 0.15 |
| Captures by minute 30 | 6.28 | 5.87 | +0.41 ± 0.26 |
| Builders lost | 1.06 | 0.97 | +0.09 ± 0.17 |

Most values lean to the new version, but none is clear of chance.

**Open:** an attack with the enemy tank within 10 tiles ends in death in about half of the
cases, 0.6 times a game. The enemy probably comes after the attack begins.

## Neutral pillboxes as a weapon

In 64 duels, an enemy tank came within 10 tiles during an attack on a pillbox about once a
game, and Travis died within 30 seconds in 53% of these cases. Over 192 duels he died in
55% of the fights that he chose near a hostile pillbox, in 48% with no pillbox near, and in
27% near a friendly one.

**The trick of the user:** a neutral pillbox fires only at the nearest tank that it sees. So
shoot it while the enemy tank is nearer, and the enemy takes the fire. With
`luresWithNeutralPills`, Travis does this when the enemy is at least 1 tile nearer and he
has 20 armour or more. He then leaves the range. He also goes on with his attack on such a
pillbox under the fire of the tank, and he does not run from it. The drill is
`Simulator/Drills/neutral-lure.json`.

The chance is rare: 12 times in 64 duels. In these cases the pillbox hit the enemy 1.67
times and Travis 1.00 times. He does not drive to a place that makes the enemy the nearer
tank.

**64 duels against the version before, with hidden mines (seeds 4401):**

| Per game | New | Before | Difference |
|---|---|---|---|
| Deaths | 6.03 | 6.22 | −0.19 ± 0.18 |
| Bases at the end | 5.61 | 5.36 | +0.25 ± 0.41 |
| Pillboxes held over the game | | | +0.05 ± 0.16 |
| Captures by minute 30 | | | +0.12 ± 0.15 |
| Builders lost | 0.62 | 0.69 | −0.06 ± 0.14 |

All of it is within chance. The rule is on because nothing is worse.

**Two rules that did not help, in 56 duels of 20 minutes each:**

| Per game | `leavesPillsToFight` | `avoidsFightsInPillFire` |
|---|---|---|
| Deaths | +0.04 ± 0.25 | +0.04 ± 0.23 |
| Captures | +0.39 ± 0.31 | +0.18 ± 0.23 |
| Kills | −0.82 ± 0.24 | −0.18 ± 0.25 |

Both are experiments and are off.

## Escapes through forest

A tank that hides in forest died within 30 seconds in 50 of 211 cases (128 duels): 25 times
before it left the hiding place, in the cases read mostly on the way there or in a new
fight, 21 times after the enemy tank came near, and 4 times after the other ends.

**More hiding did not help.** 56 duels of 20 minutes each, new minus old:

| Per game | `hideArmour` 20 | and `hidingReach` 12 |
|---|---|---|
| Deaths | +0.14 ± 0.11 | −0.32 ± 0.30 |
| Bases held | +0.01 ± 0.00 | −0.29 ± 0.12 |
| Builders lost | −0.04 ± 0.04 | +0.32 ± 0.19 |

Both values stay as they were.

**Routes through forest.** The path of a tank that flees counted each tile near the enemy
tank as dangerous, also deep forest, where the enemy does not see it. With
`escapesThroughForest`, deep forest more than 4 tiles from the enemy tank is safe.

**128 duels against the version before, with hidden mines:**

| Per game, new minus old | Seeds 4601 | Seeds 4701 |
|---|---|---|
| Deaths | +0.23 ± 0.12 | −0.05 ± 0.10 |
| Bases at the end | +0.03 ± 0.34 | −0.12 ± 0.32 |
| Pillboxes held over the game | +0.01 ± 0.19 | −0.01 ± 0.17 |
| Captures by minute 30 | +0.09 ± 0.09 | −0.19 ± 0.15 |
| Builders lost | −0.09 ± 0.16 | +0.03 ± 0.14 |

Over all 128 duels, the deaths differ by +0.09 ± 0.08. There is no gain. The rule is on
because it is not significantly worse. Switch it off first if a tank in a game with a
person dies in slow forest.

## Decisions

- **Learned parts only where the data has a known answer.** The classical
  brain improves fast with the simulator, and each fault so far was a clear
  bug or a wrong model of the game. A learned part is worth it only for a
  skill where hand-written rules stop improving. A model whose label the
  simulator gives exactly (a hit, a position) trains on cheap data, but it
  must still pay off in games: the hit model did on paths, and the motion
  model did not in the arena. A choice whose outcome only games show needs
  random swaps in the data, because the rules make the same choice in the
  same situation.
- **Sorties for pillboxes.** A lone tank cannot kill a full pillbox in one
  fight, and a turn away under fire costs more than the fight. So the tank
  fires from the edge of its reach and lets the hits push it out.
- **Pillboxes against deaths.** More aggressive sorties capture more
  pillboxes and die more: about one more pillbox for each more death at the
  margin. The brain keeps at most 30 armour for the way out, between the
  two ends.
- **The simulator records hidden values.** The fire interval of a pillbox
  and the source of a hit are in the events only to test the robot. The
  robot does not get them.
- **Duels both ways, against more than one robot.** One change helped
  against one earlier robot and hurt against another: closing all hostile
  bases to paths. So each duel change is tested in both directions against
  two earlier robots.
- **Speed before safety in duels.** In duels, a robot that spends less time
  on the way to bases holds more bases, even when it dies more. A retreat
  at 10 armour holds more bases, and a retreat at 20 holds fewer. A higher
  danger weight for paths saves armour but holds fewer bases, and a lower
  highest factor for a damaged tank holds more.
- **Two risk profiles.** Alone, the faster profile costs deaths: the factor
  of at most 2 gave 10 deaths against 5 in 8 games of 10 minutes on Everard
  Island, and 3 runs broke their limits of deaths. Without opponents, time
  counts less, so the brain takes the faster profile only when a player
  who is not an ally is in the game. The retreat at 10 armour alone made no
  clear difference: 59 deaths against 57 over all the sets without
  opponents.
- **Tournament games for duels.** People mostly play tournament games, so
  duels test tournament games. The scenarios stay open games, because some
  of them have no trees or no base to refuel on.
- **Roads for time, not for duels.** In 24 tournament games of 30 minutes
  alone on Everard Island, roads and trees on the way captured all bases 8%
  sooner, 187 pillboxes against 177, and put 143 pillboxes down against 124,
  with 72 deaths against 81. In open games they made no difference to the
  captures, with 87 deaths against 75, about one standard error. In duels
  they made no clear difference.
- **Alone against duels.** A change must not lose in duels, because a real
  game has opponents. The explorer that goes where the most unknown map is
  near made Everard Island 21% faster alone and made no clear difference in
  duels, so it is in the brain.

### Rejected changes

Each line is 256 duels on the same seeds against the robot with boats and
repairs. The first group changes the robot before the retreat change, whose
own result is +0.16 ± 0.19 bases per game and 557 deaths. The second group
changes the robot with the retreat at 10 armour, whose own result is
+0.39 ± 0.18 and 619 deaths.

| Change | Bases held, difference per game | Deaths |
|---|---|---|
| Stop to top up on a friendly base on the way | +0.06 | 577 |
| Turn to dodge shells from behind | −0.06 | 545 |
| Danger weight 1 for paths, not 2 | +0.24 | 627 |
| Danger weight 1.5 | +0.20 | 606 |
| Danger weight 4 | −0.21 | 553 |
| Danger weight 6 | −0.33 | 491 |
| Explore for unseen bases only | +0.16 | 551 |
| Leave a base at 30 armour and shells, not 38 | +0.04 | 600 |
| Retreat at 20 armour | −0.43 | 588 |
| Retreat at 15 armour in pillbox range, else 10 | +0.15 | 617 |
| Retreat at 5 armour | +0.51 | 613 |
| With retreat at 10: fight from 15 or 25 armour, not 20 | +0.37, +0.39 | 615, 630 |
| With retreat at 10: start fights at 8 tiles, not 6.5 | +0.37 | 613 |
| With retreat at 10: a covering pillbox costs 20 or 80 tiles, not 40 | +0.41, +0.38 | 623, 619 |
| With retreat at 10: attack a base down to 1 shell, not 5 | +0.40 | 555 |
| With retreat at 10: start sorties at 25 armour, not 35 | +0.38 | 617 |
| With retreat at 10: choose the target base by path cost | +0.20 | 585 |
| With retreat at 10: a damaged tank fears pillboxes at most 4 times as much | +0.47 | 626 |
| With retreat at 10: a damaged tank fears pillboxes as much as an undamaged one | +0.58 | 705 |

With the faster profile, whose own results are +0.64 ± 0.18 on seeds 101
to 228 and +0.83 ± 0.18 on seeds 229 to 356:

| Change | Bases held, difference per game | Deaths |
|---|---|---|
| Danger weight 1 for paths, not 2 | +0.47, +0.66 | 669, 729 |
| Retreat at 5 armour, not 10 | +0.73, +0.92 | 692, 717 |

In tournament duels, against the robot with roads before each change:

| Change | Bases held, difference per game | Deaths |
|---|---|---|
| Attack a hostile base only with 12 shells, when there is a base to refuel on | −0.05 | 460 |
| The same with 18 shells | +0.04 | 479 |
| Leave a base without waiting for mines | −0.02 | 454 |

Without the wait for mines, 24 tournament games of 30 minutes alone had 87
deaths against 72, so the brain still waits for 20 mines.

The turns to dodge shells removed some tank hits during retreats, but more
pillbox hits came instead. The retreat at 5 armour is not clearly better
than at 10 in both tests, it dies more, and one more hit kills the tank. Earlier rejected changes: base
order with a look at the next base, a cover rule for pillbox approaches,
attacks on pillboxes that guard bases, the danger of enemy tanks in paths,
fighting on to 5 armour, other sizes of exploration chunks, and a stricter
rule for explored chunks.

The fight constants that `tune-fight.py` found in 60 generations
(`Simulator/Results/fight-tuning-2026-11-28`) keep a longer distance (4.5 to
7 tiles), brake above 0.76 tiles per second, lead the enemy by 0.34 of its
velocity, and do not dodge shells in a fight. They scored about 0.90 in the
arena against the old values. In full games against the old values, bases
held over the game, difference per game ± the standard error, and the deaths
of the tuned robot against the old one: tournament duels +0.00 ± 0.14 (636
against 729), open duels -0.15 ± 0.12 (739 against 957), four-player
tournament games +0.02 ± 0.16 (246 against 261). The tuned robot dies less,
but it does not hold more bases, so the old values stay.

Orders of goals that put pillboxes before bases (2026-11-30 to 2026-12-19),
against the robot before, defended bases held and all bases held per game,
and the deaths in tournament duels:

| Order | Defended, open duels | Bases, tournament | Bases, open | Deaths |
|---|---|---|---|---|
| A pillbox for each undefended base before far bases | +0.48 | -2.07 | -3.96 | 901 against 484 |
| The same, with neutral bases first | +0.21 | -1.48 | -2.23 | 886 against 434 |
| The same, with pillboxes only 20 s after the last enemy | +0.02 | -1.61 | -0.52 | 469 against 505 |

On the order before, a pillbox near a friendly base in place of a hostile
base more than 20 tiles away, while no enemy tank was in sight for 20
seconds, held -0.50 ± 0.14 bases in tournament duels and -0.58 ± 0.12 in
open duels.

## Open problems

- **Retreats.** A robot spends about 36% of a duel on the way to a base and
  on it, 13% of the duel to get shells with armour left.
- **Tank fights.** In duels between equal robots, most deaths come from
  the enemy tank during a retreat. A tank cannot see the armour of the
  enemy, so it cannot tell when to fight on. The fight settings make no
  clear difference in full games, also when they win most arena fights.
- **Open sea.** The brain ranks open sea low when it explores. An island
  far out of view takes minutes to find.
- **Builder.** The builder does not lay mines, build walls or build forts.
  No test damages a friendly pillbox yet, so its repairs are not tested. In
  256 duels each robot lost its builder in about 1 game of 10.
- **Sieges.** A sortie against a pillbox costs much armour. A block next to
  the pillbox helps, but an angry pillbox fires about twice as fast as a
  tank, so even two walls do not give a one-pass take of a full pillbox.
- **Pillbox work against a hunting tank.** A sortie leaves the tank with 10
  to 20 armour on its way to a base. An enemy tank that hunts kills it, so
  the pillbox that covers a friendly base waits for 2 minutes without an
  enemy tank. Against a robot that hunts all the time, that rarely
  happens, and the robots then take no more pillboxes than before. A sortie
  from a base that the pillbox covers would need no long way back.
- **A tank without bases.** In a tournament game such a tank spawns without
  shells (once the neutral bases are gone) and has nowhere to refuel, so a
  death does not help it. In an open game it now attacks pillboxes (see the
  entry on death as a refuel).
- **Visits to old places.** The visit to a place that the tank has not seen for
  5 minutes is not measured on its own: in the games of 30 minutes the brain
  rarely has nothing else to do. A real game against a person may show if
  the 5 minutes, the minimum distance of 12 tiles and the check of armour fit.
- **Tournament scenarios.** `boat-building` and `pill-open` have no forest,
  and `walled-base-closed` has no base to refuel on, so they cannot pass in
  a tournament game.
- **Older fields.** `tankdirection` and `Tank.direction` round down, and
  `Tank.friendly` is one-sided. Version 3 keeps them for version 2 robots.

## Next steps

[PLAN.md](PLAN.md) lists the next steps: first, learning from games
against people, forts, and the builders of both sides.
