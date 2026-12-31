//
//  BuilderPlace.swift
//  Travis
//
//  The place of the player's builder.
//

import BoloKit

/// Where the builder of the player is.
enum BuilderPlace: Int32 {
    /// The builder died. A new one comes back by parachute.
    case dead = 0
    /// The builder is in the tank and can take an order.
    case inTank = 1
    /// The builder walks or works outside the tank.
    case outside = 2
}

extension GSRobotGameState {
    /// The place of the builder on this step.
    var builder: BuilderPlace { BuilderPlace(rawValue: builderstate) ?? .outside }
}
