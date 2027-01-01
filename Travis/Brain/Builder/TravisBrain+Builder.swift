//
//  TravisBrain+Builder.swift
//  Travis
//
//  Uses the builder around friendly bases.
//

import Foundation
import BoloKit

/// The work that the builder went out for, to check when it comes back.
enum BuilderJob {
    /// Put a pillbox down on `spot`, when the tank carried `pillCount`
    /// pillboxes.
    case pill(spot: TilePos, pillCount: Int32)
    /// Build a road on `tile`, which was `before`.
    case road(tile: TilePos, before: GSTileType)
}

/// The progress of a job of the builder. The builder leaves the tank some
/// ticks after the command, so the result of a job shows only after the
/// builder has been out and is back.
struct BuilderJobProgress {
    /// The step count at which the brain sent the builder.
    let sentTick: Int
    /// True when the builder has left the tank since the command.
    var hasLeft = false
}

/// What the brain observes about its own builder while it is out of the tank,
/// and the limits of the waits for it.
struct BuilderWatch {
    /// The state of the builder on the previous step: 0 dead, 1 in the tank,
    /// 2 out of the tank.
    var lastState = BuilderPlace.inTank
    /// The position of the builder on this step, when it is out of the tank.
    var position = Vec2f(x: 0, y: 0)
    /// The step count at which the builder last left the tank, or nil while
    /// it is in the tank or dead.
    var outSince: Int?
    /// The builder state in the last step of the builder fetch check.
    var fetchState = BuilderPlace.inTank
    /// True when a new builder landed by parachute and is not back in the
    /// tank yet.
    var landed = false
    /// The step count at which the tank gives up the current fetch of the
    /// builder.
    var fetchDeadline = 0
    /// The tile where the tank meets a builder that stands in the range of a
    /// hostile pillbox, or nil when the tank drives to the builder itself.
    var meetingTile: TilePos?
    /// The step count from which the builder, out of the tank, cannot walk
    /// to the tank, or nil while it can.
    var blockedSince: Int?
    /// The step count until which the tank does not wait for its builder,
    /// after a failed fetch.
    var waitPausedUntil = 0
    /// The position of the builder when it last moved, and the step count
    /// of that move.
    var still = (position: Vec2f(x: 0, y: 0), tick: 0)
    /// The last step on which the tank stood still for its builder.
    var lastWaitStep = -10
    /// The step at which the tank began to wait at the edge of a pillbox
    /// range for its builder, or nil.
    var holdSince: Int?
}

extension TravisBrain {

    // MARK: - Builder

    /// The friendly pillboxes that the builder puts around each base.
    var pillsPerBase: Int { posture.pillsPerBase }
    /// The trees for one pillbox.
    var pillTrees: Int32 { 4 }
    /// The trees for one wall.
    var wallTrees: Int32 { 2 }
    /// The trees that the builder keeps for a pillbox when it builds roads.
    /// A road takes 2.
    var roadMinTrees: Int32 { pillTrees + 2 }
    /// The seconds that a road must save over the crossings of the tank so
    /// far, before the builder builds it.
    var minimumRoadSaving: Float { 4 }
    /// The distance from the tank within which the builder builds roads and
    /// gets trees.
    var builderReach: Float { 8 }
    /// The distance from the tank within which the builder gets trees while
    /// the tank drives. The builder walks back to the tank wherever it is.
    var passingTreeReach: Float { 3 }
    /// The distance from an enemy tank within which the builder does not
    /// work. An enemy tank can shoot the builder.
    var builderEnemyDistance: Float { 10 }
    /// As `builderEnemyDistance`, for a repair next to the tank: the builder is
    /// out for about a second.
    var closeRepairEnemyDistance: Float { 5 }
    /// The armour below which the builder repairs a friendly pillbox, and
    /// the distance from the base within which it does.
    var pillRepairBelow: Int { 12 }
    var pillRepairDistance: Float { 6 }
    /// The number of recent places of death that the world model avoids.
    var maxDeathSpots: Int { 8 }
    /// The distance from a spawn point within which the brain does not
    /// attack a live pillbox. A tank that spawns in a boat in the range of a
    /// hot pillbox dies before it can leave the range.
    var spawnSafetyDistance: Float { WorldModel.pillRange + 1 }

