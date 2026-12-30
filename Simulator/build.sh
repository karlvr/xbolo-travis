#!/bin/bash
#
# Builds the simulator and Travis in the Release configuration, next to each
# other. Prints the path of xbolo-sim.
#
# Usage: Simulator/build.sh [BUILD_FOLDER]
#
set -euo pipefail
cd "$(dirname "$0")/.."

folder="${1:-build/release}"
Simulator/game.sh
xcodebuild -project Travis.xcodeproj -scheme Simulator -configuration Release -derivedDataPath "$folder" DEBUG_INFORMATION_FORMAT=dwarf build -quiet >&2
echo "$(cd "$folder" && pwd)/Build/Products/Release/xbolo-sim"
