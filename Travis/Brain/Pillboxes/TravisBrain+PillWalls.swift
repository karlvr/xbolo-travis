//
//  TravisBrain+PillWalls.swift
//  Travis
//
//  The walls and roads for a pillbox attack.
//

import Foundation
import BoloKit

/// The work for the walls of an attack that the builder still has to do.
struct WallProgress {
    /// The firing spot, when the builder must first take its trees. At most one
    /// tile.
    let forestSpot: [TilePos]
    /// The tiles that need a road, with `forestSpot` in front.
    let roadsLeft: [TilePos]
    let missingWalls: [TilePos]
    /// The number of walls that stand.
    let built: Int

    /// All the work in its order: the roads come before the walls.
    var missing: [TilePos] { roadsLeft + missingWalls }
}

extension TravisBrain {

    /// Returns the walls to build for an attack on `pill`: `wallTakeWalls`,
    /// or for a damaged pillbox the fewest walls with which one sortie kills
    /// it once it cools to `Parameters.walls.fewerWallsInterval`. Each wall
    /// costs the builder a trip, and a cooler pillbox gives more hits.
    func wallCount(for pill: PillInfo) -> Int {
        guard Parameters.walls.fewerWalls, wallTakeWalls > 1 else { return wallTakeWalls }
        for walls in 1..<wallTakeWalls
        where walledSortieHits(interval: Parameters.walls.fewerWallsInterval, walls: walls) >= pill.armorLevel {
            return walls
        }
        return wallTakeWalls
    }

    /// Returns the trees that the builder still needs for `take`: 2 for each
    /// road tile that it has not laid and each wall that does not stand.
    func treesToBuild(_ take: WallTake) -> Int {
        world.treesLeft(for: take)
    }

    /// Returns true when the attack on `pill` should use walls: one sortie
    /// without them cannot kill it, and the tank has a builder and the trees
    /// for a wall.
    func wantsWallTake(pill: PillInfo, ignoringTrees: Bool = false) -> Bool {
        return gameState.builder != .dead && (ignoringTrees || stocks.trees >= Int32(2 * wallTakeWalls))
            && (Parameters.walls.alwaysWalls
                || pill.armorLevel > expectedSortieHits(interval: pillHeat.fireInterval(of: pill.number)))
    }

    /// Returns true when the first sortie on `pill` fires without walls, as
    /// the Hardliner take does: `hardlinerFirst` is on, the pillbox is
    /// undamaged, the attack has not gone back in yet, and no enemy tank is
    /// within `hardlinerEnemyDistance` tiles. The walls come after the first
    /// sortie, while the pillbox cools (see `canWallWhileCooling`).
    func opensWithoutWalls(_ attack: PillAttack, pill: PillInfo) -> Bool {
        guard Parameters.walls.hardlinerFirst, attack.returns == 0, attack.take == nil,
              pill.armorLevel >= 15, pill.owner < 0 else { return false }
        return !world.enemyTanks.contains {
            tilePosFromVec2f($0.position).floatDistance(to: pill.pos) <= hardlinerEnemyDistance
        }
    }

    /// Returns true when the tank attacks the live pillbox `pill` only with
    /// the trees for walls (`Parameters.walls.wallTreesRequired`): another
    /// player owns it and can repair it, and half a sortie does not finish it.
    func requiresWallTrees(for pill: PillInfo) -> Bool {
        Parameters.walls.wallTreesRequired && pill.owner >= 0 && !deathRefuel.isActive
            && 2 * pill.armorLevel > expectedSortieHits(interval: pillHeat.fireInterval(of: pill.number))
    }

    /// Returns true when the walls of `take` stop few enough shells that the
    /// tank leaves now (`Parameters.walls.exitAtWalls`), and the pillbox has
    /// more armour than a few more hits take.
    func wallsAreSpent(_ take: WallTake, pill: PillInfo) -> Bool {
        let rule = Parameters.walls.exitAtWalls
        guard rule > 0, pill.armorLevel > 3 || Parameters.sorties.dodgeExit else { return false }
        let standing = take.walls.filter { world.isShellBlock(at: $0) }
        if standing.isEmpty { return true }
        return rule < 2 && standing.count == 1 && world.tile(at: standing[0]) != .wallTile
            && !world.pills.contains { $0.pos == standing[0] }
    }

