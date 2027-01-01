# Tools for Travis

The scripts and drills in this folder test, measure and tune Travis. They run
`xbolo-sim`, the simulator of the game, which plays a game without a window
and much faster than real time. The simulator belongs to the game: its options
and its output files are in `game/Simulator/README.md`.

## Build

| Script | Purpose |
|---|---|
| `build.sh [FOLDER]` | Builds `xbolo-sim` and `Travis.xbolorobot` next to each other, and prints the path of the tool. |
| `build-tuning.sh [FOLDER]` | The same, with a robot that reads its constants from JSON files. |
| `build-play.sh [FOLDER]` | Builds the game and Travis, and prints the command that starts the game with Travis. |
| `game.sh` | Links the folder of the game as `game`. The build scripts run it. |

The first build makes the link `game`, which the Everard Island scenarios need.

`xbolo-sim` without `--robot` plays the Standard Autopilot of the game, which
only drives forward. The scripts here use Travis when you do not name a robot.

## Scenarios

A scenario is a JSON file in `Scenarios/` with a map, a number of ticks, the
seeds to run and the results to expect. The map is either a `.bmap` file
(`mapFile`) or a small text map (`map`), with one character per tile:

| Character | Tile | Character | Tile |
|---|---|---|---|
| `#` | wall | `-` or space | sea |
| `=` | road | `b` | boat |
| `.` | grass | `m` | mined grass |
| `T` | forest | `B` | neutral base |
| `~` | river | `H` | base of player 1 (hostile) |
| `W` | base of player 1 with 3 armour | `F` | base of player 0 (the robot) |
| `%` | swamp | `P` | neutral pill |
| `o` | crater | `s` | start (at sea) |
| `:` | rubble | `Q` | pill of player 1 |
| | | `R` | pill of player 0 |
| | | `C` | pill in the tank of player 0 |

Player 0 is the robot under test, and player 1 is the first opponent. In a
scenario without opponents, player 1 is not in the game.

The game makes every start tile deep sea and gives the tank a boat, so put each
start at sea next to the land, as real maps do.

`gameType` gives the game type: `open` (the default), `tournament` or
`strict`. `origin` places the top left character on the map (the default is 100, 100),
and `startDir` is the start direction, 0 to 15 (0 is east, 4 is north).
`startDirs` gives a direction for each start, in the order of the starts on the
map (the top row first, then from left to right).

Four more keys make a fight to the death, as `arena.py` uses them:

| Key | Meaning |
|---|---|
| `fixedStarts` | Each player spawns at the start with its own number, in the order of the starts on the map, and not at a random start. The robot is player 0, and opponent N is player N. |
| `spawns` | A list of (column, row) tiles of the text map, one for each player. A player with a spawn tile starts there on foot, without a boat, and not on its start. The map still needs a start for each player, and the starts can lie outside the playing area. |
| `endOnDeath` | The run ends on the tick at which a tank dies. `summary.json` gives the dead players in `deadPlayers`, and the trace also gives the position, the angle and the speed of the nearest other tank. |
`expect` can give:

| Key | The run passes when |
|---|---|
| `captures` | the robot captures at least this number of bases. |
| `maxCaptureTick` | the capture that `captures` asks for comes no later than this tick. |
| `pillCaptures` | the robot captures at least this number of pillboxes. |
| `placedPills` | at least this number of friendly pillboxes stand on the map at the end. |
| `maxDeaths` | the robot dies no more than this number of times. |

The scenarios test one skill each, except for these:

- `everard-island`: 10 minutes on Everard Island with 8 seeds, a test of
  base capture on a real map.
- `everard-pills`: 30 minutes on Everard Island with 4 seeds, a test of
  pillbox attacks.
- `everard-tournament`: 10 minutes on Everard Island alone in a tournament
  game, with 8 seeds.
- `everard-duel`: 10 minutes on Everard Island against one opponent in a
  tournament game, with 4 seeds. Give `run-scenarios.py --opponent-robot`
  an earlier robot to compare two robots.
- `Islands/`: 12 random islands from `generate-islands.py`, a test on maps
  that the robot was not tuned for. Run them with `--dir Simulator/Islands`.

