#!/bin/bash
#
# Links the folder of the game as `game` in this repository, and generates the
# Xcode projects of both. The game is the folder in XBOLO_GAME, or `xbolo` next
# to this repository. Prints a warning on stderr when the parts of the game
# that a simulated game depends on differ from the commit in GAME_VERSION.
#
set -euo pipefail
cd "$(dirname "$0")/.."

# In a worktree, `xbolo` is next to the main checkout.
main="$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")"
folder="${XBOLO_GAME:-$main/../xbolo}"
if [ ! -f "$folder/BoloKit/GSRobotExternal.h" ]; then
	echo "The game is not at $folder. Clone it there, or set XBOLO_GAME." >&2
	exit 1
fi
folder="$(cd "$folder" && pwd)"
[ "$(readlink game || true)" = "$folder" ] || ln -sfn "$folder" game

version="$(cat GAME_VERSION)"
if ! git -C "$folder" diff --quiet "$version" -- '*.c' '*.h' '*.m' BoloKit 'Shared/Resources/*.bmap' 2> /dev/null; then
	echo "warning: the game at $folder differs from GAME_VERSION ($version)" >&2
fi

(cd "$folder" && mise exec -- xcodegen generate > /dev/null)
mise exec -- xcodegen generate > /dev/null
