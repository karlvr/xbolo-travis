# Brain Development Plan

## Done

1. **Foundation.** World model, A* paths, steering, aiming, shell dodging and
   stuck detection, in `Standard Autopilot/Foundation`.
2. **Base Collector brain.** Captures bases, explores, refuels and keeps out
   of danger.
3. **Simulator.** `xbolo-sim`, scenarios and random islands, to test each
   change against the last.
4. **Robot interface version 3.** What a player sees, as exact numbers.
5. **Pillboxes, walls and the builder.** Sorties against pillboxes, paths
   through walls, and captured pillboxes put down around bases.
6. **Opponents and islands.** Several robots in one simulated game, tank
   fights, paths with boats to other islands, and boats built on rivers.
7. **Duel statistics.** 256 duels in 4 minutes, the bases held over the game
   with standard errors, the source of each hit, and the faster risk
   profile for games with opponents that these showed.
8. **Tournament games.** The simulator plays open, tournament and strict
   games. Duels are tournament games, because most people play them.
9. **Roads and trees.** The builder gets trees while the tank drives past
   forest, builds roads and bridges on the slow tiles that the tank crosses
   most, and keeps pillboxes off the tiles that the tank uses.
10. **Robot players.** `xbolo-brain` joins a game over the network as a
    robot player. The Robots menu of the app adds robot players to the
    current game, and each one records its game.
11. **Forts and sieges.** With opponents, the brain builds a fort around
    its best group of bases and makes friendly pillboxes fire fast at an
    enemy tank. It attacks an enemy's pillbox that guards a hostile base,
    refuels before it explores when it is out of shells, picks up dead
    pillboxes near it first, and fetches a builder that cannot walk back.
12. **Wall takes.** A wall or a carried pillbox next to the pillbox stops
    its shells while the tank fires past it.

[ARCHITECTURE.md](ARCHITECTURE.md) describes the brain, and
[PROGRESS.md](PROGRESS.md) gives the results and the open problems.

## Parked work (2026-11-29)

The brain work paused on 2026-11-29. Do these steps before the list under
Next.

1. **Fight arena and a tuned classical fighter.** Done: the fight
   controllers, the arena and the tuner are on the brain branch. The tuned
   values won about 90% of arena fights but did not hold more bases in full
   games, so the robot keeps the old values (see PROGRESS.md).
2. **A learned fighter.** `train-fighter.py` trains the network of
   `NeuralFightController` in the arena with an evolution strategy in plain
   Python, against a pool of opponents. Check each trained network in full
   games, because an arena gain did not carry over to bases for the tuned
   values. If the gain does not carry over, make the arena closer to the
   game: starts with less armour and fewer shells, a base or a pillbox
   nearby, and fights that the brain starts and ends. Ship a network as a
   resource of the robot only after it holds more bases. Install PyTorch
   only for gradient methods, such as a network that copies recorded moves.
3. **Straighter steering.** Done in part: for plain travel, the tank keeps
   its heading within a path tolerance (see PROGRESS.md). Near walls the
   tank still changes heading often, and a narrow tolerance there did not
   help.
4. **Shots at enemy builders.** Done: see PROGRESS.md. Open: the robot
   killed no builder in forest in the worker arena, because forest stops
   shells and the builder was in forest for only 4% of the aiming time.
   The tank now drives to meet its own builder along its path (see
   PROGRESS.md).
5. **Cover cleared by pillboxes.** When no firing spot can see a pillbox,
   stand behind the cover on the line of fire of an enemy or neutral
   pillbox, in its range and out of forest. Its shells clear the cover and
   save the tank's own shells: one shell turns forest into grass, and a
   wall takes 5 shells. An angry pillbox clears faster. Each hit halves its
   interval to at least 6 ticks, and it cools by 1 tick each 32 ticks. A
   calm pillbox (100 ticks) clears a wall in about 10 s, and after 3 hits
   (about 12 ticks) in about 1.2 s. Use the heat model of the brain to
   predict the time. When the cover is gone, the angry pillbox also hits
   the tank fast, so move or attack at once.
6. **Forest cuts for firing spots.** The builder cuts forest (4 trees a
   tile) to open a firing spot.
7. **Pillboxes on water.** Never attack from a boat: any hit sets the boat
   to 0, and a tank without a boat crawls on river and drowns at sea. Build
   a bridge (road on river, 2 trees a tile, not on sea) on the line of fire,
   2 to 3 tiles wide. A hit knocks the tank back 0.5 to 1 tile, away from
   the pillbox, so a bridge on that line keeps the tank on it. The bridge
   must reach a firing spot within about 7 tiles of the pillbox. At a width
   of 3 tiles, it costs about 6 trees for each tile of length.