```bash
build/release/Build/Products/Release/xbolo-sim --robot build/release/Build/Products/Release/Travis.xbolorobot \
    --scenario Simulator/Scenarios/corridor-turns.json --out runs/corridor
```

With `--scenario`, the tool checks the expectations and prints one `RESULT`
line. `run-scenarios.py` runs all scenarios in parallel and prints a table:

```bash
Simulator/run-scenarios.py --save results.json
Simulator/run-scenarios.py --compare results.json
```

`--game-type` plays every scenario in one game type. Some scenarios cannot
pass in a tournament game: for example, `walled-base-closed` gives the tank
only 2 shells and no base to refuel on.

## Benchmark

`benchmark.py` runs a fixed set of tests and prints one page of results:

- Everard Island alone, 24 seeds, in tournament and open games of 60
  minutes: the time to hold all bases, the time to hold all bases and all
  pillboxes, the pillboxes held at 30 and at 60 minutes, and the deaths.
- The pillbox takes in `Takes/`: one or two neutral pillboxes on open grass,
  near forest and beside a river, and the time of each capture.
- The scenarios and the islands: the runs that pass.
- Training Barrage in `Maps/`, alone, 4 seeds, in open games of 30
  minutes: the neutral pillboxes held at 10, 20 and 30 minutes, and the
  deaths. The 4 pillboxes of the first player do not count.
- With `--opponent PATH`, tournament duels of 10 and 30 minutes and
  four-player games against each opponent. This part takes about 25
  minutes for each opponent.

```bash
Simulator/benchmark.py
Simulator/benchmark.py --opponent "path/to/old.xbolorobot"
```

The first four parts take about 2 minutes. The tool saves the results to
`Results/benchmark-<date>-<commit>.json`.

`Maps/` holds maps from outside this project. `Maps/README.md` gives the
source and the license of each map.

## Same play

`same-play.py` checks that a refactoring did not change how the robot plays.
It plays about 60 games with a reference build and with the new build, and
compares every tick, every event and every line of the robot's log. The games
include rules that are off by default.

```bash
Simulator/build-tuning.sh                                   # before the change
Simulator/same-play.py --save build/reference.json build/tuning/Build/Products/Release
Simulator/build-tuning.sh                                   # after the change
Simulator/same-play.py --compare build/reference.json build/tuning/Build/Products/Release
```

## Log check

`log-check.py` finds likely faults in the logs of games: goals that end within
a second, the same goal again and again, and a tank that gets stuck twice at
one place. It reads each `robot.log` in a folder and its subfolders, and prints
the counts for each game with a place to look at. With `--compare`, it prints
the counts of two folders side by side.

```bash
Simulator/log-check.py runs/new
Simulator/log-check.py --compare runs/old runs/new
```

A few findings in each game are normal, such as a goal that gives way to a
fight. The check reads the step in the log lines of the state changes, so it
does not work on logs without it.

## Duels

`duel.py` plays a duel scenario between two robots in both directions and
prints the deaths of each robot and the bases that each holds at the end.
It also prints the mean difference per game between robot A and robot B of
the bases at the end, and of the bases and the pillboxes held over the whole
game, each with its standard error. For defence, it prints the bases and the
pillboxes that each robot loses per game, and the share of the time in
which a live pillbox of a base's owner stands within 8.5 tiles of the base
(`gamestats.py` reads these from the events):

```bash
Simulator/duel.py --a "path/to/new.xbolorobot" --b "path/to/old.xbolorobot" --seeds 128
```

The second player of a duel tends to hold more bases, so compare robots only
in both directions. The bases at the end of one duel vary much: in 64 duels
the standard error of the difference is about 0.67 bases per game. The
bases held over the game vary less: in 256 duels, 128 seeds in each
direction, the standard error is about 0.18. A change can help against one
robot and hurt against another, so try a change against more than one
earlier robot. `--first-seed` gives other seeds for a second test.

`ffa.py` plays four-player games. On each seed it plays one game with
robot A and one with robot B as the first player, each time against three B
robots, and prints the mean difference of the first player's bases and
pillboxes held, and of the bases that it loses, with the standard errors,
and the pillbox cover of its bases:

