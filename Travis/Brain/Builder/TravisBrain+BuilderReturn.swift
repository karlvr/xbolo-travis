//
//  TravisBrain+BuilderReturn.swift
//  Travis
//
//  How the tank waits for its builder, meets it and fetches it.
//

import Foundation
import BoloKit

extension TravisBrain {

    /// The steps after which the brain fetches a builder that is out of the
    /// tank while the tank has no goal.
    var builderStuckTicks: Int { 1500 }

    /// The least number of steps after which the brain gives up fetching the
    /// builder.
    var fetchTimeout: Int { 1500 }

    /// The steps that a fetch may take for each waypoint of its path: twice
    /// the time that a tank needs for a tile on average.
    var fetchTicksPerWaypoint: Int { 42 }

    /// The distance in tiles from the builder beyond which the tank waits for
    /// it. The builder walks as fast as a tank on road, so it keeps up with a
    /// tank on grass, but not with a tank on road or round an obstacle.
    var builderLeash: Float { 4 }

    /// The steps for which the builder may be unable to walk to the tank
    /// before the tank drives to the builder.
    var builderBlockedTicks: Int { 100 }

    /// The steps after a failed fetch in which the tank does not wait for its
    /// builder, so that a builder that the tank cannot reach does not keep
    /// the tank still.
    var builderWaitPause: Int { 3000 }

    /// The steps for which the tank waits for its builder at most. A builder
    /// that does not come in this time and that the tank does not fetch is
    /// stuck where the tank cannot reach it.
    var builderMaxWait: Int { 1500 }

    /// True when the tank stays with its builder: the builder is out of the
    /// tank, the tank and the builder are out of the range of hostile
    /// pillboxes, and the tank does not fight, escape, attack under pillbox
    /// fire, anger a pillbox, defend a base or a pillbox, retreat from an
    /// enemy tank, or retreat while the builder cannot walk to it. The builder walks to the tank only over
    /// land, in a straight line, so a tank that drives away over water or
    /// round a wall leaves it behind. The tank does not fetch a builder in
    /// the range of a hostile pillbox, so it does not wait for one either.
    func keepsBuilder(_ gameState: GSRobotGameState) -> Bool {
        guard gameState.builder == .outside, tickCount >= builderWatch.waitPausedUntil,
              world.pillsThreatening(tilePosFromVec2f(gameState.tankposition)).isEmpty,
              world.pillsThreatening(tilePosFromVec2f(gameState.builderposition)).isEmpty else { return false }
        switch state {
        case .fightingTank, .escaping, .angeringPill, .defending, .shootingBuilder:
            return false
        case .attackingPill:
            return !state.isUnderPillFire
        case .retreatingToRefuel:
            // A retreat waits only for a builder that can walk to the tank.
            // The tank fetches the others after the refuel.
            return fightOrFlight.threat == nil && builderWatch.blockedSince == nil
        case .scanning, .navigatingToBase, .attackingBase, .refueling, .exploring, .buildingBoat, .fetchingBuilder, .repairingPill, .spiking, .landingWork,
             .gettingTrees:
            return true
        }
    }

    /// Returns true when the tank is on water or in a boat, or when one of the
    /// next two tiles of its path is water. The builder cannot walk on water.
    func goesOnWater() -> Bool {
        if gameState.tankhasboat != 0 || world.isWaterTile(at: tankTile) { return true }
        guard let waypoints = route.path?.waypoints, !waypoints.isEmpty else { return false }
        let here = waypoints.nearestIndex(to: tankTile)
        return waypoints[(here + 1)..<min(here + 3, waypoints.count)].contains { world.isWaterTile(at: $0) }
    }

    /// Returns the first water tile of the next two tiles of the path, or nil
    /// when there is none or the tank is on water already.
    func firstWaterAhead() -> TilePos? {
        guard gameState.tankhasboat == 0, !world.isWaterTile(at: tankTile),
              let waypoints = route.path?.waypoints, !waypoints.isEmpty else { return nil }
        let here = waypoints.nearestIndex(to: tankTile)
        return waypoints[min(here + 1, waypoints.count)..<min(here + 3, waypoints.count)].first { world.isWaterTile(at: $0) }
    }

    /// Returns true when the builder is out for a road on a river tile of the
    /// path that is not built yet.
    func layingRiverRoadAhead() -> Bool {
        guard case .road(let tile, let before)? = builderJob, before == .riverTile,
              world.tile(at: tile) == .riverTile else { return false }
        return route.path?.waypoints.contains(tile) ?? false
    }

