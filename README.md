# Travis

Travis is a robot player for [XBolo](https://github.com/karlvr/xbolo), a clone
of the tank game Bolo. He captures bases and pillboxes, builds walls, roads and
forts, and fights other tanks. He plays by the same rules and sees the same map
as a person.

## Build

You need Xcode, [mise](https://mise.jdx.dev), and the game in a folder called
`xbolo` next to this one. For another folder, set `XBOLO_GAME`.

```bash
Simulator/build.sh
```

To play against Travis, build the game with him and run the command that the
script prints. Then add him to a game from the Robots menu:

```bash
Simulator/build-play.sh
```

## Folders

| Folder | Content |
|---|---|
| `Travis` | The robot: `Foundation` has parts that any brain can use, and `Brains` makes the decisions. |
| `Simulator` | Scripts, drills and opponents that test and tune the robot, and saved results. |
| `Brain Docs` | The architecture, the robot interface, the plan, and a record of each experiment. |

## Versions of the game

`GAME_VERSION` has the commit of the game that the latest results used. The
build scripts print a warning when the engine, the robot interface or the maps
of your copy differ from it. Update the file when you move to a newer game,
because old and new results are then not comparable.

## History

Travis began as the Standard Autopilot in the repository of the game, and the
history here goes back to that robot, by C.W. Betts. The game keeps a small
robot with that name. Commit numbers in documents from before 30 December 2026
refer to the repository of the game.

The source code has an MIT License. See `LICENSE`.