8. **Friendly pillboxes on Training Barrage.** The robots graze the
   pillboxes that protect their own bases and destroy them.
9. **Open checks.** The scenario `everard-duel` with seed 4 sometimes has 6
   deaths, over its limit of 5. The fix of the explore loop has no test in
   a game against a person yet.

## Defence first (from the user, 2026-11-29)

A base is only the player's own when its pillboxes defend it. A base without
a pillbox falls to any tank with half a load of shells, so holding it counts
little. A good player values a balance of bases and pillboxes, protects the
bases that it defends, and grows the defended area outwards. In a game on
2026-11-29, the user and the robot traded one base 12 times in 11 minutes.
In tournament duels, a pillbox of the owner covers a base about 2% of the
time, and each robot takes about 0.2 pillboxes per game.

The priorities, from the first:

1. **Protect the defended bases.** A defended base has a live friendly
   pillbox in range. Go to a defended base or its pillbox when a visible
   enemy tank threatens it, and fight from there. When an enemy destroys a
   friendly pillbox at a known place, catch the tank that carries it away,
   or pick the pillbox up when that tank dies in the capture.
2. **Grow the defended area.** Take pillboxes, the nearest and cheapest
   first, and put them at the friendly base next to the defended area that
   needs one most, so that the area grows outwards in one piece.
3. **Take enemy bases away, first those near the defended area.** An enemy
   base near the defended area is where the enemy refuels to attack it.
4. **Undefended bases come last.** Take them for their stocks and as the
   next bases to defend, but do not defend them or take them back under
   fire.

Judge each change first by the defended bases held over the game
(`duel.py`, `ffa.py`), then by the pillboxes held, then by all bases held.

What the tests showed so far (2026-12-19):

- Three orders of goals that put pillboxes before bases raised the
  defended bases held (up to +0.48 per game in open duels) and the
  pillbox cover of bases (up to 30% of the time), but every one held
  fewer bases than the robot before (-0.5 to -4.0 per game in duels), and
  two of them died twice as often, from sieges while an enemy tank hunted
  the tank. Against a robot that races for bases, time on pillboxes costs
  bases, and a pillbox costs much in a duel.
- On the order of the robot before, one idea at a time: the defence of
  defended bases and friendly pillboxes (priority 1, in part) and a
  preference for hostile bases near the player's area (priority 3) are on
  the brain branch. In robot duels they make no measurable difference,
  because a pillbox covers a friendly base only 3 to 5% of the time, so
  they rarely act. A pillbox near a friendly base in place of a far hostile
  base, while no enemy tank is about (priority 2), cost 0.5 to 0.9 bases
  per game and is not on the branch.
- The next step for defence is cheaper pillboxes: the defended area cannot
  grow while a pillbox costs a sortie that a hunting enemy tank punishes.
  Getting destroyed pillboxes back (priority 1) is not built yet.

## Next

1. **Learn from games against people.** Read the recordings of robot
   players in games against people, and fix what they show. In one game
   the person took a pillbox in the first minute, put a pillbox next to
   each base just captured, and carried pillboxes forward to cover attacks
   on the robots' bases.
2. **Opponents with different goals.** Duels between versions of one brain
   share its blind spots. Test each change against a pool: a racer that
   takes only bases, and a fortifier that takes pillboxes for forts. Test
   four-player games too, because more players leave more bases in the
   range of neutral pillboxes.
3. **Unfinished targets.** Done: a weakened hostile base and a damaged
   pillbox cost less in the choice of a target. After a refuel or a respawn, go back to a
   pillbox or a base that the tank damaged while that is still worth it. A
   neutral pillbox never repairs itself, and a base gets 1 armour back each
   600/n ticks. The interface does not show the armour of a hostile base,
   so estimate it from the tank's own hits.
4. **Refuelling bases of enemies.** Tried and level in robot duels (see
   PROGRESS.md). Test it again against opponents with different goals. In a tournament game a tank spawns with
   few shells, so its bases are its supply. Take or drain the bases that an
   enemy refuels on: 18 hits empty a full base, and it needs minutes to
   fill again.
5. **Carried pillboxes.** Done in part: a tank with pillboxes to put down
   fights only when it must. Open: fight an enemy tank that carries pillboxes: it
   drops them when it dies. While our tank carries pillboxes, avoid fights
   and prefer forest.