    /// Returns true when a tank that leaves `spot` straight away from `pill`
    /// can drive on to the nearest friendly base without the range of `pill`
    /// or of another hostile pillbox. A damaged tank refuels after the
    /// sortie, and the shells of a pillbox push it away from the pillbox, so
    /// the retreat starts at the edge of the range on that line. The check
    /// follows the straight line to the base. Returns true when the player
    /// has no friendly base.
    func hasSafeRetreat(from spot: TilePos, pill: PillInfo) -> Bool {
        let away = spot.vec2f - pill.pos.vec2f
        let length = max(sqrtf(away.x * away.x + away.y * away.y), 0.001)
        let out = WorldModel.pillRange + 1 - length
        let exit = Vec2f(x: spot.vec2f.x + away.x / length * max(out, 0), y: spot.vec2f.y + away.y / length * max(out, 0))
        guard let base = world.nearestFriendlyBase(to: tilePosFromVec2f(exit)) else { return true }
        let total = distance(exit, base.pos.vec2f)
        var step: Float = 0
        while step <= total {
            let t = total > 0 ? step / total : 0
            let p = Vec2f(x: exit.x + (base.pos.vec2f.x - exit.x) * t, y: exit.y + (base.pos.vec2f.y - exit.y) * t)
            if distance(p, pill.pos.vec2f) < WorldModel.pillRange || !world.pillsThreatening(tilePosFromVec2f(p)).isEmpty {
                return false
            }
            step += 0.5
        }
        return true
    }

    /// Returns true when each way out of the range of `pill` from the firing
    /// spot `spot` crosses slow ground or water, and
    /// `Parameters.walls.slowExitWalls` is on. The tank leaves straight away
    /// from the pillbox or at up to `burstDodgeAngle` degrees to the side, and
    /// a slow tank stays in the fire of the pillbox.
    func hasSlowWayOut(from spot: TilePos, pill: PillInfo) -> Bool {
        guard Parameters.walls.slowExitWalls else { return false }
        let away = angleTo(from: pill.pos.vec2f, to: spot.vec2f)
        let dodge = Parameters.sorties.burstDodgeAngle
        func isFast(_ heading: Float) -> Bool {
            var step: Float = 0.5
            while step <= WorldModel.pillRange + 1.5 {
                let p = Vec2f(x: spot.vec2f.x + cosf(heading) * step, y: spot.vec2f.y - sinf(heading) * step)
                if distance(p, pill.pos.vec2f) > WorldModel.pillRange + 1 { return true }
                let tile = tilePosFromVec2f(p)
                if world.isWaterTile(at: tile) || world.tankSpeed(on: tile) < kGrassMaxSpeed { return false }
                step += 0.5
            }
            return true
        }
        return ![0, dodge / 2, -dodge / 2, dodge, -dodge].contains { isFast(away + $0 * Float.pi / 180) }
    }