    /// Uses the builder. When an enemy tank is near, the builder puts a
    /// carried pillbox down at once (`nearEnemyPillSpot`). While the tank
    /// waits on a friendly base out of the
    /// range of hostile pillboxes, the builder puts carried pillboxes down
    /// around the base, where they defend it, and repairs damaged friendly
    /// pillboxes near it. It gets trees from forest nearby when the tank has
    /// few, from the forest that the tank crosses most first. With trees to
    /// spare, it builds roads on the slow tiles nearby that the tank crosses
    /// most. Away from a base, the builder repairs damaged friendly
    /// pillboxes nearby, and while the tank drives on foot, it gets trees
    /// from forest next to the tank when the tank has few. The builder works
    /// only on tiles that are safe (`builderIsSafe`).
    func useBuilder(cmd: GSRobotCommandState) {
        if gameState.builder != .inTank { builderJobProgress?.hasLeft = true }
        guard gameState.builder == .inTank else { return }
        if let job = builderJob, let progress = builderJobProgress {
            // A builder that has not left yet may still go. One that never
            // leaves did not take the job.
            guard progress.hasLeft || tickCount - progress.sentTick > builderStartSteps else { return }
            checkBuilderJob(job)
            builderJob = nil
        }
        guard cmd.buildercommand == .BUILDERNILL else { return }
        if let spot = urgentPillSpot() {
            NSLog("[Brain] Builder: pillbox at (%d, %d) before the tank dies, with %d armour", spot.x, spot.y, stocks.armour)
            builderJob = .pill(spot: spot, pillCount: stocks.pills)
            send(.BUILDERPILL, to: spot, cmd: cmd)
            return
        }
        guard isOutOfPillFire else { return }
        if let spot = nearEnemyPillSpot() {
            let enemyDistance = world.enemyTanks.map { distance($0.position, gameState.tankposition) }.min() ?? 0
            NSLog("[Brain] Builder: pillbox at (%d, %d), enemy tank near at %.1f tiles, %@, %d trees", spot.x, spot.y,
                  enemyDistance, "\(state.kind)", stocks.trees)
            builderJob = .pill(spot: spot, pillCount: stocks.pills)
            send(.BUILDERPILL, to: spot, cmd: cmd)
        } else if let spot = fieldPillSpot() {
            NSLog("[Brain] Builder: pillbox at (%d, %d), the map has no friendly base, %d trees", spot.x, spot.y,
                  stocks.trees)
            builderJob = .pill(spot: spot, pillCount: stocks.pills)
            send(.BUILDERPILL, to: spot, cmd: cmd)
        } else if let base = world.base(at: tankTile), base.ownership == .friendly {
            useBuilderOnBase(base, cmd: cmd)
        } else if buildsForts || Parameters.forts.repairsBlockers, state.kind != .angeringPill, let damaged = world.pills.first(where: { pill in
            pill.ownership == .friendly && pill.armorLevel < pillRepairBelow && mayRepair(pill)
                && distance(pill.pos.vec2f, gameState.tankposition) <= builderReach
                && builderCanRepair(pill) && world.builderCanWalk(from: gameState.tankposition, to: pill.pos)
        }), hasTrees(1, for: .repairPill) {
            NSLog("[Brain] Builder: repair pillbox at (%d, %d) on the way", damaged.pos.x, damaged.pos.y)
            send(.BUILDERPILL, to: damaged.pos, cmd: cmd)
        } else if let forest = forestStopTile() {
            NSLog("[Brain] Builder: trees at (%d, %d) in a stop at forest, %d trees", forest.x, forest.y, stocks.trees)
            if treeSupply.forestStopTick == nil { treeSupply.forestStopTick = tickCount }
            builderJob = .road(tile: forest, before: world.tile(at: forest))
            send(.BUILDERTREE, to: forest, cmd: cmd)
        } else if isCoolingPill, startCoolingWork(cmd: cmd) {
            // The builder works while a pillbox cools.
        } else if collectsTrees, let tile = enemyBaseMineSpot() {
            NSLog("[Brain] Builder: mine at (%d, %d) next to an enemy base", tile.x, tile.y)
            noteEnemyBaseMine(at: tile)
            send(.BUILDERMINE, to: tile, cmd: cmd)
        } else if collectsTrees || Parameters.trees.deforestLulls, !goesOnWater(),
                  !pathEntersPillRange(within: builderTripLookAhead),
                  startForestWar(cmd: cmd) {
            // The builder cuts or mines the forest of the enemy.
        } else if let forest = forestUnderWay(), stocks.trees < Int32(kMaxTrees) - 1,
                  collectsTrees, !goesOnWater(),
                  !treesFail(at: forest), builderIsSafe(at: forest),
                  treesNearRange || !pathEntersPillRange(within: builderTripLookAhead) {
            // Forest on the way slows the tank: a tree from it costs nothing
            // and clears the way.
            NSLog("[Brain] Builder: trees at (%d, %d) under the way", forest.x, forest.y)
            builderJob = .road(tile: forest, before: world.tile(at: forest))
            send(.BUILDERTREE, to: forest, cmd: cmd)
        } else if stocks.trees < passingTreeTarget, collectsTrees, !goesOnWater(),
                  let (forest, spare) = passingHarvestForest(),
                  treesNearRange || !pathEntersPillRange(within: builderTripLookAhead) {
            if let spare {
                NSLog("[Brain] Builder: trees at (%d, %d) on the way, %.1f tiles spare, %.1f away", forest.x, forest.y, spare,
                      distance(forest.vec2f, gameState.tankposition))
            } else {
                NSLog("[Brain] Builder: trees at (%d, %d) on the way", forest.x, forest.y)
            }
            builderJob = .road(tile: forest, before: world.tile(at: forest))
            send(.BUILDERTREE, to: forest, cmd: cmd)
        } else if let tile = routeMineSpot() {
            NSLog("[Brain] Builder: mine at (%d, %d) on a route of enemy tanks", tile.x, tile.y)
            mineWork.onRoutes.insert(tile)
            send(.BUILDERMINE, to: tile, cmd: cmd)
        }
    }