    /// Waits while `keepsBuilder` holds and the builder is more than
    /// `builderLeash` tiles away, cannot walk to the tank, or would stay
    /// behind on land when the tank goes on water. The builder walks to the
    /// tank where it is now, so in travel the tank drives straight toward a
    /// builder along its path until it is `builderMeetDistance` tiles away,
    /// when the line to the builder is clear for a tank. When it is not, and the
    /// builder is ahead along the path, the tank follows the path. Otherwise it
    /// brakes. A fetch plans a
    /// path to the builder instead. After `builderMaxWait` steps of waiting,
    /// the tank does not wait for `builderWaitPause` steps.
    func waitForBuilder(cmd: GSRobotCommandState) {
        if holdsAtPillRange() {
            standForBuilder(cmd: cmd)
            return
        }
        guard state.kind != .fetchingBuilder, keepsBuilder(gameState) else {
            builderWaitSince = nil
            return
        }
        // The builder lays the road on the water ahead: the tank drives on, and
        // `roadAhead` stops it at the bank.
        if Parameters.roads.drivesToBridges, layingRiverRoadAhead() {
            builderWaitSince = nil
            return
        }
        let far = distance(gameState.builderposition, gameState.tankposition) > builderLeash
        let reachesWater = goesOnWater() && (firstWaterAhead().map { mustBrake(before: $0) } ?? true)
        guard far || builderWatch.blockedSince != nil || reachesWater else {
            builderWaitSince = nil
            return
        }
        let since = builderWaitSince ?? tickCount
        builderWaitSince = since
        if tickCount - since > builderMaxWait {
            NSLog("[Brain] The builder does not come — going on without it")
            builderWatch.waitPausedUntil = tickCount + builderWaitPause
            builderWaitSince = nil
            return
        }
        let builderTile = tilePosFromVec2f(gameState.builderposition)
        let gap = distance(gameState.builderposition, gameState.tankposition)
        if meetsBuilderOnTheWay, gameState.tankhasboat == 0, gap > builderMeetDistance,
           builderIsAlongPath(),
           !world.lineCrossesBlockedTile(from: gameState.tankposition, to: builderTile),
           world.pillsThreatening(builderTile).isEmpty {
            applySteeringToCmd(steering.steerToward(target: gameState.builderposition, gameState: gameState,
                                                    stopAtTarget: true), cmd: cmd)
            if gap <= builderMeetDistance + 1 {
                cmd.accelerate = false
                cmd.decelerate = true
            }
            return
        }
        // Something blocks the straight line, but the path leads towards the
        // builder: the tank drives on along it.
        if meetsBuilderOnTheWay, far, !reachesWater, builderIsAlongPath() { return }
        standForBuilder(cmd: cmd)
    }

    /// Stops the tank, and notes that it stands on purpose.
    func standForBuilder(cmd: GSRobotCommandState) {
        builderWatch.lastWaitStep = tickCount
        cmd.accelerate = false
        cmd.decelerate = true
    }

    /// The tiles of the path ahead within which a pillbox range keeps the
    /// builder in the tank.
    var builderTripLookAhead: Int { 5 }

    /// Returns true when one of the next `within` tiles of the tank's path
    /// lies in the range of a hostile pillbox, while the tank's own tile does
    /// not. A builder that leaves the tank there must follow it into the
    /// fire.
    func pathEntersPillRange(within: Int) -> Bool {
        guard isOutOfPillFire, let waypoints = route.path?.waypoints, !waypoints.isEmpty else { return false }
        let here = waypoints.nearestIndex(to: tankTile)
        return waypoints[min(here + 1, waypoints.count)..<min(here + 1 + within, waypoints.count)]
            .contains { !world.pillsThreatening($0).isEmpty }
    }

    /// Returns true when the tank stops at the edge of the range of a hostile
    /// pillbox until its builder is back: the builder is out, the tank
    /// travels, and the next 2 tiles of its path lie in the range. The tank
    /// waits at most `builderHoldMax` steps.
    func holdsAtPillRange() -> Bool {
        guard gameState.builder != .inTank, gameState.builder != .dead, isDrivingState,
              pathEntersPillRange(within: 2) else {
            builderWatch.holdSince = nil
            return false
        }
        let since = builderWatch.holdSince ?? tickCount
        builderWatch.holdSince = since
        return tickCount - since <= builderHoldMax
    }

    /// The most steps that the tank waits at the edge of a pillbox range for
    /// its builder: 5 seconds.
    var builderHoldMax: Int { 250 }

