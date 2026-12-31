//
//  BuilderOrder.swift
//  Travis
//
//  The order to the builder in the commands of a step.
//

import BoloKit

extension GSRobotCommandState {
    /// Sends the builder to do `operation` at `tile`. The last order of a step
    /// counts.
    func sendBuilder(_ operation: GSBuilderOperation, to tile: TilePos) {
        buildercommand = operation
        builderx = Int32(tile.x)
        buildery = Int32(tile.y)
    }
}