    /// Returns the forest that the builder harvests while the tank drives, or
    /// nil when there is none. With `Parameters.trees.aheadTreeReach` and a
    /// path, it is the forest of the timed harvest (`aheadHarvestForest`),
    /// with the tiles to spare. Otherwise it is the nearest forest within
    /// `passingTreeReach` that the builder may cut and is safe on, without a
    /// time.
    func passingHarvestForest() -> (tile: TilePos, spare: Float?)? {
        if Parameters.trees.aheadTreeReach > 0, route.path?.waypoints.isEmpty == false {
            return aheadHarvestForest().map { ($0.tile, $0.spare) }
        }
        guard let forest = world.nearestForest(to: tankTile, within: Int(passingTreeReach.rounded(.up))),
              distance(forest.vec2f, gameState.tankposition) <= passingTreeReach,
              !treesFail(at: forest), mayHarvest(forest), builderIsSafe(at: forest) else { return nil }
        return (forest, nil)
    }

    /// The times that enemy tanks must drive onto a tile before the builder
    /// mines it.
    var routeMineCrossings: Int { 3 }

    /// Returns a tile in reach of the builder for a mine on a route of enemy
    /// tanks, or nil when there is none: the tile that enemy tanks drove
    /// onto most often, at least `routeMineCrossings` times, that the tank
    /// itself never drove onto. The tile is grass, road, swamp, rubble or
    /// forest, away from friendly bases, and safe for the builder. The
    /// builder lays at most `routeMines` such mines in a game with other
    /// players.
    func routeMineSpot() -> TilePos? {
        let limit = Int(Parameters.forts.routeMines)
        guard limit > 0, mineWork.onRoutes.count < limit, world.hasOpponents, stocks.mines > 0,
              !enemyTraffic.isEmpty else { return nil }
        let position = gameState.tankposition
        let minable: [GSTileType] = [.grassTile, .roadTile, .swampTile, .rubbleTile, .forestTile]
        var best: (tile: TilePos, count: Int)?
        for (tile, _) in enemyTraffic.values.flatMap({ $0.counts }) {
            guard best?.tile != tile, !mineWork.onRoutes.contains(tile), traffic.count(at: tile) == 0,
                  distance(position, tile.vec2f) <= builderReach, minable.contains(world.tile(at: tile)) else { continue }
            let count = enemyTraffic.values.reduce(0) { $0 + $1.count(at: tile) }
            guard count >= routeMineCrossings, count > best?.count ?? 0,
                  !world.friendlyBases.contains(where: { $0.pos.floatDistance(to: tile) < 3 }),
                  builderIsSafe(at: tile), world.builderCanWalk(from: position, to: tile) else { continue }
            best = (tile, count)
        }
        return best?.tile
    }