    /// Returns true when the builder is ahead of the tank or to its side,
    /// along the tank's path: within 90 degrees of the direction to the
    /// waypoint 4 tiles further on. A drive back to a builder behind the tank
    /// costs the same way twice.
    func builderIsAlongPath() -> Bool {
        guard let waypoints = route.path?.waypoints, !waypoints.isEmpty else { return false }
        let here = waypoints.nearestIndex(to: tankTile)
        let ahead = waypoints[min(here + 4, waypoints.count - 1)].vec2f
        let tank = gameState.tankposition, builder = gameState.builderposition
        let toAhead = Vec2f(x: ahead.x - tank.x, y: ahead.y - tank.y)
        let toBuilder = Vec2f(x: builder.x - tank.x, y: builder.y - tank.y)
        return toAhead.x * toBuilder.x + toAhead.y * toBuilder.y > 0
    }

    /// The distance in tiles from the builder at which a tank that drives to
    /// meet it stops.
    var builderMeetDistance: Float { 1.5 }

    /// True when the tank may leave its path to meet its builder: it travels,
    /// waits for trees, or drives to the firing spot of a pillbox attack. On a base, at a boat site or in range of a base
    /// that it attacks, the tank stays where it is.
    var meetsBuilderOnTheWay: Bool {
        switch state {
        case .scanning, .navigatingToBase, .exploring, .retreatingToRefuel, .gettingTrees:
            return true
        case .attackingPill(let attack):
            if case .approaching = attack.phase { return true }
            return false
        case .attackingBase, .refueling, .escaping, .fightingTank, .buildingBoat, .angeringPill,
             .fetchingBuilder, .repairingPill, .spiking, .landingWork, .defending, .shootingBuilder:
            return false
        }
    }

    /// Starts to fetch the builder when it is not next to the tank, the tank
    /// does not need to retreat, and the builder either cannot walk to the
    /// tank for `builderBlockedTicks` steps while `keepsBuilder` holds, or has
    /// been out for `builderStuckTicks` steps while the tank has no goal. The
    /// builder walks to the tank in a straight line, so a river or a wall can
    /// stop it, and it enters the tank freely only within 0.75 tiles.
    func considerFetchingBuilder() {
        considerMeetingParachute()
        guard gameState.builder == .outside, let since = builderWatch.outSince else { return }
        let builderTile = tilePosFromVec2f(gameState.builderposition)
        // Within 0.75 tiles of the tank, the builder walks in freely.
        let builderDistance = distance(gameState.builderposition, gameState.tankposition)
        guard state.kind != .fetchingBuilder, builderDistance > 0.75 else { return }
        guard world.pillsThreatening(builderTile).isEmpty else {
            considerFetchingStrandedBuilder()
            return
        }
        let blocked = keepsBuilder(gameState) && builderWatch.blockedSince.map { tickCount - $0 >= builderBlockedTicks } == true
            && !shouldRetreat()
        let idle = (state.kind == .scanning || state.kind == .exploring) && tickCount - since >= builderStuckTicks
            && builderDistance > 1.5 && !shouldRetreat()
        // An enemy tank can shoot a builder that walks across the map: the
        // tank meets it, unless a pillbox fires at the tank.
        let landed = builderWatch.landed && builderDistance > 1.5 && Parameters.builder.fetchLandedBuilder
            && isOutOfPillFire && state.kind != .attackingPill && !shouldRetreat()
        guard blocked || idle || landed else { return }
        startBuilderFetch(at: builderTile)
    }

    /// Starts to fetch a builder in the range of a hostile pillbox that cannot
    /// walk to the tank. A pillbox fires only at tanks, so the builder is safe
    /// there and the tank is not: the tank drives to a tile out of range, from
    /// which the builder can walk to it (`builderMeetingTile`).
    private func considerFetchingStrandedBuilder() {
        guard Parameters.builder.fetchStrandedBuilder, tickCount >= builderWatch.waitPausedUntil,
              builderWatch.blockedSince.map({ tickCount - $0 >= builderBlockedTicks }) == true,
              isOutOfPillFire, !shouldRetreat(), fightOrFlight.threat == nil else { return }
        switch state {
        case .scanning, .exploring, .navigatingToBase, .gettingTrees, .landingWork:
            break
        case .attackingPill:
            // A tank that goes for a dead pillbox does not need the builder. A
            // builder near the attack, on the wall that it just built for
            // example, comes back when the tank drives to its firing spot.
            guard !state.isUnderPillFire, let attack = state.pillAttack,
                  let pill = world.pill(number: attack.pill), pill.armorLevel > 0,
                  distance(gameState.builderposition, gameState.tankposition) > strandedInAttackDistance else { return }
        default:
            return
        }
        guard let tile = builderMeetingTile() else {
            pauseBuilderFetch()
            return
        }
        startBuilderFetch(at: tile)
    }