    /// Lays road on a firing spot on slow ground before the tank goes in:
    /// on swamp or rubble the tank turns and drives slowly under fire. The
    /// tank waits out of the range of `pill` until the road is down. With
    /// `roadBehind`, the slow and river tiles behind the spot get road too.
    /// Returns
    /// true when the tank waits.
    func paveSpot(_ spot: TilePos, pill: PillInfo, cmd: GSRobotCommandState) -> Bool {
        guard Parameters.roads.paveSpots,
              tankTile.floatDistance(to: pill.pos) > WorldModel.pillRange + 0.5 else { return false }
        // With `roadBehind`, the slow and river tiles behind the spot get
        // road too, so that the tank backs away fast and does not drown.
        let behind = (Parameters.roads.roadBehind
            ? world.tilesBehindSpot(spot, awayFrom: pill.pos).filter { world.isSlowRoadSite($0) || world.tile(at: $0) == .riverTile }
            : []) + world.retreatTiles(from: spot, awayFrom: pill.pos)
        // With `paveLane`, the slow and river tiles of the path in the range
        // of the pillbox get road too: the tank drives them in and out.
        let lane = Parameters.roads.paveLane
            ? (route.path?.waypoints ?? []).filter { $0 != spot && $0.floatDistance(to: pill.pos) <= WorldModel.pillRange + 1 }
            : []
        let spotTiles = (Array(Set(behind)) + [spot]).filter { tile in
            let forest = Parameters.walls.forestSpots && tile == spot && world.isForestTile(at: tile)
            let river = Parameters.walls.riverSpots && world.tile(at: tile) == .riverTile
            return (world.isSlowRoadSite(tile) || forest || river) && tankTile.floatDistance(to: tile) <= builderReach
        }
        let laneTiles = lane.filter { tile in
            (world.isSlowRoadSite(tile) || world.tile(at: tile) == .riverTile) && !spotTiles.contains(tile)
                && tankTile.floatDistance(to: tile) <= laneRoadReach
        }
        let tiles = (spotTiles + laneTiles).filter { !roadFails(at: $0) }
            .sorted { $0.floatDistance(to: tankTile) < $1.floatDistance(to: tankTile) }
        if gameState.builder == .outside,
           tiles.contains(where: { gameState.buildertargetx == Int32($0.x) && gameState.buildertargety == Int32($0.y) }) {
            cmd.decelerate = true
            return true
        }
        guard gameState.builder == .inTank, cmd.buildercommand == .BUILDERNILL,
              let target = tiles.first(where: { world.builderCanWalk(from: gameState.tankposition, to: $0) }),
              !Parameters.forts.predictsPillFire
                || !hazards.shellsThreaten(from: gameState.tankposition, to: target, world: world) else { return false }
        let forest = target == spot && world.isForestTile(at: target)
        guard forest || hasTrees(2, for: .laneRoad) else { return false }
        NSLog("[Brain] Builder: %@ %@ (%d, %d) for pillbox %d", forest ? "trees" : "road",
              target == spot ? "on the firing spot" : behind.contains(target) ? "behind the firing spot" : "on the way in",
              target.x, target.y, pill.number)
        pillMemory.laneRoadTries[target, default: 0] += 1
        if pillMemory.laneRoadTries[target, default: 0] >= laneRoadMaxTries { noteFailedRoad(at: target) }
        builderJob = .road(tile: target, before: world.tile(at: target))
        cmd.sendBuilder(forest ? .BUILDERTREE : .BUILDERROAD, to: target)
        cmd.decelerate = true
        return true
    }

    /// Waits out of the range of `pill` while the builder builds the walls of
    /// the attack, one at a time. When they stand, or when the builder cannot
    /// build more, the tank drives to its firing spot.
    func buildWalls(_ attack: inout PillAttack, pill: PillInfo, startTick: Int, cmd: GSRobotCommandState) {
        guard let take = attack.take else {
            attack.phase = .approaching
            return
        }
        let progress = wallProgress(of: take)
        if endsWallWork(on: take, progress: progress, startTick: startTick, attack: &attack, pill: pill) { return }
        if drivesToStaging(of: take, missing: progress.missing, attack: &attack, pill: pill, cmd: cmd) { return }
        orderWallWork(on: take, progress: progress, attack: &attack, pill: pill, cmd: cmd)
    }

    /// Returns the work of `take` that is left, with the roads nearest to the
    /// staging tile first.
    func wallProgress(of take: WallTake) -> WallProgress {
        let missingWalls = take.allWalls.filter { !world.isShellBlock(at: $0) }
        // A road that the builder did not build once is left out.
        // A forest firing spot is cleared first: the builder takes its trees.
        let forestSpot = world.isForestTile(at: take.spot) && !roadFails(at: take.spot) ? [take.spot] : []
        // The lane roads and the causeway go out from the staging tile
        // together: a lane road past the water needs the causeway first.
        let roadsLeft = forestSpot + (take.roads.filter {
                (world.isSlowRoadSite($0) || world.tile(at: $0) == .riverTile) && !roadFails(at: $0) }
            + take.causeway.filter { world.tile(at: $0) == .riverTile && !roadFails(at: $0) })
            .sorted { $0.floatDistance(to: take.staging) < $1.floatDistance(to: take.staging) }
        return WallProgress(forestSpot: forestSpot, roadsLeft: roadsLeft, missingWalls: missingWalls,
                            built: take.allWalls.count - missingWalls.count)
    }