    /// True when the builder gets trees on the way while the path ahead
    /// enters the range of a pillbox (`treesNearRange`). The tank stops at the
    /// edge of the range until the builder is back.
    var treesNearRange: Bool { Parameters.trees.treesNearRange }

    /// True when the tank drives on foot and the builder can get trees on
    /// the way: in a driving state, or on the way to a pillbox before any
    /// walls.
    var collectsTrees: Bool {
        if isDrivingState { return true }
        guard Parameters.trees.treesInAttacks, let attack = state.pillAttack,
              case .approaching = attack.phase else { return false }
        return attack.take == nil
    }

    /// True when the tank waits out of the range of a pillbox for it to cool:
    /// between two sorties, behind walls that stand, or before the way to a
    /// base.
    var isCoolingPill: Bool {
        guard Parameters.sorties.coolingWork else { return false }
        if state.kind == .retreatingToRefuel {
            return Parameters.trees.fillsWhileWaiting && refuel.waitsForCalm
        }
        guard let attack = state.pillAttack else { return false }
        switch attack.phase {
        case .cooling:
            return true
        case .buildingWalls:
            // Behind walls that stand, the tank waits only for the pillbox.
            guard Parameters.trees.fillsWhileWaiting, let take = attack.take,
                  world.pillsInRange(tankTile).isEmpty else { return false }
            return wallProgress(of: take).missing.isEmpty
        default:
            return false
        }
    }

    /// Sends the builder for trees from the forest within `builderReach`
    /// until the tank is full with `Parameters.trees.fillsWhileWaiting`, else up
    /// to `treeBudget`, or else for a road on a busy slow tile. Returns true
    /// when the builder goes out.
    func startCoolingWork(cmd: GSRobotCommandState) -> Bool {
        let position = gameState.tankposition
        if Parameters.trees.fillsWhileWaiting, stocks.trees < Int32(kMaxTrees) - 1, let forest = baseHarvestForest() {
            NSLog("[Brain] Builder: trees at (%d, %d) while a pillbox cools, %d trees", forest.x, forest.y, stocks.trees)
            builderJob = .road(tile: forest, before: world.tile(at: forest))
            send(.BUILDERTREE, to: forest, cmd: cmd)
            return true
        }
        if !Parameters.trees.fillsWhileWaiting, stocks.trees < treeBudget,
           let forest = roadSpot(from: position, forestOnly: true)
            ?? world.nearestForest(to: tankTile, within: Int(builderReach)),
           !treesFail(at: forest), builderIsSafe(at: forest),
           world.builderCanWalk(from: position, to: forest) {
            NSLog("[Brain] Builder: trees at (%d, %d) while a pillbox cools", forest.x, forest.y)
            builderJob = .road(tile: forest, before: world.tile(at: forest))
            send(.BUILDERTREE, to: forest, cmd: cmd)
            return true
        }
        if let tile = roadSpot(from: position, forestOnly: false), hasTrees(roadMinTrees, for: .road) {
            NSLog("[Brain] Builder: road at (%d, %d) while a pillbox cools", tile.x, tile.y)
            builderJob = .road(tile: tile, before: world.tile(at: tile))
            send(.BUILDERROAD, to: tile, cmd: cmd)
            return true
        }
        return false
    }