```bash
Simulator/ffa.py --a "path/to/new.xbolorobot" --b "path/to/old.xbolorobot" --seeds 64
```

The duels are tournament games, from the scenario. `--game-type` plays
another game type. The tool deletes the trace of each duel, because 256
traces take about 1.6 GB. `--keep-traces` keeps them.

## Decisions and branch trials

With the environment variable `XBDECISIONS=1`, Travis
records each goal that it chooses, and the simulator writes the record to
`events.jsonl` as a `decision` event. A record holds the chosen goal and
the rule of the scan that chose it, the other goals (neutral and enemy
bases, pillboxes, refuel bases and enemy tanks) with the costs that the
brain gives them, and the situation: stocks, tank tile, builder, minute, the
bases and pillboxes of each side, the nearest enemy tank and whether it
hunts the tank. The records do not change play: 32 duels with and without
them gave the same trace hashes.

`decisions.py` reads the records of a set of games, such as the output
folder of `duel.py`. It prints how often the robot chooses each kind of
goal, by minute and by situation, and the rules that choose them. With
`--table FILE` it also writes one row per decision as tab-separated values.

```bash
XBDECISIONS=1 Simulator/duel.py --vary-starts --seeds 16 --scenario Simulator/Scenarios/everard-duel-long.json \
    --game-type tournament --out runs/decisions
Simulator/decisions.py runs/decisions --table runs/decisions.tsv
```

With one robot on both sides, the “ab” and “ba” duels of a seed are the same
game, so count only one of them.

A game is deterministic, so a game that runs again with the same seed
reaches each decision in the same situation. `branch.py` replays recorded
games to chosen decisions between two minutes of the game, and plays the
robot's own goal and up to two other goals from each. The environment
variable `XBFORCEGOAL=tick:kind:target` makes the robot take another goal
at a game tick (kinds `base`, `pill` and `refuel`); the simulator removes it
for the opponents. Each branch scores pillbox takes minus losses, plus the
armour shot off pillboxes divided by 15, minus half a point for each death,
over `--window` ticks. A forced goal counts only when the robot keeps it
for `--min-hold` ticks. `--null` also forces the robot's own goal again, to
show what a new path plan alone changes.

```bash
Simulator/branch.py --sim path/to/xbolo-sim --robot path/to/robot --runs runs/decisions \
    --points 20 --out runs/branches
```

One branch of 2 minutes from minutes 3 to 10 takes 10 to 24 seconds with 18 jobs, most of
it the replay to the decision.

## Drills and play styles

A robot duel against a copy of the robot seldom creates the situation that
a strategy is for, so a level duel does not show that a change does
nothing. A drill is a scenario in `Drills/` that creates one situation many
times. `versus.py` plays a candidate robot and a baseline robot against the
same opponent, on the same seeds and in both seats, and prints the mean
difference per game between them, with its standard error:

```bash
Simulator/versus.py --sim SIM --a "path/to/new.xbolorobot" --b "path/to/old.xbolorobot" \
    --opponent "path/to/old.xbolorobot" --style standard --scenario Simulator/Drills/supply.json --seeds 64
```

The measures are the defended bases, the pillboxes and the bases held over
the game, the bases and pillboxes lost, the deaths of each side, the shells
that the opponent draws from its bases, and the shells in the defended bases
of each side over the game, its reserve (`gamestats.py`).

- `Drills/supply.json`: each side starts next to a home base of its own, and
  the opponent has two more bases. Neutral bases lie between them. Use it
  for changes that cut the supply of the opponent.
- `Drills/defended-supply.json`: each side starts next to a home base that
  two of its own pillboxes cover, and five neutral bases without pillboxes
  lie between the homes. Use it for changes that attack or defend a
  defended supply. Tanks respawn at eight starts around the coast. With
  `brain` on both sides, neither home base ever fell, while the open bases
  changed hands about 38 times a game.

