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
echo "open -n \"$products/XBolo.app\" --args -GSRobotsDir \"$products\""