    var isDrivingState: Bool {
        switch state {
        case .navigatingToBase, .exploring, .retreatingToRefuel, .scanning:
            return true
        case .attackingBase, .refueling, .escaping, .attackingPill, .fightingTank, .buildingBoat, .angeringPill,
             .fetchingBuilder, .repairingPill, .spiking, .landingWork, .gettingTrees, .defending, .shootingBuilder:
            return false
        }
    }

    /// Uses the builder while the tank waits on the friendly `base`.
    private func useBuilderOnBase(_ base: BaseInfo, cmd: GSRobotCommandState) {
        let position = gameState.tankposition
        // In quick expansion, the tank keeps one pillbox to block the
        // shells of the next pillbox that it attacks.
        // A blocker helps only while a live hostile pillbox is left to take.
        let keepsBlocker = (posture.keepsBlocker && !isSecuringHome
            && (Parameters.pickup.protectCarriedPills ? blockerHasUse
                : world.pills.contains { $0.ownership == .hostile && $0.armorLevel > 0 })) || keepsSpikePill
        if stocks.pills > (keepsBlocker ? 1 : 0), !savesPillsForHome(on: base),
           hasTrees(pillTrees, for: .placePill),
           let spot = pillSpot(around: base, fort: fortBase(near: tankTile)),
           startPillWork(on: spot, cmd: cmd) {
            // The builder is out for the pillbox or for the work before it.
        } else if let damaged = world.pills.first(where: { pill in
            pill.ownership == .friendly && pill.armorLevel < pillRepairBelow && mayRepair(pill)
                && pill.pos.floatDistance(to: base.pos) <= pillRepairDistance
                && builderCanRepair(pill) && world.builderCanWalk(from: position, to: pill.pos)
        }), hasTrees(1, for: .repairPill) {
            // The builder repairs a damaged pillbox near the base, at about
            // 1 tree for each 4 armour.
            NSLog("[Brain] Builder: repair pillbox at (%d, %d)", damaged.pos.x, damaged.pos.y)
            send(.BUILDERPILL, to: damaged.pos, cmd: cmd)
        } else if layCoverMine(cmd: cmd) {
            // The builder mines the rubble of a wall that was cover.
        } else if fortWork.moat.shot == nil, let dig = moatSpot(around: base) {
            NSLog("[Brain] Builder: mine at (%d, %d) for the moat of the base at (%d, %d)", dig.x, dig.y,
                  base.pos.x, base.pos.y)
            fortWork.moat.mined.insert(dig)
            fortWork.moat.ordered[dig] = tickCount
            send(.BUILDERMINE, to: dig, cmd: cmd)
        } else if let mine = fortMineSpot(around: base) {
            NSLog("[Brain] Builder: mine at (%d, %d) round the base at (%d, %d)", mine.x, mine.y, base.pos.x, base.pos.y)
            send(.BUILDERMINE, to: mine, cmd: cmd)
        } else if Parameters.trees.deforestLulls,
                  startForestWar(cmd: cmd) {
            // The builder cuts or mines the forest of the enemy while the tank waits.
        } else if stocks.trees < baseTreeTarget,
                  let forest = Parameters.trees.baseForestTiles > 0
                    ? baseHarvestForest()
                    : roadSpot(from: position, forestOnly: true) ?? world.nearestForest(to: tankTile, within: Int(builderReach)),
                  builderIsSafe(at: forest) {
            NSLog("[Brain] Builder: trees at (%d, %d)", forest.x, forest.y)
            builderJob = .road(tile: forest, before: world.tile(at: forest))
            send(.BUILDERTREE, to: forest, cmd: cmd)
        } else if let tile = roadSpot(from: position, forestOnly: false), hasTrees(roadMinTrees, for: .road) {
            NSLog("[Brain] Builder: road at (%d, %d), crossed %d times", tile.x, tile.y, traffic.count(at: tile))
            builderJob = .road(tile: tile, before: world.tile(at: tile))
            send(.BUILDERROAD, to: tile, cmd: cmd)
        }
    }