    /// Ends the wait for the walls when they stand, when the time is over or when
    /// the trees are gone. Returns true when it did.
    func endsWallWork(on take: WallTake, progress: WallProgress, startTick: Int, attack: inout PillAttack, pill: PillInfo) -> Bool {
        let outOfTrees = stocks.trees < wallTrees && gameState.builder == .inTank
        // A sortie behind rebuilt walls waits out of range for the pillbox
        // to cool, so that its walls stop shells for more of the hits that
        // it needs.
        let interval = pillHeat.fireInterval(of: pill.number)
        let cooling = Parameters.walls.walledRetry && interval < pillRetryCalmInterval
            && walledSortieHits(interval: interval, walls: take.walls.count) < pill.armorLevel
        let buildTimeout = wallBuildTimeout + laneRoadTimeout * (take.roads.count + take.causeway.count)
        // A builder still out on a wall gets twice the time: the walk can
        // be long, and a tank that leaves it behind attacks without the wall.
        let builderOut = Parameters.walls.waitForWallBuilder && gameState.builder == .outside
        // A builder that gets trees during the wait comes back first.
        if progress.missing.isEmpty, Parameters.trees.fillsWhileWaiting, gameState.builder == .outside,
           case .road(let tile, let before)? = builderJob, before == .forestTile, tile != take.spot,
           tickCount - startTick <= pillCoolingTimeout + builderReturnWait { return false }
        let limit = progress.missing.isEmpty && cooling ? pillCoolingTimeout : buildTimeout * (builderOut ? 2 : 1)
        let timedOut = tickCount - startTick > limit
        // With `bigWallPlans`, a tank out of trees gets more and comes back
        // to build the rest: the walls already progress.built stay.
        if outOfTrees, !progress.missing.isEmpty, !timedOut, Parameters.walls.bigWallPlans,
           startTreeTrip(needed: Int32(min(treesToBuild(take), kMaxTrees)), resumesPillAttack: true,
                         toward: pill.pos) {
            NSLog("[Brain] Trees for the rest of the walls of pillbox %d: %d of %d built", pill.number, progress.built,
                  take.allWalls.count)
            attack.take = nil
            attack.spot = nil
            attack.wallsPlanned = false
            return true
        }
        if (progress.missing.isEmpty && !cooling) || timedOut || outOfTrees {
            NSLog("[Brain] %d of %d walls for pillbox %d", progress.built, take.allWalls.count, pill.number)
            if progress.built > 0 { pillMemory.preparedWalls[pill.number] = take.allWalls }
            // Without its cover walls, the firing spot is in the range of
            // other pillboxes.
            if take.coverWalls.contains(where: { !world.isWall(at: $0) }) {
                abandonPillAttack(pill)
                return true
            }
            if progress.built == 0 {
                attack.take = nil
                attack.spot = nil
                if attack.countsOnWalls {
                    pillMemory.withoutWalls.pause(pill.number, for: pillRetrySteps, at: tickCount)
                    NSLog("[Brain] Armour too low to finish pillbox %d without walls", pill.number)
                    state = .scanning
                    return true
                }
                // A tank with the trees plans the walls once more: the
                // builder may have waited for the tank to leave the range.
                if !outOfTrees, attack.wallReplans < 1 {
                    attack.wallReplans += 1
                    attack.wallsPlanned = false
                    NSLog("[Brain] No wall built for pillbox %d in time — planning the walls again", pill.number)
                }
            }
            attack.phase = .approaching
            route.restart()
            return true
        }
        return false
    }

