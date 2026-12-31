#!/bin/bash
#
# Builds the game and Travis for a play-test, and prints the command that
# starts the game with Travis in its Robots menu.
#
# Usage: Simulator/build-play.sh [BUILD_FOLDER]
#
set -euo pipefail
cd "$(dirname "$0")/.."

folder="${1:-build/play}"
Simulator/game.sh
xcodebuild -project Travis.xcodeproj -scheme Play -configuration Debug -derivedDataPath "$folder" DEBUG_INFORMATION_FORMAT=dwarf build -quiet >&2
products="$(cd "$folder" && pwd)/Build/Products/Debug"
# The log of a Travis that drives the player's own tank goes to standard error.
logs="$(cd "$folder" && pwd)/logs"
mkdir -p "$logs"
echo "open -n --stderr \"$logs/\$(date +%Y-%m-%d-%H.%M.%S).log\" \"$products/XBolo.app\" --args -GSRobotsDir \"$products\""