    /// Returns a tile near the friendly `base` for a mine, or nil when the
    /// builder lays no mine there. Mines go round a base that friendly
    /// pillboxes cover, while other players are in the game, up to
    /// `Parameters.forts.fortMines`. The tiles that an attacker of those
    /// pillboxes uses come first: the firing ring of each pillbox, where a
    /// tank stops to shoot, and the tiles near it, where a builder builds
    /// walls. An enemy builder that builds a wall or a road on a mine dies. Then come forest
    /// tiles, with `Parameters.forts.forestMines`, and road tiles near the base: enemy
    /// tanks drive on roads. A tile that the
    /// tank drove onto stays free, so that the tank keeps its own ways in and
    /// out.
    func fortMineSpot(around base: BaseInfo) -> TilePos? {
        let limit = Int(Parameters.forts.fortMines)
        let guards = world.pills.filter { $0.ownership == .friendly && $0.armorLevel > 0
            && $0.pos.floatDistance(to: base.pos) <= WorldModel.pillRange }
        guard limit > 0, world.hasOpponents, stocks.mines >= Int32(kMaxMines / 2), gameState.builder == .inTank,
              guards.count >= 2 else { return nil }
        let position = gameState.tankposition
        let reach = Self.fortMineReach
        var mined = 0
        var spots: [(tile: TilePos, score: Float)] = []
        for dy in -reach...reach {
            for dx in -reach...reach {
                let tile = TilePos(x: base.pos.x + dx, y: base.pos.y + dy)
                let d = tile.floatDistance(to: base.pos)
                guard d >= 2, d <= Float(reach) else { continue }
                let kind = world.tile(at: tile)
                if BuilderHazards.isMined(kind) { mined += 1; continue }
                // Forest near the fort is where enemy builders get trees.
                let forest = kind == .forestTile && Parameters.forts.forestMines
                guard forest || [.roadTile, .grassTile, .swampTile, .rubbleTile, .craterTile].contains(kind),
                      world.base(at: tile) == nil, !world.pills.contains(where: { $0.pos == tile }),
                      traffic.count(at: tile) == 0, !roadFails(at: tile), !fortWork.moat.mined.contains(tile) else { continue }
                // The firing ring of a guard pillbox, where the tank of an
                // attacker can back away, and the tiles for its walls.
                let ring = guards.contains { pill in
                    let r = tile.floatDistance(to: pill.pos)
                    return r >= kMaxRange - 0.7 && r <= kMaxRange && world.hasRoomBehind(tile, awayFrom: pill.pos)
                }
                let wallTile = guards.contains { pill in
                    let r = tile.floatDistance(to: pill.pos)
                    return r >= 1.5 && r <= 3.6
                }
                let score: Float = (ring ? 0 : wallTile ? 10 : forest ? 15 : kind == .roadTile ? 20 : 30) + d
                spots.append((tile, score))
            }
        }
        guard mined < limit else { return nil }
        return spots.sorted { $0.score < $1.score }.map(\.tile).first { tile in
            builderIsSafe(at: tile) && world.builderCanWalk(from: position, to: tile)
        }
    }

    /// The distance from a base within which the builder lays mines round
    /// it, in tiles: far enough for the firing rings of its pillboxes.
    static let fortMineReach = 10

