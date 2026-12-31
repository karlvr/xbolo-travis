//
//  Parameters+Movement.swift
//  Travis
//
//  The parameters of paths and driving.
//

import Foundation

/// The cost of paths, above all the danger from pillboxes.
final class PathParameters {
    /// True when a tank that retreats with carried pillboxes takes a way through
    /// rivers where no pillbox and no enemy tank can fire at it for long.
    @Parameter var wadesWithPills = true
    /// The cost of a death on a path, in the time units of a road tile.
    @Parameter var deathCost: Float = 150
    /// True when a diagonal step of a path costs part of the speed of the two
    /// tiles at its corners.
    @Parameter var diagonalCorners = true
    /// True when a path counts a tile with a mine that the player sees as costly,
    /// so that the tank drives round it.
    @Parameter var avoidMines = true
    /// Above 0, the weight of pillbox fire on a path while one more hit kills the
    /// tank (less than 5 armour), in place of the weight from the armour. 0 turns
    /// this off.
    @Parameter var lastHitDanger: Float = 500
    /// The extra cost of a path tile next to a live hostile pillbox, in road
    /// tiles, for a tank with full armour. The cost falls toward the edge of the
    /// range, and it rises with the square of the armour that the tank lacks.
    @Parameter var fireDanger: Float = 2

    // MARK: Experiments

    /// True when the price of pillbox fire on paths comes from the expected hits
    /// and their cost: the fire rate of each pillbox, the chance that a shot hits
    /// at its distance, and the armour that the tank has left. Otherwise each
    /// pillbox has a fixed weight.
    @Experiment var hitCostPaths = false
    /// The use of the learned chance of a pillbox hit (`PillHitModel`) in the
    /// danger of paths: 0 not at all, 1 in the expected cost of hits (with
    /// `hitCostPaths`), 2 for the fall of the danger with the distance.
    @Experiment var learnedHits: Float = 0
    /// True when a tank in a hurry prices the fire on its path as a tank with full
    /// armour: when it drives to pick up a dead pillbox, or when an enemy tank
    /// chases it on its way to refuel.
    @Experiment var hurries = false
}

/// The steering, the dodge of shells and the gun range.
final class DrivingParameters {
    /// True when the gun stays at its longest range for walls, pillboxes and
    /// bases, which stop a shell on the way. Otherwise the range is one tile past
    /// the target.
    @Parameter var fullRange = true
    /// True when the tank drives on while it shoots a wall on its path, instead
    /// of stopping to shoot it.
    @Parameter var driveThroughWalls = true
    /// True when a dodge of shells may turn the tank when no change of speed
    /// makes the shells miss.
    @Parameter var dodgeTurns = true
    /// True when the tank brakes for a corner of its path next to slower ground or
    /// water as it does near walls.
    @Parameter var slowCornerBrake = true
    /// True when the tank predicts several ways to drive along its path, and
    /// takes the fastest one.
    @Parameter var predictsDriving = true
    /// True when a tank without a boat brakes before it slides into deep water.
    @Parameter var brakesBeforeDeepWater = true

    // MARK: Experiments

    /// True when the shell dodger prefers, of the speed changes that make the
    /// shells miss, the one that keeps the most speed.
    @Experiment var dodgeKeepsSpeed = false
    /// True when the tank does not dodge a shell that a wall, forest or a pillbox
    /// stops before it reaches the tank.
    @Parameter var dodgeUsesCover = true
    /// True when the steering follows the path closely where it runs next to much
    /// slower ground.
    @Experiment var slowEdgePrecision = false
}