- `Drills/jail.json` and `Drills/jail-ring.json`: the simulator kills the
  robot's builder at 3 seconds, and once the tank is 3 tiles away it builds
  a wall on the tile where the new builder lands (`jail`), or on every tile
  next to it (`jail-ring`). A builder there cannot get back to its tank.
  Run them with `xbolo-sim --scenario`: `builderHomes` in the summary is 1
  when the robot opened a way in time, and 0 when the builder stays there.
- `Drills/moat.json`: the robot starts on its base, which two of its
  pillboxes cover, 4 tiles west of a river, with a still target tank far
  away. Use it for the moat: the brain logs each moat mine, each shot and
  each tile dug.

- `Drills/cover.json`: the robot starts on its base, which two of its
  pillboxes cover. Walls stand 2 to 3 tiles from one pillbox, with open
  ground behind them, as an attacker builds them. A still target tank
  stands far away. Use it for the rule that shoots such walls and mines the
  rubble: the brain logs each wall and each mine.

- `Drills/intruder.json`: as `defended-supply.json`, with a pillbox of the
  opponent 4 tiles from the robot's home base, inside its fort. Use it for
  the work against an enemy pillbox in the home: the time until that pillbox
  falls, and the pillboxes that the robot keeps. The robot starts with too few
  shells for a full pillbox, so it must refuel near the opponent first.

- `Drills/busy-enemy.json`: a 30-minute game on a larger map. The robot's
  home base is on the west, and the opponent's home base is near the middle.
  Two pillboxes of its owner cover each home. Five open bases lie on the
  robot's side, more than 20 tiles from the opponent's home, and eight lie
  east of the opponent's home, where it goes to conquer. Use it with
  `--seats first`, because the map gives player 0 the role of the robot that
  attacks the home of a busy enemy.

`--seats first` plays only the games in which the robots under test are
player 0. `versus.py` leaves out a seed and seat in which a game of either robot
stopped early, and names them. The engine can stop a game with the
assertion `dir < k2Pif` in `sendclhittank` (`client.c`).

`--style` sets the play style of the opponent (`PlayStyle.swift`), through
the environment variable `XBSTYLE` of the opponent process (the simulator
replaces it with `XBOPPONENTSTYLE`). The style `fortifier` always builds
forts against opponents, takes pillboxes for its fort from up to 25 tiles,
and gets trees while no enemy tank is in sight. The standard style is the robot as it ships. In
30-minute duels on Everard Island the fortifier covered its bases with a
pillbox only 0 to 30% of the time, so it is not yet much stronger at
defence than the standard robot.

The style `thief` takes three neutral bases to refuel on and leaves hostile
bases alone. It waits out of range of damaged hostile pillboxes, and takes
those with 7 armour or less. `thief.py` plays robots against it on Everard
Island and compares them on the same seeds:

```sh
Simulator/thief.py --sim path/to/xbolo-sim --thief "path/to/new.xbolorobot" \
    --seeds 64 old="path/to/old.xbolorobot" new="path/to/new.xbolorobot"
```

Use it for changes that leave a weak pillbox standing for longer or for less
time. A duel of two standard robots does not show the cost, because neither
one steals. A game of 30 minutes takes some minutes to play.

## Arena

`arena.py` plays many short fights between two robots and prints the wins of
robot A with the standard error. A fight is a pair of games on the same map and
the same starts, one with A as the first player and one with B as the first
player. In each game, the two robots spawn on foot in a walled square of 30 by
30 tiles, 4 to 6.4 tiles apart (a robot starts a fight within 6.5 tiles), at
random headings. In a varied fight, the default, each tank starts with its own
armour (15 to 40) and shells (8 to 40), and half of the tanks start moving
(the scenario field `stocks`). `--plain` starts both tanks still with full
stocks. The game ends at the first death, or after 2500 ticks (50 seconds).
The four layouts are `grass` (open grass), `cover` (lines of forest and
walls), `road` (a cross of road over grass) and `mixed` (patches of swamp,
rubble, craters and forest, and lengths of road). A seed gives the same
layout, positions, headings and stocks.