    /// The distance in tiles from the tank beyond which it breaks off an attack to
    /// fetch a stranded builder.
    private var strandedInAttackDistance: Float { 12 }

    /// The tiles from a stranded builder within which the tank meets it.
    private var builderMeetingReach: Int { 10 }

    /// Returns the tile where the tank meets its builder: the tile of the builder
    /// itself when no hostile pillbox covers it, else the nearest land tile that
    /// none covers and to which the builder can walk. Returns nil when there is
    /// none.
    private func builderMeetingTile() -> TilePos? {
        let builder = gameState.builderposition
        let builderTile = tilePosFromVec2f(builder)
        guard !world.pillsThreatening(builderTile).isEmpty else { return builderTile }
        var best: (tile: TilePos, distance: Float)?
        for dy in -builderMeetingReach...builderMeetingReach {
            for dx in -builderMeetingReach...builderMeetingReach {
                let tile = TilePos(x: builderTile.x + dx, y: builderTile.y + dy)
                let away = tile.floatDistance(to: builderTile)
                guard away < best?.distance ?? .infinity, world.tankSpeed(on: tile) > 0, !world.isWaterTile(at: tile),
                      world.pillsThreatening(tile).isEmpty, world.builderCanWalk(from: builder, to: tile) else { continue }
                best = (tile, away)
            }
        }
        return best?.tile
    }

    /// The tile on which the new builder lands, and the steps until then. Nil while
    /// no builder of this player is in the air. A parachute flies in a straight
    /// line at a constant speed.
    var builderLanding: (tile: TilePos, steps: Int)? {
        guard gameState.builder == .dead else { return nil }
        let tile = TilePos(x: Int(gameState.buildertargetx), y: Int(gameState.buildertargety))
        guard tile.x > 0, tile.y > 0 else { return nil }
        return (tile, Int(distance(gameState.builderposition, tile.vec2f) / kParachuteSpeed * Float(kTicksPerSec)))
    }

    /// The steps before the landing at which the tank wants to be at the landing
    /// tile.
    private var landingMargin: Int { 50 }

    /// Starts the drive to the landing tile of the new builder when the tank is
    /// free, and the drive takes about as long as the rest of the flight. The
    /// tank keeps its other goals until then.
    private func considerMeetingParachute() {
        guard Parameters.builder.meetsParachute, state.kind == .scanning || state.kind == .exploring,
              let landing = builderLanding, isOutOfPillFire, !shouldRetreat(), fightOrFlight.threat == nil,
              gameState.tankhasboat == 0, !landingIsClosed(landing.tile), world.pillsThreatening(landing.tile).isEmpty,
              tickCount >= builderWatch.waitPausedUntil else { return }
        let away = landing.tile.floatDistance(to: tankTile)
        guard landing.steps <= Int(away) * fetchTicksPerWaypoint + landingMargin,
              planPathToTarget(from: tankTile, to: landing.tile), let path = route.path else { return }
        let drive = path.waypoints.count * fetchTicksPerWaypoint / 2
        guard landing.steps <= drive + landingMargin else { return }
        NSLog("[Brain] Meeting the new builder at (%d, %d): it lands in %d steps, the drive takes about %d", landing.tile.x,
              landing.tile.y, landing.steps, drive)
        noteRule("meetParachute")
        builderWatch.meetingTile = nil
        builderWatch.fetchDeadline = tickCount + max(fetchTimeout, landing.steps + path.waypoints.count * fetchTicksPerWaypoint)
        state = .fetchingBuilder
    }

    /// Starts the drive to `tile`, where the tank meets its builder. When no path
    /// leads there, the tank goes on without the builder for a while.
    private func startBuilderFetch(at tile: TilePos) {
        guard planPathToTarget(from: tankTile, to: tile), let path = route.path else {
            builderWatch.landed = false
            pauseBuilderFetch()
            return
        }
        let builderTile = tilePosFromVec2f(gameState.builderposition)
        NSLog("[Brain] Fetching the builder at (%d, %d)%@", builderTile.x, builderTile.y,
              tile == builderTile ? "" : " from (\(tile.x), \(tile.y)), out of the range of the pillboxes")
        builderWatch.meetingTile = tile == builderTile ? nil : tile
        builderWatch.fetchDeadline = tickCount + max(fetchTimeout, path.waypoints.count * fetchTicksPerWaypoint)
        state = .fetchingBuilder
    }