6. **Builders.** Shoot an enemy builder, above all one that works on a
   tile near a base: a shell kills a builder where it explodes, and the
   builder drops the pillbox that it carries. Protect our own builder: check
   the whole walk for pillbox cover, not only its end. In 256 duels each
   robot lost its builder in about 1 game of 10.
7. **Pillbox take speed runs.** `trainingbarrage`, a practice map from the
   Mac archive, has 10 take setups with the walls and the standing spot
   given. Time each take, and compare the takes of the guides: the
   Hardliner's two passes with a short wait, and a firing spot on road,
   where the tank turns and drives fastest. The builder can put road on a
   slow firing spot while the tank waits.
8. **Slow ground around a fort (from the user, 2026-12-20).** The take
   range shows how much slow ground costs an attacker: with swamp around a
   pillbox, a take without roads failed in 15 of 24 games and cost 79
   armour. A fort can use this. Leave swamp, craters and rubble on the
   approaches to the fort's pillboxes, or make them, so that an attacker is
   slow in their range. Keep road lanes of the robot's own, so that the
   tank and the builder can still get back in fast, above all to repair
   the pillboxes. A builder can repair a friendly pillbox even after its
   armour is 0, while the pillbox is still the robot's.
9. **Take tactics with judgement (from the user, 2026-12-20).** The brain
   should choose among its tactics by the situation. One example is a wall
   against a live pillbox so that the tank can pick up a dead one in its
   reach. Without an enemy near, the wall is worth a builder trip. With an
   enemy tank coming, the tank grabs the dead pillbox at once. Another is
   to repair a carried pillbox used as a block after it dies, instead of
   a new wall: it stops 15 shells again.
10. **Let pillboxes do the shooting (from the user, 2026-12-20).**
    - **Make a firing spot.** When a pillbox has no firing spot, shoot out
      walls or build road to make one. To save shells, stand on the far
      side of a wall and let the pillbox shoot the wall out. A pillbox that
      has taken a few hits fires faster, so it clears the wall faster.
    - **One pillbox against another.** When two pillboxes stand in a line,
      an angry one can shoot out the other one. Place the robot's own
      pillboxes so that no enemy can line them up like this, but close
      enough to cover each other.
11. **Walls.** Build a wall between a neutral pillbox and a friendly base,
   so that the base is safe to refuel on. Then walls and mines around
   forts: the craters slow a tank that comes to take a pillbox.
12. **Trees.** Clear the forests near an enemy's bases: a tournament tank
   spawns without trees, so this slows its boats and pillboxes, and the
   enemy comes for trees where forest is left. A tank without shells can do
   it, and so can a tank with them. Trees grow back over time.
13. **A tank without bases or shells.** Take a base that has just changed
    hands, which keeps almost no armour for some seconds, pick up dead
    pillboxes, wait in forest near contested bases, and build roads to enemy
    pillboxes and walls in front of enemy bases.
14. **Shorter retreats.** A retreat and the refuel after it take about 36%
   of a duel. A better choice of the base to refuel on can cut that.
15. **Pillbox heat and targets.** A hit on a base also heats its owner's
   pillboxes within 8 tiles, and the estimate does not include that. A
   pillbox fires only at the nearest hostile tank, so a tank behind an
   enemy is safe from it.
16. **Death spots.** Paths avoid the places of the last 8 deaths, also
    after a death in a tank fight, where the place is not dangerous. Test
    them without fight deaths, with an expiry, or not at all.
17. **Better tank fights.** The fight settings make no clear difference,
    and turns to dodge shells did not help. Choose when to fight on from the
    hits that the tank gave.
18. **A learned part.** When hand-written rules for tank fights stop
    improving, train a small policy for them in duels in the simulator, and
    keep the classical brain for paths and goals.

## Rules for brain work

- Run the scenarios and the islands before and after each change, and save
  the results in `Simulator/Results` after each main change. After each main
  change, run `Simulator/benchmark.py` and save its results too.
- When a change helps one scenario and hurts another, look at the traces of
  both before you choose.
- Judge a change in duels on 256 tournament games with the bases held over
  the game. When the difference is less than about 0.4 bases per game, play
  256 more games on other seeds before you choose.
- Test a change against robots with other goals and in four-player games,
  not only against the robot before it.
- A robot gets only what a player sees. The simulator may record more, for
  tests.