The tool also prints a scorecard of each robot from both seats: its wins, its
aim (hits per shell), the hits that it takes per game, its evasion (the share
of the enemy's shells that miss it), the seconds that it needs to win, the
armour that it keeps after a win, its movement on slow ground and in forest,
and the deaths of its builder. The summary of each player gives the deaths
of its builder (`builderDeaths`), and the summary of an opponent gives its
movement on each class of terrain (`movingTicks`) too.

```bash
Simulator/arena.py --sim path/to/xbolo-sim --a "path/to/new.xbolorobot" --b "path/to/old.xbolorobot" --fights 300
```

The score of A is 1 for a win, 0.5 for a draw (both tanks die on the same tick)
or a timeout, and 0 for a loss, averaged over the two games of a fight. The
standard error counts fights. The tool also prints the shells, the hits and the
time of the fights. `--report` keeps the traces and prints how the first robot
of each game fights: the time to the first shot, the distance, the speed, and
how many of the hits on it land while it turns. `--min-distance`,
`--max-distance` and `--magnet` change the distance of the start. With
`--magnet` a neutral base stands between the robots, so they drive towards
each other from farther away. A robot that sits on the base cannot be shot,
so such fights often end without a fight.

Two copies of the same robot give exactly 0.5 with 0 error: the game is
deterministic and the two games of a fight are mirror images.

A robot that was built with `Simulator/build-tuning.sh` (the compilation
condition `FIGHT_TUNING`) reads the constants of its fight controller from the
JSON file that the variable `XBFIGHTPARAMS` names. `arena.py --a-params` and
`--b-params` set it for A and for B (the simulator gives the opponent the
file that `XBOPPONENTFIGHTPARAMS` names). `tune-fight.py` searches for the
constants with a separable CMA-ES: each candidate plays 240 fights against a
fixed robot, and a new generation plays new fights.

```bash
Simulator/build-tuning.sh /tmp/xbolo-tuning
Simulator/tune-fight.py --sim /tmp/xbolo-tuning/Build/Products/Release/xbolo-sim \
    --robot "/tmp/xbolo-tuning/Build/Products/Release/Travis.xbolorobot" \
    --opponent "path/to/old.xbolorobot" --out /tmp/tune
```

A tuning robot fights with a learned network instead when the variable
`XBFIGHTNET` names the JSON file of the network (`XBOPPONENTFIGHTNET` for the
opponent, and `arena.py --a-net` and `--b-net`). The network adds its outputs
to the choice of the classical controller, so a network whose output layer is
all 0 fights exactly like the classical controller. `train-fighter.py` trains
the network with an evolution strategy: each generation plays mirrored pairs
of random changes to the network in arena fights against a pool of opponents,
and steps towards the better changes. Give several opponents. A network that
always brakes wins every fight against the tuned classical controller, so one
opponent teaches one trick. Each `--self-play-every` generations, the current
network joins the pool, which keeps the last `--self-play-keep` of them. Each
check writes the scorecard of the network against the fixed opponents to
`checks.txt`. The network reads the terrain of 5 tiles around the tank, so a
network from before the terrain inputs does not fit the robot.

```bash
R="/tmp/xbolo-tuning/Build/Products/Release/Travis.xbolorobot"
Simulator/train-fighter.py --sim /tmp/xbolo-tuning/Build/Products/Release/xbolo-sim --robot "$R" \
    --params tuned.json --opponent "$R" --opponent "$R::tuned.json" \
    --opponent "$R::tuned.json::brake.json" --out /tmp/train
```

## Training logs and learned models

A tuning robot writes logs for the training of small models when these
variables name a file. In a name, `%PID%` stands for the number of the
process, so that the robots of one game, each in its own process, write their
own files.

| Variable | Log | Tool |
|---|---|---|
| `XBDANGERLOG` | Each tick with a live hostile pillbox near the tank, with each such pillbox, and each hit and death. | `train-danger.py` |
| `XBMOTIONLOG` | Each tick with an enemy tank in sight: its position, velocity, turn rate and the terrain ahead of it. | `train-motion.py` |
| `XBFLIGHTLOG` | Each tick on which an enemy tank hunts the tank: the advice of the rules for a fight or a retreat, the advice that the tank follows, and each death. | `train-flight.py` |

`train-danger.py` fits the chance that a pillbox shell hits the tank, for
what a path planner knows of a tile, and compares it with the hand-made curve
on held-out games. `PillHitModel.swift` holds its weights. The take parameter
`learnedHits` uses them in the danger of paths: 1 in the expected cost of hits
(with `hitCostPaths` 1), 2 for the fall of the danger with the distance.

`train-motion.py` fits where an enemy tank goes in the next 0.2 to 1.2
seconds, as offsets from a straight line or from the arc of the aim, by ridge
regression, and prints how often each prediction is within a tank radius of
the true position. `MotionModel.swift` holds its weights. The fight parameter
`learnedLead` aims with them.

With `XBFLIGHTEXPLORE` (a share such as 0.3), a tuning robot swaps a random
share of its choices between a fight and a retreat, for 3 seconds each. The
swaps make a controlled experiment: `train-flight.py` compares the swapped
choices with the others, fits a model of the deaths of both tanks within
`--horizon` seconds, and gives the value of each policy on held-out games by
inverse propensity.

`tune-targets.py` searches for the weights of the choice of bases, pillboxes
and refuel bases with the separable CMA-ES of `tune-fight.py`. Each candidate
plays duels in both seats against the robot with the values of the normal
build, and its fitness is its lead in pillboxes held over the game (counted
twice) and bases held over the game. The simulator gives the opponent the take
parameters that `XBOPPONENTTAKEPARAMS` names, in place of `XBTAKEPARAMS`.

## Shooting range

`range.py` measures how well a robot shoots. Each game puts the robot and a
target tank in the walled square of the arena, 4 to 6.4 tiles apart. The
simulator drives the target itself (the scenario field `opponentScript`,
`pattern:speed`): still, straight (it turns left away from walls), circle or
zigzag, at a set speed, and the target never fires. For each pattern and
speed, the tool prints the share of the robot's shells that hit, the share of
the games with a kill, the seconds to the kill and the shells for each kill.
`--params` and `--net` set the fight values or the network of a robot built
for tuning.

With `--builders`, the range measures shots at builders. The target tank
stands still 9 to 9.5 tiles from the robot, out of the reach of a fight
(the pattern `builder:reach`). Its builder builds road, one tile on each
trip, `reach` tiles from the tank, between the tanks, and the simulator gives
the target the trees for it. For each reach, the tool prints the builder
deaths, the deaths per minute, the robot's shells for each death, and the
share of the games with one.

With `--workers`, the range is a worker arena on the `mixed` layout of the
arena. The target tank stands still 9 to 9.5 tiles from the robot, and its
builder goes on random jobs up to 7 tiles from it (the pattern
`worker:reach`): trees from forest, and road on swamp, craters and rubble
first, and on grass only when it finds no such tile. In half of the games,
the robot's own builder goes for a tree every 6 seconds (the scenario field
`robotErrands`). For the games with and without errands, the tool prints the
builder deaths, the deaths per minute, the shells for each death, the deaths
by the terrain under the builder, the seconds per minute that the robot
stands to shoot builders, and the deaths of the robot's own builder.