    /// Notes since when the builder is out of the tank, and since when it cannot
    /// walk back to it.
    func watchBuilder() {
        // A new builder lands by parachute after the last one died: dead,
        // then out of the tank at once.
        if builderWatch.fetchState == .dead && gameState.builder == .outside {
            NSLog("[Brain] A new builder lands at (%.1f, %.1f)", gameState.builderposition.x, gameState.builderposition.y)
            builderWatch.landed = true
        }
        builderWatch.fetchState = gameState.builder
        guard gameState.builder == .outside else {
            builderWatch.outSince = nil
            builderWatch.blockedSince = nil
            builderWatch.landed = false
            return
        }
        builderWatch.outSince = builderWatch.outSince ?? tickCount
        let builderTile = tilePosFromVec2f(gameState.builderposition)
        // The walk starts on the tile of the tank, so a tank on water counts
        // as out of reach. A builder that stands still away from its tile
        // cannot walk on either: a corner can stop it where the line is clear.
        if distance(gameState.builderposition, builderWatch.still.position) > 0.05 {
            builderWatch.still = (gameState.builderposition, tickCount)
        }
        let target = TilePos(x: Int(gameState.buildertargetx), y: Int(gameState.buildertargety))
        let stuck = builderTile != target && tickCount - builderWatch.still.tick >= builderBlockedTicks
        if world.builderCanWalk(from: gameState.tankposition, to: builderTile) && !stuck {
            builderWatch.blockedSince = nil
        } else if builderWatch.blockedSince == nil {
            builderWatch.blockedSince = tickCount
        }
    }

    /// Makes the tank go on without its builder for `builderWaitPause` steps.
    /// Use this when the tank cannot get to the builder.
    func pauseBuilderFetch() {
        builderWatch.outSince = tickCount
        builderWatch.waitPausedUntil = tickCount + builderWaitPause
    }

    /// Drives to the builder until it is back in the tank. A builder can be
    /// shut in by a wall on its own tile, and then the tank shoots the wall.
    func handleFetchingBuilder(cmd: GSRobotCommandState) {
        let builder = gameState.builderposition
        if let landing = builderLanding, tickCount <= builderWatch.fetchDeadline, isOutOfPillFire {
            driveToMeetBuilder(at: landing.tile, cmd: cmd)
            return
        }
        if gameState.builder != .outside || tickCount > builderWatch.fetchDeadline {
            if gameState.builder == .outside {
                NSLog("[Brain] Cannot fetch the builder")
                builderWatch.waitPausedUntil = tickCount + builderWaitPause
                builderWatch.landed = false
            }
            builderWatch.outSince = gameState.builder == .outside ? tickCount : nil
            route.path = nil
            state = .scanning
            return
        }
        if distance(builder, gameState.tankposition) <= 0.7 {
            // The builder walks in from here.
            cmd.decelerate = true
            return
        }
        let builderTile = tilePosFromVec2f(builder)
        if let meeting = builderWatch.meetingTile, !world.pillsThreatening(builderTile).isEmpty {
            // The builder walks to the tank by itself from here.
            driveToMeetBuilder(at: meeting, cmd: cmd)
            return
        }
        if tankTile != builderTile, tankTile.distance(to: builderTile) <= 1, world.isWall(at: builderTile),
           stocks.shells > 0, gameState.tankhasboat == 0 {
            shoot(wall: builderTile, cmd: cmd)
            return
        }
        if tankTile == builderTile || tankTile.distance(to: builderTile) <= 1 {
            applySteeringToCmd(steering.steerToward(target: builder, gameState: gameState, stopAtTarget: true), cmd: cmd)
            return
        }
        if route.needsPlan {
            if !planPathToTarget(from: tankTile, to: builderTile) {
                pauseBuilderFetch()
                state = .scanning
                return
            }
        }
        if let path = route.path, !path.isEmpty {
            followPathOverRoads(path, cmd: cmd, tolerance: SteeringController.travelTolerance)
        }
    }

    /// Drives to `meeting`, and stands there until the builder comes.
    private func driveToMeetBuilder(at meeting: TilePos, cmd: GSRobotCommandState) {
        if tankTile.distance(to: meeting) <= 1 {
            applySteeringToCmd(steering.steerToward(target: meeting.vec2f, gameState: gameState, stopAtTarget: true), cmd: cmd)
            builderWatch.lastWaitStep = tickCount
            return
        }
        if route.needsPlan, !planPathToTarget(from: tankTile, to: meeting) {
            pauseBuilderFetch()
            state = .scanning
            return
        }
        if let path = route.path, !path.isEmpty {
            followPathOverRoads(path, cmd: cmd, tolerance: SteeringController.travelTolerance)
        }
    }
}