    /// Sends the builder out for the pillbox on `spot`, or for the work that
    /// comes before it: cutting forest or building a bridge. Returns true
    /// when the builder goes out. Returns false when the tank must do the
    /// work, as with a wall, or lacks the trees for it.
    private func startPillWork(on spot: PillSpot, cmd: GSRobotCommandState) -> Bool {
        let tile = spot.tile
        // The tank shoots the walls that make room first.
        if spot.openings.contains(where: { world.isWall(at: $0) }) { return false }
        switch spot.preparation {
        case .ready, .road:
            NSLog("[Brain] Builder: pillbox at (%d, %d)", tile.x, tile.y)
            builderJob = .pill(spot: tile, pillCount: stocks.pills)
            send(.BUILDERPILL, to: tile, cmd: cmd)
        case .cutForest:
            NSLog("[Brain] Builder: cutting the forest at (%d, %d) for a pillbox", tile.x, tile.y)
            builderJob = .road(tile: tile, before: world.tile(at: tile))
            send(.BUILDERTREE, to: tile, cmd: cmd)
        case .buildBridge:
            guard hasTrees(roadMinTrees, for: .bridge) else { return false }
            NSLog("[Brain] Builder: bridge at (%d, %d) for a pillbox", tile.x, tile.y)
            builderJob = .road(tile: tile, before: world.tile(at: tile))
            send(.BUILDERROAD, to: tile, cmd: cmd)
        case .shootWall:
            return false
        }
        return true
    }

    /// Returns the forest tile under the tank or on the next 2 tiles of its
    /// path, or nil.
    func forestUnderWay() -> TilePos? {
        if world.tile(at: tankTile) == .forestTile { return tankTile }
        guard let waypoints = route.path?.waypoints, !waypoints.isEmpty else { return nil }
        let here = waypoints.nearestIndex(to: tankTile)
        return waypoints[min(here + 1, waypoints.count)..<min(here + 3, waypoints.count)]
            .first { world.tile(at: $0) == .forestTile }
    }

    /// Sends the builder to cut forest that the enemy uses (`deforestSpot`),
    /// or else to lay a mine that denies the enemy (`denyMineSpot`). With
    /// `Parameters.trees.deforestLulls`, it does so only in a lull
    /// (`isInLull`), and on a refuel only when the builder is back before
    /// the refuel ends (`fitsInLull`). Returns true when the builder goes
    /// out.
    func startForestWar(cmd: GSRobotCommandState) -> Bool {
        if Parameters.trees.deforestLulls, !isInLull(gameState) { return false }
        if let cut = deforestSpot(), fitsInLull(to: cut.tile) {
            NSLog("[Brain] Builder: cut the forest at (%d, %d) near (%d, %d), %d trees, %@", cut.tile.x, cut.tile.y,
                  cut.near.x, cut.near.y, stocks.trees, "\(state.kind)")
            forestWar.cutTiles.insert(cut.tile)
            builderJob = .road(tile: cut.tile, before: world.tile(at: cut.tile))
            send(.BUILDERTREE, to: cut.tile, cmd: cmd)
            return true
        }
        if let tile = denyMineSpot(), fitsInLull(to: tile) {
            NSLog("[Brain] Builder: mine at (%d, %d) to deny the enemy, on %@", tile.x, tile.y,
                  world.tile(at: tile) == .rubbleTile ? "rubble" : "cut forest")
            forestWar.deniedTiles.insert(tile)
            send(.BUILDERMINE, to: tile, cmd: cmd)
            return true
        }
        return false
    }

    /// Sends the builder to `tile` with `command`.
    private func send(_ command: GSBuilderOperation, to tile: TilePos, cmd: GSRobotCommandState) {
        cmd.buildercommand = command
        lastBuilderJobName = builderJobName(command)
        if Parameters.trees.deforestTiles > 0 { forestWar.ownWork.insert(tile) }
        cmd.builderx = Int32(tile.x)
        cmd.buildery = Int32(tile.y)
    }

    /// Returns a short name of a builder operation, for the log.
    private func builderJobName(_ command: GSBuilderOperation) -> String {
        switch command {
        case .BUILDERTREE: return "trees"
        case .BUILDERROAD: return "road"
        case .BUILDERWALL: return "wall"
        case .BUILDERPILL: return "pillbox"
        case .BUILDERMINE: return "mine"
        default: return "other"
        }
    }

    /// The steps after a command within which the builder leaves the tank.
    var builderStartSteps: Int { 25 }