    /// Brings the tank to the tile where it waits for its builder, out of the
    /// range of `pill` and near the first tile of `missing`, the work that is left in
    /// its order. Returns false when the tank is there.
    func drivesToStaging(of take: WallTake, missing: [TilePos], attack: inout PillAttack, pill: PillInfo,
                         cmd: GSRobotCommandState) -> Bool {
        // Wait out of range, on the line from the pillbox through the firing
        // spot. With `nearStaging`, the tank moves up to the out-of-range
        // tile nearest to the next job, so that the builder walks less: a
        // causeway turns river into road as it grows.
        if Parameters.walls.nearStaging, gameState.builder == .inTank, let next = missing.first,
           let nearer = world.workStagingTile(for: pill.pos, work: next, later: Array(missing.dropFirst()), current: take.staging) {
            NSLog("[Brain] Waiting nearer to the work at (%d, %d) for pillbox %d: (%d, %d)", next.x, next.y, pill.number,
                  nearer.x, nearer.y)
            attack.take?.staging = nearer
            route.restart()
        }
        let staging = attack.take?.staging ?? take.staging
        // A fast tank brakes in time to stop at the staging tile, which can
        // lie a tile from water.
        let outOfRange = distance(gameState.tankposition, pill.pos.vec2f) >= WorldModel.pillRange + 0.5
        if outOfRange && distance(gameState.tankposition, staging.vec2f) <= stoppingDistance(speed: gameState.tankspeed) + 0.5
            && gameState.tankspeed > 0.3, world.driveLineIsClear(from: gameState.tankposition, to: staging) {
            applySteeringToCmd(steering.steerToward(target: staging.vec2f, gameState: gameState, stopAtTarget: true), cmd: cmd)
            return true
        }
        // Beside the staging tile on slower ground, the tank moves over to
        // it: the wait can be long, and the way on starts from there.
        if outOfRange, tankTile != staging, tankTile.distance(to: staging) <= 1,
           world.tankSpeed(on: tankTile) < world.tankSpeed(on: staging) {
            applySteeringToCmd(steering.steerToward(target: staging.vec2f, gameState: gameState, stopAtTarget: true), cmd: cmd)
            return true
        }
        // On the staging tile but a little in range: the staging tile is out
        // of range from its centre, so the tank moves on along the line from
        // the pillbox, away from it.
        if tankTile == staging && !outOfRange {
            let away = staging.vec2f - pill.pos.vec2f
            let length = max(sqrtf(away.x * away.x + away.y * away.y), 0.001)
            let target = Vec2f(x: staging.vec2f.x + away.x / length, y: staging.vec2f.y + away.y / length)
            applySteeringToCmd(steering.steerToward(target: target, gameState: gameState, stopAtTarget: true), cmd: cmd)
            return true
        }
        if tankTile.distance(to: staging) > 1 || !outOfRange {
            // For a lane take, the time for the walls starts when the tank
            // comes near the staging tile: the drive there can be long, as
            // the lane can lie on any side of the pillbox. The drive itself
            // has its own limit.
            if take.lane, tankTile.distance(to: staging) > 3 && tickCount - attack.wallsPlanTick < wallDriveTimeout {
                attack.phase = .buildingWalls(startTick: tickCount)
            }
            if route.needsPlan {
                if !planPathToTarget(from: tankTile, to: staging, breakWalls: false) {
                    attack.take = nil
                    attack.spot = nil
                    attack.phase = .approaching
                    return true
                }
            }
            if let path = route.path, !path.isEmpty {
                followPathOverRoads(path, cmd: cmd, tolerance: SteeringController.exactPath)
            }
            return true
        }
        return false
    }

    /// Sends the builder to the next road or wall, when no danger is near.
    func orderWallWork(on take: WallTake, progress: WallProgress, attack: inout PillAttack, pill: PillInfo,
                       cmd: GSRobotCommandState) {
        cmd.decelerate = true
        // A pillbox fires only at tanks, and the tank waits out of its range,
        // so only an enemy tank endangers the builder. Shells that the
        // pillbox fired before the tank left its range still fly, and they
        // explode at the end of their reach, near the tank: the builder waits
        // for them.
        let shellsLanded = gameState.tick - lastHitTick >= 2 * pillShellFlightTicks
        guard shellsLanded, gameState.builder == .inTank, cmd.buildercommand == .BUILDERNILL, let wall = progress.missing.first,
              !world.enemyTanks.contains(where: { distance($0.position, wall.vec2f) < builderEnemyDistance }) else { return }
        guard take.causeway.contains(wall) || (!take.causeway.isEmpty && take.walls.contains(wall))
                || world.builderCanWalk(from: gameState.tankposition, to: wall) else {
            bridgeToWall(wall, take: take, progress: progress, attack: &attack, pill: pill, cmd: cmd)
            return
        }
        orderWall(wall, on: take, progress: progress, attack: &attack, pill: pill, cmd: cmd)
    }

