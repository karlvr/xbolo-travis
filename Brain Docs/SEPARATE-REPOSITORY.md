# Plan: move the brain to its own repository

Status, 30 December 2026: steps 1, 3 and 4 are done, and this is the new
repository. Of step 2, the tag and the old brain branches are open. Step 5, a
submodule in the game, and step 6 are open too.

What is different from the plan:

- The game is linked as `game` in this repository. `Simulator/game.sh` makes
  the link, and the project of Travis refers to the project of the game.
- The history has 271 commits, without the files of the simulator program.
- `GSRobotsDir` also works for the robot players of the Robots menu, so a
  play-test does not need Travis inside the app.
- Check: all 60 scenario runs and three 30-minute duels gave the same results as the last
  build in the repository of the game.

The robot gets the name **Travis**. “Standard Autopilot” was the name of the
autopilot that came with the original Bolo, so that name stays in the game, on
the small robot that `develop` already has.

## Goal

The game keeps a short, readable history. The brain keeps its own style: many
small commits, experiments that are off by default, and long result tables.
Each can be built and tested without waiting for the other.

## What goes where

| Brain repository | Game repository |
|---|---|
| `Standard Autopilot` as it is on `brain`, under the new name `Travis` | `BoloKit` (the robot interface) and `GSRobot` |
| `Brain Docs` | The engine: `client.c`, `server.c`, `bolo.c` and the others |
| From `Simulator`: the Python scripts, `Scenarios`, `Drills`, `Islands`, `Maps`, `Pool`, `Takes`, `Results` | From `Simulator`: `main.m`, `SimImage`, `SimScenario`, `build.sh` (the program `xbolo-sim`) |
| `build-tuning.sh`, `pool.sh` | `Brain Client` (the program `xbolo-brain`) and the Robots menu |

The simulator program stays with the game because it compiles the engine and
uses its internals. A change of the engine can break it, and that must show in
the game repository. `Simulator/README.md` is split between the two.

## How the two repositories connect

**The brain finds the game in a folder next to it.** The scripts use the
environment variable `XBOLO_GAME`, or `../xbolo` when it is not set. A file
`GAME_VERSION` in the brain repository records the commit of the game that the
last results used. The build prints a warning when the folder has another
commit.

I first suggested a git submodule for this. A folder is better: the game also
needs the robot, and two repositories that contain each other as submodules
make a recursive clone fetch each of them again and again. With a folder you
can also change the game and the brain at the same time.

**The game keeps its own Standard Autopilot.** It is a small robot that shows
how the interface works, and the game builds and tests with it alone. So the
game does not need the brain repository to build.

**The game can ship Travis as well.** For that it contains the brain as a
submodule, at a commit that you choose, and the app has both robots. Move the
submodule only when a version of Travis is good enough to ship.

**The interface has a version already.** `GS_ROBOT_CURRENT_INTERFACE_VERSION`
is 4, and the game refuses a robot that needs a newer one. Raise it with each
new robot ability.

## Play-tests

The app already has a setting for this, `GSRobotsDir`: it then loads robots
only from the folder that you give. So a play-test needs a new robot, not a new
app, and it does not matter whether another copy of the app is open:

    open -n XBolo.app --args -GSRobotsDir /path/to/brain/build

To check in step 4: that the robot players of the Robots menu use the same
folder.

## Steps

Each step leaves both sides working, and you can stop after any of them.

1. **Bring the game changes into `develop`.** 21 commits on `brain` change
   files outside the brain folders. They are game work: the robot interface,
   the simulator, robot players, the packaging, and the Bolo manual.
   - 7 of them also change brain files, so only the game part moves.
   - One only repaired an old rebase, and is folded into the commit that it
     repairs.
   - 48 commits changed the simulator program, most of them brain work. One
     more commit brings the program up to date instead.
   - The Standard Autopilot of `develop` does not change.
   - Check: `develop` builds the app, `xbolo-sim` and `xbolo-brain`.
2. **Finish open work and tag it.** Merge or drop the open brain branches and
   worktrees, because their history does not fit the new repository. Tag the
   last shared commit in both, `brain-split`.
3. **Create the brain repository with its history.** Export the three folders
   with `git fast-export`, then remove the simulator program from it in one
   commit. I tried the export in a scratch folder: 269 commits, 11 MB, and all
   three folders identical to `brain`. Add the licence and the names of the
   authors of the first robot: C.W. Betts wrote it, and it is MIT licensed.
4. **Rename the robot and make it build on its own.** Rename the folder, the
   target, the bundle and its identifier to Travis, and the default robot of the
   scripts. The Robots menu then calls the player “Travis 1” instead of
   “Autopilot 1”, which `RobotPlayers.swift` makes from the bundle name. Add a `project.yml` for the robot that
   uses `BoloKit` and `xbolo-sim` from the game folder. Change the two build
   scripts, and the map path in the six Everard scenarios.
   - Check: the scenarios pass, and 2 duels with a fixed seed give the same
     event files as before the split.
5. **Add Travis to the app**, if the app ships him: the brain as a submodule in
   `Travis`, and a target for it in `project.yml`. After step 1, `develop` has
   no brain folders to remove.
   - Check: the app, the DMG and its signature, and a game with a robot player.
6. **Switch over.** Move the notes that describe the brain work, start new
   sessions in the brain repository, and archive the `brain` branch. Keep it
   until a few weeks of work have gone well.

## Risks

- **Step 4 is the uncertain one.** I have not tried to build the robot against
  a game project in another folder. If it does not work well, the fallback is
  to build `BoloKit` and `xbolo-sim` in the game folder first and to link to
  the results.
- **A change to both needs two commits in the right order:** first the game,
  then the brain, then the submodule in the game. This was rare: 7 of 276
  commits changed both sides.
- **Old commit numbers stop working.** Commits get new numbers in the brain
  repository. The archived branch keeps the old ones readable.
- **Old results are hard to repeat.** An old brain needs the matching old game.
  `GAME_VERSION` solves this only from the split on.

## The lighter alternative

Keep one repository. Do step 1, keep `brain` as a long-lived branch, and squash
the brain into one commit in `develop` for each version that ships. The history
of the game stays short, and nothing in the build changes. The two styles still
share branches, worktrees and issues, and `brain` still needs a rebase each
time that `develop` moves.

Step 1 is the same for both, so it is a safe start.

## Decisions for you

1. The name of the repository, and whether it is public. My suggestion:
   `xbolo-travis`, public like the game.
2. Whether the app ships Travis (my suggestion) or only the Standard Autopilot.
   Without Travis in the app, step 5 falls away, and players put the robot in a
   folder themselves.
3. Whether `Results` moves too. It is a record of old runs, and the brain
   documents refer to it. My suggestion is yes.
