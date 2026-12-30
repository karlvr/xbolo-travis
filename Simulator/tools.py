"""The paths and the build that the scripts in this folder share."""

import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
EVERARD = os.path.join(ROOT, "game", "Shared", "Resources", "Everard Island.bmap")


def build_sim():
    """Builds xbolo-sim and Travis with build.sh and returns the path of xbolo-sim."""
    out = subprocess.run([os.path.join(HERE, "build.sh")], capture_output=True, text=True)
    if out.returncode != 0:
        sys.exit("build failed:\n" + out.stdout + out.stderr)
    return out.stdout.strip().splitlines()[-1]


def default_robot(sim):
    """Returns the path of Travis next to the tool `sim`. Without --robot, the
    tool itself plays the Standard Autopilot of the game."""
    return os.path.join(os.path.dirname(os.path.abspath(sim)), "Travis.xbolorobot")