    /// Plans a bridge to a wall that the builder cannot reach on foot, or goes on
    /// with the walls that stand.
    func bridgeToWall(_ wall: TilePos, take: WallTake, progress: WallProgress, attack: inout PillAttack, pill: PillInfo,
                      cmd: GSRobotCommandState) {
        let staging = attack.take?.staging ?? take.staging
        // The plan checked the walk from the staging tile, and the tank
        // stops up to a tile from it: from the staging tile itself the
        // builder may reach the wall.
        if Parameters.walls.bridgeToWalls, tankTile != staging,
           world.builderCanWalk(from: staging.vec2f, to: wall) {
            applySteeringToCmd(steering.steerToward(target: staging.vec2f, gameState: gameState, stopAtTarget: true),
                               cmd: cmd)
            return
        }
        // A bridge from the tile where the tank stands may reach the
        // wall.
        if Parameters.walls.bridgeToWalls,
           let bridge = world.causewayTiles(from: take.spot, to: wall, staging: tankTile), !bridge.isEmpty,
           bridge.contains(where: { !take.causeway.contains($0) }),
           hasTrees(Int32(2 * (bridge.count + progress.missingWalls.count)), for: .causeway) {
            var bridged = take
            bridged.causeway = bridge + take.causeway.filter { !bridge.contains($0) }
            NSLog("[Brain] Bridge of %d tiles to the wall at (%d, %d) for pillbox %d", bridge.count, wall.x, wall.y,
                  pill.number)
            attack.take = bridged
            return
        }
        let bridge = world.causewayTiles(from: take.spot, to: wall, staging: tankTile)
        // No water from the middle of the tile to the wall: the line only touches the
        // corner of a tile, and the game moves the builder round a corner.
        if let bridge, bridge.isEmpty {
            orderWall(wall, on: take, progress: progress, attack: &attack, pill: pill, cmd: cmd)
            return
        }
        // Without the trees for the bridge, the tank gets them and comes
        // back to the attack.
        if Parameters.walls.bridgeToWalls, let bridge, !bridge.isEmpty,
           startTreeTrip(needed: min(Int32(kMaxTrees), Int32(2 * (bridge.count + progress.missingWalls.count))),
                         resumesPillAttack: true, toward: pill.pos) {
            NSLog("[Brain] Trees for a bridge of %d tiles to the wall at (%d, %d)", bridge.count, wall.x, wall.y)
            return
        }
        NSLog("[Brain] The builder cannot reach the wall at (%d, %d): %@", wall.x, wall.y,
              bridge == nil ? "no bridge" : "a bridge of \(bridge!.count) tiles needs more trees")
        if take.coverWalls.contains(where: { !world.isWall(at: $0) }) {
            abandonPillAttack(pill)
            return
        }
        attack.take = progress.built == 0 ? nil : WallTake(spot: take.spot, coverWalls: take.coverWalls,
                                                  walls: take.walls.filter { world.isShellBlock(at: $0) },
                                                  staging: staging)
        if progress.built == 0 { attack.spot = nil }
        attack.phase = .approaching
    }

    /// Gives the builder the order for `wall`: a road, a repair, a carried pillbox
    /// as a blocker, or a wall. After too many tries, the attack goes on without
    /// it.
    func orderWall(_ wall: TilePos, on take: WallTake, progress: WallProgress, attack: inout PillAttack, pill: PillInfo,
                   cmd: GSRobotCommandState) {
        // The builder waits in the tank while shells land on its way.
        if Parameters.forts.predictsPillFire,
           hazards.shellsThreaten(from: gameState.tankposition, to: wall, world: world) { return }
        // The builder may fail on a tile that the brain sees wrong, such as a
        // hidden mine, or that it cannot reach. After a few tries a road is
        // left out, and a wall ends the walls of the attack.
        pillMemory.laneRoadTries[wall, default: 0] += 1
        let tries = pillMemory.laneRoadTries[wall, default: 0]
        if progress.roadsLeft.first != wall, tries > laneRoadMaxTries {
            // The attack goes on without walls, with bursts.
            pillMemory.laneRoadTries[wall] = nil
            NSLog("[Brain] The builder did not build the wall at (%d, %d) — attacking pillbox %d without walls",
                  wall.x, wall.y, pill.number)
            attack.take = nil
            attack.spot = nil
            attack.wallsPlanned = true
            attack.phase = .approaching
            route.path = nil
            return
        }
        if progress.roadsLeft.first == wall {
            let trees = progress.forestSpot.first == wall
            NSLog("[Brain] Builder: %@ at (%d, %d) for pillbox %d", trees ? "trees" : "road", wall.x, wall.y, pill.number)
            if tries >= laneRoadMaxTries { noteFailedRoad(at: wall) }
            cmd.sendBuilder(trees ? .BUILDERTREE : .BUILDERROAD, to: wall)
            return
        }
        // A friendly pillbox on the tile, such as a block that the pillbox
        // shot dead in the last sortie, is still the robot's: the builder
        // repairs it, and it stops 15 shells again.
        if !take.coverWalls.contains(wall), stocks.trees >= 1,
           world.pills.contains(where: { $0.pos == wall && $0.ownership == .friendly }) {
            NSLog("[Brain] Builder: repair the block pillbox at (%d, %d) for pillbox %d", wall.x, wall.y, pill.number)
            cmd.sendBuilder(.BUILDERPILL, to: wall)
            return
        }
        // A carried pillbox stops 15 shells, a wall 5. Cover walls are walls:
        // the line-of-fire check counts only walls.
        // In a lane take the pillbox goes on space #3, as the FAQ advises.
        if !take.coverWalls.contains(wall), !take.lane || wall == take.walls.last,
           stocks.pills > 0, world.canPlacePill(at: wall),
           hasTrees(pillTrees, for: .blockerPill) {
            NSLog("[Brain] Builder: blocker pillbox at (%d, %d) for pillbox %d", wall.x, wall.y, pill.number)
            landings.blockers[wall] = pill.number
            cmd.sendBuilder(.BUILDERPILL, to: wall)
        } else {
            NSLog("[Brain] Builder: wall at (%d, %d) for pillbox %d", wall.x, wall.y, pill.number)
            cmd.sendBuilder(.BUILDERWALL, to: wall)
        }
    }

