#!/bin/bash
#
# Plays 30-minute duels of one robot against each opponent of a fixed pool
# on Everard Island, and prints the result against each opponent.
#
# The opponents are the robot of a tuning build (Simulator/build-tuning.sh)
# with the parameters of a file in Simulator/Pool, or with a play style
# (PlayStyle.swift). No opponent changes the rules of the game.
#
# Usage: Simulator/pool.sh POOL_BUILD OUT A_PARAMS.json [SEEDS] [A_BUILD]
#   POOL_BUILD  a folder with xbolo-sim and the tuning robot of the opponents
#   OUT         the folder for the runs, one folder for each opponent
#   A_PARAMS    the take parameters of robot A ({} for none)
#   SEEDS       the number of seeds (default 32; each seed plays both sides)
#   A_BUILD     the folder with the robot A (default: POOL_BUILD)
#
set -euo pipefail
cd "$(dirname "$0")/.."
pool="$1"; out="$2"; a_params="$3"; seeds="${4:-32}"; a_build="${5:-$1}"
for entry in standard:standard pillfirst:standard raider:standard standard:fortifier standard:thief standard:hunter; do
	params="${entry%%:*}"; style="${entry##*:}"
	name="$params"; [ "$style" != standard ] && name="$style"
	echo "== against $name"
	python3 Simulator/duel.py --vary-starts --sim "$pool/xbolo-sim" \
		--a "$a_build/Standard Autopilot.xbolorobot" --b "$pool/Standard Autopilot.xbolorobot" \
		--a-env "XBTAKEPARAMS=$a_params" --a-env XBSTYLE=standard \
		--b-env "XBTAKEPARAMS=Simulator/Pool/$params.json" --b-env "XBSTYLE=$style" \
		--seeds "$seeds" --scenario Simulator/Scenarios/everard-duel-long.json --game-type tournament \
		--out "$out/$name" | grep "deaths\|held"
done
