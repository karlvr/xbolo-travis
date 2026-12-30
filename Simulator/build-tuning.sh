#!/bin/bash
#
# Builds the simulator and Travis in the Release configuration with the
# compilation condition FIGHT_TUNING, in a separate build folder. A robot
# built this way reads the constants of its fight controller from the JSON
# file that the environment variable XBFIGHTPARAMS names (see
# FightParameters.swift), and its take parameters from the file that
# XBTAKEPARAMS names. Prints the path of xbolo-sim.
#
# Usage: Simulator/build-tuning.sh [BUILD_FOLDER]
#
set -euo pipefail
cd "$(dirname "$0")/.."

folder="${1:-build/tuning}"
Simulator/game.sh
xcodebuild -project Travis.xcodeproj -scheme Simulator -configuration Release -derivedDataPath "$folder" \
	SWIFT_ACTIVE_COMPILATION_CONDITIONS=FIGHT_TUNING DEBUG_INFORMATION_FORMAT=dwarf build -quiet >&2
echo "$(cd "$folder" && pwd)/Build/Products/Release/xbolo-sim"