    /// Plans the walls for the attack when it needs them, and gets the trees for
    /// them. Returns true when the brain did one of these, and the drive to the
    /// firing spot must wait.
    func plansWalls(for pill: PillInfo, attack: inout PillAttack) -> Bool {
        // Plan walls when one sortie without them cannot kill the pillbox.
        // Plan walls too when no tile out of the range of other pillboxes is
        // free to fire from: walls can shut those pillboxes out.
        // When the tank has too few trees for the walls, it gets them first.
        let usesCarriedPill = plansCoverFirst(attack, pill: pill)
        let needsWalls = !attack.wallsPlanned && attack.spot == nil && gameState.builder != .dead
            && (attack.countsOnWalls || usesCarriedPill || !skipsWallsOnOpenLane(to: pill))
            && (usesCarriedPill || !opensWithoutWalls(attack, pill: pill))
            && (attack.wantsWalls || usesCarriedPill || wantsWallTake(pill: pill, ignoringTrees: true)
                || attackSpot(for: pill, near: tankTile).map { hasSlowWayOut(from: $0.tile, pill: pill) } ?? true)
        let needsWallTrees = needsWalls && requiresWallTrees(for: pill)
        if needsWalls, startTreeTripForTake(toward: pill.pos, goesFar: needsWallTrees) {
            return true
        }
        if needsWallTrees, stocks.trees < Int32(2 * wallTakeWalls), gameState.builder == .inTank {
            NSLog("[Brain] Pillbox %d waits: %d trees are too few for walls, and its owner defends it", pill.number,
                  stocks.trees)
            pillMemory.paused.pause(pill.pos, for: treeTripRetrySteps, at: tickCount)
            route.path = nil
            state = .scanning
            return true
        }
        if needsWalls, hasTrees(Int32(2 * wallTakeWalls), for: .takeWalls) {
            attack.wallsPlanned = true
            attack.take = wallPlan(for: pill)
            // A causeway over water costs more trees than the walls alone:
            // the tank gets them first, and plans again.
            // A plan that needs more trees than the tank holds is built in
            // stages: the tank fills up, and gets more when it runs out.
            if let take = attack.take, Int32(min(treesToBuild(take), kMaxTrees)) > stocks.trees,
               startTreeTrip(needed: Int32(min(treesToBuild(take), kMaxTrees)), resumesPillAttack: true) {
                NSLog("[Brain] Trees for a causeway of %d tiles to the walls of pillbox %d", take.causeway.count, pill.number)
                attack.wallsPlanned = false
                attack.take = nil
                return true
            }
        }
        if attack.take == nil, attack.spot == nil {
            let reason = reasonForNoWalls(attack, needsWalls: needsWalls)
            NSLog("[Brain] No walls for pillbox %d: %@", pill.number, reason)
            if needsWalls, attack.wallsPlanned {
                pillMemory.withoutWalls.pause(pill.number, for: usesCarriedPill ? carryingRetrySteps : pillRetrySteps,
                                              at: tickCount)
            }
            if canSaveCarriedPills(), !isSafeTakeInTheOpen(pill) {
                NSLog("[Brain] No attack on pillbox %d without walls while the tank carries %d pillboxes", pill.number,
                      stocks.pills)
                pillMemory.paused.pause(pill.pos, for: treeTripRetrySteps, at: tickCount)
                route.path = nil
                state = .scanning
                return true
            }
            if attack.countsOnWalls {
                NSLog("[Brain] Armour too low to finish pillbox %d without walls", pill.number)
                state = .scanning
                return true
            }
        }
        if let take = attack.take, attack.spot == nil {
            NSLog("[Brain] Walls for pillbox %d%@: %d, and %d against other pillboxes, firing from (%d, %d)",
                  pill.number, take.lane ? " (lane)" : "", take.walls.count, take.coverWalls.count, take.spot.x, take.spot.y)
            attack.spot = take.spot
            attack.wallsPlanTick = tickCount
            attack.phase = .buildingWalls(startTick: tickCount)
            route.restart()
            return true
        }
        return false
    }