    /// Records a job that the builder did not do, so that the builder does
    /// not try it again. Call this when the builder is back in the tank.
    private func checkBuilderJob(_ job: BuilderJob) {
        switch job {
        case .pill(let spot, let pillCount):
            // When the builder took a pillbox out and still carries it, the
            // placement failed.
            if stocks.pills >= pillCount {
                NSLog("[Brain] Builder: pillbox at (%d, %d) was not placed", spot.x, spot.y)
                fortWork.failedPlacements.insert(spot)
            }
        case .road(let tile, let before):
            if world.tile(at: tile) == before {
                NSLog("[Brain] Builder: no change at (%d, %d)", tile.x, tile.y)
                if before == .forestTile { noteFailedTrees(at: tile) } else { noteFailedRoad(at: tile) }
            }
        }
    }

    /// Returns true when the builder can work on `tile` safely: no hostile
    /// pillbox covers `tile`, no enemy tank is within `builderEnemyDistance`
    /// of it, and the walk from `origin` to `tile` does not come near the
    /// fire line of a friendly pillbox, a shell in flight, a visible mine, or
    /// a tile that may hold a hidden mine. `origin` is the place where the
    /// builder leaves the tank, and the tank is there by default.
    func builderIsSafe(at tile: TilePos, from origin: Vec2f? = nil) -> Bool {
        return world.pillsThreatening(tile).isEmpty && avoidsBuilderHazards(at: tile, from: origin)
    }

    /// Returns true when the builder can repair the friendly `pill`. With
    /// `Parameters.forts.repairsBlockers`, a hostile pillbox in range of it does
    /// not count while the tank itself is out of the range of every pillbox:
    /// then no pillbox fires.
    func builderCanRepair(_ pill: PillInfo) -> Bool {
        guard Parameters.forts.repairsBlockers else { return builderIsSafe(at: pill.pos) }
        let isClose = distance(pill.pos.vec2f, gameState.tankposition) <= Parameters.forts.closeRepairTiles
        return avoidsBuilderHazards(at: pill.pos, enemyDistance: isClose ? closeRepairEnemyDistance : builderEnemyDistance)
            && (world.pillsThreatening(pill.pos).isEmpty || world.pillsInRange(tankTile).isEmpty)
    }

    /// Returns true when no enemy tank, shell, mine or fire line endangers a
    /// builder that walks from `origin` to `tile` and works there.
    /// - Parameter enemyDistance: The distance of an enemy tank from `tile` that is
    ///   too near, or nil for `builderEnemyDistance`.
    func avoidsBuilderHazards(at tile: TilePos, from origin: Vec2f? = nil, enemyDistance: Float? = nil) -> Bool {
        return !hazards.threatens(from: origin ?? lastTankPosition, to: tile, world: world)
            && !(Parameters.forts.predictsPillFire
                 && hazards.shellsThreaten(from: origin ?? lastTankPosition, to: tile, world: world))
            && !world.enemyTanks.contains { distance($0.position, tile.vec2f) < enemyDistance ?? builderEnemyDistance }
            && !world.routeCrossesFireLine(from: origin ?? lastTankPosition, to: tile.vec2f)
    }

    /// Returns the tile within `builderReach` of `position` where a road
    /// saves the most time over the crossings of the tank so far, or nil
    /// when no tile saves `minimumRoadSaving` seconds. The builder must reach
    /// the tile safely. With `forestOnly`, only forest counts: there the
    /// builder gets trees.
    func roadSpot(from position: Vec2f, forestOnly: Bool) -> TilePos? {
        var best: TilePos?
        var bestSaving = minimumRoadSaving
        for (tile, count) in traffic.counts {
            guard distance(tile.vec2f, position) <= builderReach,
                  !forestOnly || world.tile(at: tile) == .forestTile,
                  let saving = world.roadSaving(at: tile) else { continue }
            let total = Float(count) * saving
            guard total > bestSaving, !roadFails(at: tile), builderIsSafe(at: tile),
                  world.builderCanWalk(from: position, to: tile) else { continue }
            best = tile
            bestSaving = total
        }
        return best
    }
}