With `--trap`, the range is the worker arena, but the target tank drives
away at 3 tiles a second while its new builder is in the air after a death
(the pattern `fleer:reach`), and the game goes on after a death. A new
builder lands on the tile where its tank was at the death. The tool prints
the builder deaths and landings, the new builders that never got back to
their tank, the new builders still on their landing tile 30 seconds after
the landing, and the robot's wall orders round a landing tile. A fleeing
target's builder often does not get home in any case, so compare the
builders still on the landing tile with those of a robot without the trap.

```bash
Simulator/range.py --sim path/to/xbolo-sim --robot "path/to/Travis.xbolorobot" --games 24
Simulator/range.py --sim path/to/xbolo-sim --robot "path/to/Travis.xbolorobot" --builders --ticks 3000
Simulator/range.py --sim path/to/xbolo-sim --robot "path/to/Travis.xbolorobot" --workers --ticks 3000
Simulator/range.py --sim path/to/xbolo-sim --robot "path/to/Travis.xbolorobot" --trap --ticks 9000
```

## Take range

`take-range.py` measures how fast and how cheaply a robot takes neutral
pillboxes. Each game is short and alone: a start next to a base, open grass,
and pillboxes in a place that the seed chooses. The setups are `open` (one
pillbox 14 to 22 tiles from the base), `near` (one pillbox 9 to 12 tiles
away), `forest` (one pillbox with a block of forest near it) and `pair` (two
pillboxes 3 to 5 tiles apart, which cover each other). For each setup, the
tool prints the share of games with every pillbox taken, and for those
takes the median and mean seconds from the first entry into a pillbox's
range to the last capture, the armour lost, the deaths and the shells fired.
`--params` sets the values of `Parameters` of a robot built for
tuning, `--carry` gives the tank pillboxes at the start, and `--keep` keeps
the traces and logs.