    /// Returns the best plan for walls against `pill`, or nil when there is none.
    func wallPlan(for pill: PillInfo) -> WallTake? {
        // A lane take needs a carried pillbox for space #3: with two
        // walls alone it costs more armour than the other wall takes.
        let lane = Parameters.walls.laneTake && stocks.pills > 0
        // A friendly pillbox next to the target, such as a blocker from
        // an earlier pickup, is a wall already: the plan fires from
        // behind it, from any side, and may clear a forest spot.
        let blocker = Parameters.walls.useBlockers
            ? world.pills.first { $0.ownership == .friendly && $0.pos.floatDistance(to: pill.pos) <= 1.5 } : nil
        let blockerTake = blocker.flatMap {
            world.wallTake(at: pill, near: tankTile, minDistance: pillSpotMinDistance, maxDistance: pillSpotMaxDistance,
                           wallCount: wallCount(for: pill), allRound: true, through: $0.pos)
        }
        if let blocker, blockerTake != nil {
            NSLog("[Brain] Walls for pillbox %d from behind the friendly pillbox at (%d, %d)", pill.number,
                  blocker.pos.x, blocker.pos.y)
        }
        return blockerTake ?? (lane ? world.laneWallTake(at: pill, near: tankTile) : nil)
            ?? world.wallTake(at: pill, near: tankTile, minDistance: pillSpotMinDistance,
                              maxDistance: pillSpotMaxDistance, wallCount: wallCount(for: pill))
            // Without a plan on the near side, a spot on any side of the
            // pillbox: the path there goes round its range.
            ?? (Parameters.walls.wallSpotsFallback
                ? world.wallTake(at: pill, near: tankTile, minDistance: pillSpotMinDistance,
                                 maxDistance: pillSpotMaxDistance, wallCount: wallCount(for: pill), allRound: true)
                : nil)
    }

    /// Returns the reason for an attack without walls, for the log.
    func reasonForNoWalls(_ attack: PillAttack, needsWalls: Bool) -> String {
        return gameState.builder == .dead ? "the builder is dead"
            : attack.wallsPlanned && needsWalls ? "the planner found no walls"
            : attack.wallsPlanned ? "walls were planned before"
            : !needsWalls ? "walls are not needed"
            : treeSupply.tripPause.isActive(at: tankTile, now: tickCount) ? "too few trees, a trip failed lately"
            : !isOutOfPillFire ? "too few trees, in range of a pillbox"
            : gameState.builder != .inTank ? "too few trees, the builder is out"
            : "too few trees, no forest in reach"
    }

    /// The walls that the builder builds for one attack. Each wall stops 5
    /// shells and costs 2 trees. One wall next to the pillbox is the most
    /// robust, and a second wall costs another trip of the builder: in 24
    /// games of 30 minutes alone, two walls captured 157 pillboxes and one
    /// wall 174.
    var wallTakeWalls: Int { Int(Parameters.walls.wallCount) }

    /// The steps for which the tank may drive to the staging tile of a plan
    /// with walls before the time for the walls starts.
    var wallDriveTimeout: Int { 1500 }

    /// The steps after which the brain gives up building walls.
    var wallBuildTimeout: Int { 1500 }

    /// The steps that each road tile of a lane adds to `wallBuildTimeout`.
    var laneRoadTimeout: Int { 600 }

    /// The orders for one tile of a wall take after which the brain leaves a
    /// road out or ends the attack.
    var laneRoadMaxTries: Int { 3 }
}