```bash
Simulator/take-range.py --sim path/to/xbolo-sim --robot "path/to/Travis.xbolorobot" --seeds 24
```

## Everard take range

`everard-range.py` measures how fast and how cheaply a robot takes each
pillbox of a real map, Everard Island unless `--map` names another. Each
game is 10 minutes alone on a copy of the map in which the player owns every
other pillbox and every base, and one pillbox is neutral. The tank starts on
the nearest friendly base out of the pillbox's range. For each pillbox the
tool prints the share of games in which the robot took it, and for those
takes the median seconds from the first entry into its range to the
capture, the armour lost, the hits, the deaths, the shells fired and the
wall plans. For each sortie of the attacking tank into the range it also
prints the median seconds to the first shot, the mean armour lost before
it, and the sorties per game. `--pills` chooses pillboxes. `--carry` puts
the pillboxes furthest from the target in the tank at the start, and
`--params` and `--keep` work as in the take range.

```bash
Simulator/everard-range.py --sim path/to/xbolo-sim --robot "path/to/Travis.xbolorobot" --seeds 6
```

## Attack lanes

`lane-count.py` finds, for each pillbox of a .bmap map (Everard Island
unless `--map` names another), the bearings of an open attack lane: a strip
3 tiles wide from 9.5 to 5 tiles out, with room beside its inner end for a
full-speed turn, all on grass, road or bases. For the cheapest bearing it
prints the road, the trees and the walls that open the lane, and the other
pillboxes in range of its waiting point. `--show N` draws the lane of
pillbox N.

```bash
Simulator/lane-count.py
```

## Take pass arena

`take-pass-arena.py` plays short takes of one pillbox on open grass or road,
with a friendly base near, for the pass controller (`NeuralTakePass`). The
seed varies the approach bearing, the armour and the heat of the pillbox,
and the armour and the shells of the tank. An episode ends when the
pillbox has 0 armour (the scenario key `endOnPillDeath`), when the tank
dies, or after 2 minutes. The scenario key `pillStocks` gives the armour
and the fire interval of each pillbox. With a tuning build, `--params`
gives the take parameters (`takeNet` 1 for the pass controller,
`openLaneWalls` 0 for no walls) and `--net` the pass network.
`train-take-pass.py` trains the pass network there with the evolution
strategy of `train-fighter.py`.

```bash
Simulator/take-pass-arena.py --sim path/to/xbolo-sim --robot "path/to/Travis.xbolorobot" \
    --params pass.json --episodes 192
Simulator/train-take-pass.py --sim path/to/xbolo-sim --robot "path/to/Travis.xbolorobot" \
    --params pass.json --out /tmp/take-pass --generations 100
```

## Driving report

`drive-report.py` reads the traces and events of runs and prints how the
robot drives: the distance, the speed on straight runs more than 4 tiles from
the goal as a share of the top speed on the terrain under the tank, the share
of those ticks with the brake key, the share of moving ticks with a turn key,
the turns the other way within half a second (wobble) per 10 tiles, the
changes of heading per 10 tiles on land (each is a kink in the track of the
tank, which moves only along its 16 headings), the mean distance from the
planned path, and the ticks for each tile.

```bash
Simulator/run-scenarios.py --out /tmp/drive --only road-straight diagonal-grass corridor-turns
Simulator/drive-report.py /tmp/drive/*
```

## Results

`Results/` keeps the saved results of the robot after each main change, for
`--compare`. The files that start with `islands-` are for `Islands/`.
