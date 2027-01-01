import Foundation

/// Work at one tile on the way. A builder that dies comes back by parachute,
/// slowly, to the tile where its tank was at the moment of the death. A
/// builder that lands inside walls cannot get out. So the tank shoots a way in
/// before its own builder lands, and the builder walls in the landing tile of
/// an enemy builder that the tank killed: a wall on the tile itself is enough.
/// The tank also shoots a wall near a friendly pillbox that an attacker could
/// use as cover, and the builder mines the rubble.
struct LandingWork {
    /// The kinds of work at a landing tile.
    enum Kind: Equatable {
        /// Open a way to the landing tile of the own builder.
        case clear
        /// Wall in the landing tile of the builder of an enemy player.
        case trap(player: Int)
        /// Shoot a wall that an attacker could fire from behind at the
        /// friendly pillbox with this number, and mine the rubble.
        case cover(pill: Int)
        /// Shoot down the friendly pillbox with this number, a blocker from
        /// an attack that is over, so that the tank picks it up again.
        case retrieve(pill: Int)
    }

    /// The tile where the builder lands.
    let tile: TilePos
    let kind: Kind
    /// The step at which the work started.
    let startTick: Int
    /// True while the tank waits for its builder near the landing tile.
    var waiting = false
    /// For a cover wall: the tile from which the tank shoots it, or nil when
    /// the tank shoots it from where it was at the start.
    var firingTile: TilePos?
    /// For a cover wall: the step of the first shot, or nil before it.
    var shotTick: Int?
}

/// The tile where the new builder of an enemy player lands, and the step of
/// the kill.
struct EnemyLanding {
    let tile: TilePos
    let tick: Int
}

/// The places near pillboxes and landing tiles where the brain changes the
/// ground: the landing tiles of builders, and the cover that it left behind.
struct LandingMemory {
    /// The tile where the own builder lands after its death, while it is in
    /// the air.
    var own: TilePos?
    /// The tiles where the builders that the tank shot land, by player.
    var enemies: [Int: EnemyLanding] = [:]
    /// The step until which the tank does not go for walls that cover an
    /// attacker, after it got stuck on the way to one.
    var coverPausedUntil = 0
    /// The rubble of walls that were cover against friendly pillboxes, for the
    /// builder to mine.
    var coverMines: Set<TilePos> = []
    /// The carried pillboxes that the builder put down as blockers in an
    /// attack, by tile, with the number of the pillbox under attack.
    var blockers: [TilePos: Int] = [:]
    /// The blockers that the tank shot down to pick up, with the step of
    /// the last shot.
    var retrievedBlockers: [Int: Int] = [:]
    /// The work that another goal interrupted, until the brain gives it up.
    var interrupted: LandingWork?
}

extension TravisBrain {

    /// The most distance in tiles from which the tank shoots a wall that is
    /// cover against a friendly pillbox.
    var coverShotDistance: Float { 5 }

    /// The steps that the work at a landing tile may take: 60 seconds.
    var landingWorkSteps: Int { 3000 }
    /// The distance in tiles within which the tank goes to a landing tile.
    var landingWorkDistance: Float { 25 }

    /// The steps after a kill for which the tank counts the new builder of a
    /// player as in the air: 2 minutes. A parachute takes about 2.7 seconds
    /// for each tile from a random start point.
    var enemyLandingSteps: Int { 6000 }

    /// Returns true when the new builder of `player` may still be in the
    /// air: the tank has not seen it walk since `landing`.
    func enemyBuilderIsInTheAir(player: Int, landing: EnemyLanding) -> Bool {
        tickCount - landing.tick <= enemyLandingSteps
            && !world.enemyBuilders.contains(where: { $0.player == player && !$0.isParachute })
    }

    /// Returns true when a builder on `tile` cannot walk away: the tile is a
    /// wall, or every tile next to it is a wall, a pillbox or water.
    func landingIsClosed(_ tile: TilePos) -> Bool {
        if world.isWall(at: tile) { return true }
        return landingNeighbours(of: tile).allSatisfy { !builderCanStep(onto: $0) }
    }

    /// Returns the 8 tiles next to `tile`.
    func landingNeighbours(of tile: TilePos) -> [TilePos] {
        (-1...1).flatMap { dy in (-1...1).compactMap { dx in
            dx == 0 && dy == 0 ? nil : TilePos(x: tile.x + dx, y: tile.y + dy)
        } }
    }

    /// Returns true when a walking builder can step onto `tile`.
    func builderCanStep(onto tile: TilePos) -> Bool {
        if world.pills.contains(where: { $0.pos == tile && $0.armorLevel > 0 }) { return false }
        switch world.tile(at: tile) {
        case .wallTile, .damagedWallTile, .riverTile, .seaTile, .minedSeaTile, .boatTile:
            return false
        default:
            return true
        }
    }

    /// Notes the death of the own builder: the new builder lands on the tile
    /// of the tank. Call this in the step in which the builder dies.
    func noteOwnBuilderDeath() {
        guard Parameters.builder.landingWork else { return }
        landings.own = tilePosFromVec2f(gameState.tankposition)
    }

    /// Notes the death of the builder of `player`, which the tank shot: the
    /// new builder lands on the tile of that player's tank, when the tank is
    /// in view.
    func noteEnemyBuilderKill(player: Int) {
        guard Parameters.builder.landingWork,
              let tank = world.enemyTanks.first(where: { $0.player == player }) else { return }
        let tile = tilePosFromVec2f(tank.position)
        landings.enemies[player] = EnemyLanding(tile: tile, tick: tickCount)
        NSLog("[Brain] The builder of player %d lands at (%d, %d)", player, tile.x, tile.y)
    }

    /// Starts work at a landing tile when the tank travels and the work is
    /// safe: a way in to the landing tile of the own builder, when walls
    /// close it in, or walls round the landing tile of an enemy builder that
    /// is still in the air.
    func considerLandingWork() {
        guard Parameters.builder.landingWork else { return }
        if gameState.builder != .dead { landings.own = nil }
        // Work that another goal ended does not start again.
        if let work = landings.interrupted {
            // A way in for the own builder may start again while the builder
            // is in the air.
            if case .trap(let player) = work.kind { landings.enemies[player] = nil }
            if case .cover = work.kind { fortWork.failedPlacements.insert(work.tile) }
            if case .retrieve = work.kind { landings.blockers[work.tile] = nil }
            landings.interrupted = nil
        }
        for (player, landing) in landings.enemies where !enemyBuilderIsInTheAir(player: player, landing: landing) {
            landings.enemies[player] = nil
        }
        guard [.scanning, .navigatingToBase, .exploring].contains(state.kind),
              gameState.tankhasboat == 0, stocks.armour >= defendMinArmour else { return }
        if let tile = landings.own, landingIsClosed(tile), world.pillsThreatening(tile).isEmpty,
           isOutOfPillFire,
           tile.floatDistance(to: tankTile) <= landingWorkDistance, stocks.shells > Int32(kLowShellsThreshold) {
            NSLog("[Brain] Walls close in the landing tile (%d, %d) of the builder — opening a way", tile.x, tile.y)
            route.path = nil
            state = .landingWork(LandingWork(tile: tile, kind: .clear, startTick: tickCount))
            return
        }
        if let (pill, wall, firing) = coverWall() {
            if let firing {
                NSLog("[Brain] Driving to (%d, %d) to shoot the wall at (%d, %d), cover against pillbox %d",
                      firing.x, firing.y, wall.x, wall.y, pill)
            } else {
                NSLog("[Brain] Shooting the wall at (%d, %d), cover against pillbox %d", wall.x, wall.y, pill)
            }
            var work = LandingWork(tile: wall, kind: .cover(pill: pill), startTick: tickCount)
            work.firingTile = firing
            route.path = nil
            state = .landingWork(work)
            return
        }
        if let (pill, firing) = blockerToRetrieve() {
            NSLog("[Brain] Shooting down the blocker pillbox %d at (%d, %d) to pick it up again", pill.number,
                  pill.pos.x, pill.pos.y)
            var work = LandingWork(tile: pill.pos, kind: .retrieve(pill: pill.number), startTick: tickCount)
            work.firingTile = firing
            route.path = nil
            state = .landingWork(work)
            return
        }
        for (player, landing) in landings.enemies {
            let tile = landing.tile
            let walls = trapWalls(around: tile)
            guard let walls, !walls.isEmpty,
                  world.pillsThreatening(tile).isEmpty, tile.floatDistance(to: tankTile) <= landingWorkDistance,
                  !world.enemyTanks.contains(where: { distance($0.position, tile.vec2f) < builderEnemyDistance }),
                  hasTrees(Int32(walls.count) * wallTrees, for: .landingWalls)
            else { continue }
            NSLog("[Brain] Walling in the landing tile (%d, %d) of the builder of player %d: %d walls",
                  tile.x, tile.y, player, walls.count)
            route.path = nil
            state = .landingWork(LandingWork(tile: tile, kind: .trap(player: player), startTick: tickCount))
            return
        }
    }

    /// The shells that the tank keeps when it shoots a wall that is cover: those of
    /// a pillbox attack (`Parameters.forts.coverKeepsShells`), or only those to
    /// defend itself while an enemy tank is near a friendly pillbox and can use
    /// the wall now.
    private var coverShellReserve: Int32 {
        let enemyIsNear = world.enemyTanks.contains { enemy in
            world.pills.contains { $0.ownership == .friendly && $0.armorLevel > 0
                && distance(enemy.position, $0.pos.vec2f) <= coverEnemyDistance }
        }
        return Parameters.forts.coverKeepsShells && !enemyIsNear ? Int32(pillAttackMinShells) : Int32(kLowShellsThreshold)
    }
    /// The distance in tiles from a friendly pillbox within which an enemy tank can
    /// soon use a wall as cover.
    private var coverEnemyDistance: Float { 20 }

    /// Returns the nearest wall within `clearCover` tiles that an attacker
    /// could fire from behind at a friendly pillbox, with the number of that
    /// pillbox and the tile to shoot it from, or nil when there is none or
    /// the tank lacks the shells for it. The firing tile is nil when the
    /// tank can shoot the wall from where it is, 1.5 to `coverShotDistance`
    /// tiles away. Else it is a tile from which a shell reaches the wall
    /// (`coverFiringTile`). Walls where the work ended once do not count.
    func coverWall() -> (pill: Int, wall: TilePos, firing: TilePos?)? {
        let reach = Parameters.forts.clearCover
        guard reach > 0, world.hasOpponents, tickCount >= landings.coverPausedUntil,
              stocks.shells >= pillWallMinShells + coverShellReserve,
              isOutOfPillFire else { return nil }
        var best: (pill: Int, wall: TilePos, firing: TilePos?, cost: Float)?
        for pill in world.pills where pill.ownership == .friendly && pill.armorLevel > 0
            && pill.pos.floatDistance(to: tankTile) <= reach + 4 {
            for wall in world.coverWalls(near: pill) where !fortWork.failedPlacements.contains(wall) {
                let d = distance(gameState.tankposition, wall.vec2f)
                guard d <= reach, d < best?.cost ?? .infinity, world.pillsThreatening(wall).isEmpty else { continue }
                if d >= 1.5, d <= coverShotDistance, world.shellPathIsClear(from: gameState.tankposition, to: wall) {
                    best = (pill.number, wall, nil, d)
                } else if Parameters.forts.coverDrives, let firing = coverFiringTile(for: wall) {
                    // A drive costs more than a shot from where the tank is.
                    let cost = firing.floatDistance(to: tankTile) + coverShotDistance
                    if cost < best?.cost ?? .infinity { best = (pill.number, wall, firing, cost) }
                }
            }
        }
        return best.map { ($0.pill, $0.wall, $0.firing) }
    }

    /// Returns a blocker pillbox to shoot down and pick up again, with the
    /// tile to shoot it from, or nil when there is none. A blocker is a
    /// carried pillbox that the builder put down in an attack
    /// (`landings.blockers`). It is shot down when that attack is over, as the
    /// target is friendly, and the blocker stands more than 4.5 tiles from
    /// every friendly base: near a base, it guards the base. The tank needs
    /// the shells for its armour and a reserve, and a pillbox shoots back
    /// only at enemies.
    func blockerToRetrieve() -> (pill: PillInfo, firing: TilePos?)? {
        guard Parameters.walls.retrieveBlockers, isOutOfPillFire else { return nil }
        var best: (pill: PillInfo, firing: TilePos?, cost: Float)?
        for (tile, target) in landings.blockers {
            guard let pill = world.pills.first(where: { $0.pos == tile && $0.ownership == .friendly }) else {
                landings.blockers[tile] = nil
                continue
            }
            guard isDoneBlocker(pill, target: target) else { continue }
            let d = distance(gameState.tankposition, tile.vec2f)
            if d >= 1.5, d <= coverShotDistance, world.pillsInRange(tankTile).isEmpty,
               world.shellPathIsClear(from: gameState.tankposition, to: tile) {
                if d < best?.cost ?? .infinity { best = (pill, nil, d) }
            } else if let firing = coverFiringTile(for: tile) {
                let cost = firing.floatDistance(to: tankTile) + coverShotDistance
                if cost < best?.cost ?? .infinity { best = (pill, firing, cost) }
            }
        }
        return best.map { ($0.pill, $0.firing) }
    }

    /// Returns true when the friendly `pill` has done its work as a blocker
    /// against the pillbox with the number `target`, and the tank is near it
    /// with the shells to shoot it down (see `blockerToRetrieve`).
    private func isDoneBlocker(_ pill: PillInfo, target: Int) -> Bool {
        // A target that the player no longer sees on the map is carried.
        return (world.pill(number: target).map { $0.ownership == .friendly } ?? true) && pill.armorLevel > 0
            && stocks.shells >= Int32(pill.armorLevel) + Int32(kLowShellsThreshold) + 2
            && !guardsBase(pill) && !enemyMayTake(pill)
            && pill.pos.floatDistance(to: tankTile) <= landingWorkDistance
    }

    /// Returns true when `pill` stands near a friendly base, where it guards the
    /// base.
    private func guardsBase(_ pill: PillInfo) -> Bool {
        world.bases.contains { $0.ownership == .friendly && $0.pos.floatDistance(to: pill.pos) <= 4.5 }
    }

    /// The distance in tiles from an enemy tank to a pillbox within which the
    /// tank may shoot it down and pick it up soon.
    private var blockerEnemyDistance: Float { 14 }

    /// Returns true when an enemy tank is near enough to take `pill` soon.
    private func enemyMayTake(_ pill: PillInfo) -> Bool {
        world.enemyTanks.contains { distance($0.position, pill.pos.vec2f) <= blockerEnemyDistance }
    }

    /// Returns true when the builder may repair the friendly `pill` outside the
    /// wall work of an attack. A blocker is only repaired near a friendly base,
    /// where it stays, or when an enemy tank may take it. Any other blocker is
    /// to be picked up again, and armour on it only costs shells.
    func mayRepair(_ pill: PillInfo) -> Bool {
        guard !isRetrieving(pill.number) else { return false }
        guard Parameters.walls.retrieveBlockers, landings.blockers[pill.pos] != nil else { return true }
        return guardsBase(pill) || enemyMayTake(pill)
    }

    /// Returns true when the brain shoots down the friendly pillbox with
    /// `number` to pick it up, now or soon, so the builder does not repair it.
    func isRetrieving(_ number: Int) -> Bool {
        if Parameters.walls.retrieveBlockers, let pill = world.pill(number: number), pill.ownership == .friendly,
           let target = landings.blockers[pill.pos], isDoneBlocker(pill, target: target) { return true }
        if case .retrieve(let pill)? = (state.landingWork ?? landings.interrupted)?.kind, pill == number { return true }
        return landings.retrievedBlockers[number].map { tickCount - $0 <= landingWorkSteps } ?? false
    }

    /// Returns the tile nearest to the tank from which a shell reaches
    /// `wall`, 2.5 to 4.5 tiles from it, or nil when there is none. The
    /// tank can drive onto the tile, the tile is not water, and it is out of
    /// the range of every hostile pillbox.
    func coverFiringTile(for wall: TilePos) -> TilePos? {
        var best: (tile: TilePos, dist: Float)?
        for dy in -4...4 {
            for dx in -4...4 {
                let tile = TilePos(x: wall.x + dx, y: wall.y + dy)
                let d = tile.floatDistance(to: wall)
                guard d >= 2.5, d <= 4.5, tile.floatDistance(to: tankTile) < best?.dist ?? .infinity,
                      !world.isWaterTile(at: tile), !world.isWall(at: tile), !world.holdsMine(tile),
                      world.movementCost(at: tile) != nil,
                      world.pillsInRange(tile).isEmpty, world.shellPathIsClear(from: tile.vec2f, to: wall) else { continue }
                best = (tile, tile.floatDistance(to: tankTile))
            }
        }
        return best?.tile
    }

    /// Sends the builder to mine the nearest tile in `landings.coverMines` that it can
    /// reach safely, when the tank has mines. Tiles that are mined or that
    /// hold a wall again leave the list. Returns true when the builder goes
    /// out.
    func layCoverMine(cmd: GSRobotCommandState) -> Bool {
        landings.coverMines = landings.coverMines.filter { !BuilderHazards.isMined(world.tile(at: $0)) && !world.isWall(at: $0) }
        guard stocks.mines > 0, gameState.builder == .inTank else { return false }
        let position = gameState.tankposition
        guard let tile = landings.coverMines.filter({
            distance(position, $0.vec2f) <= builderReach && builderIsSafe(at: $0) && world.builderCanWalk(from: position, to: $0)
        }).min(by: { distance(position, $0.vec2f) < distance(position, $1.vec2f) }) else { return false }
        NSLog("[Brain] Builder: mine at (%d, %d), where a wall was cover", tile.x, tile.y)
        landings.coverMines.remove(tile)
        cmd.sendBuilder(.BUILDERMINE, to: tile)
        return true
    }

    /// Returns the tiles that still need a wall so that a builder that lands
    /// on `tile` cannot walk away, or nil when a tile that needs one cannot
    /// take a wall. A builder that lands on a wall cannot leave it, so one
    /// wall on the tile is enough; else every tile next to it that a builder
    /// can step onto needs one. An empty list means that the tile is walled
    /// in.
    func trapWalls(around tile: TilePos) -> [TilePos]? {
        if world.isWall(at: tile) { return [] }
        if world.canBuildWall(at: tile) { return [tile] }
        guard builderCanStep(onto: tile), world.base(at: tile) == nil else { return nil }
        var walls: [TilePos] = []
        for side in landingNeighbours(of: tile) where builderCanStep(onto: side) {
            guard world.canBuildWall(at: side) else { return nil }
            walls.append(side)
        }
        return walls
    }

    /// Does the work at a landing tile: drives to it and shoots the walls on
    /// the way in, or drives near it and sends the builder to wall it in, one
    /// wall at a time.
    func handleLandingWork(cmd: GSRobotCommandState) {
        guard let work = state.landingWork, tickCount - work.startTick <= landingWorkSteps,
              isOutOfPillFire else {
            NSLog("[Brain] The work at a wall or landing tile ends: %@",
                  isOutOfPillFire ? "it takes too long" : "a pillbox fires at the tank")
            endLandingWork()
            return
        }
        switch work.kind {
        case .clear:
            clearOwnLanding(work, cmd: cmd)
        case .cover:
            removeCover(work, cmd: cmd)
        case .retrieve(let number):
            retrieveBlocker(number, work: work, cmd: cmd)
        case .trap(let player):
            trapEnemyBuilder(of: player, work: work, cmd: cmd)
        }
    }

    /// Opens a way to the landing tile of the own builder, while the builder is in
    /// the air.
    func clearOwnLanding(_ work: LandingWork, cmd: GSRobotCommandState) {
        guard gameState.builder == .dead, landingIsClosed(work.tile) else {
            NSLog("[Brain] The landing tile (%d, %d) is open", work.tile.x, work.tile.y)
            landings.own = nil
            endLandingWork()
            return
        }
        // A wall on the landing tile itself: the tank shoots it from where
        // it is, when it can.
        if world.isWall(at: work.tile), gameState.tankhasboat == 0,
           distance(gameState.tankposition, work.tile.vec2f) <= wallShootDistance,
           distance(gameState.tankposition, work.tile.vec2f) >= 1.5,
           world.shellPathIsClear(from: gameState.tankposition, to: work.tile) {
            shoot(wall: work.tile, cmd: cmd)
            updateLandingWork { $0.waiting = true }
            return
        }
        updateLandingWork { $0.waiting = false }
        if route.needsPlan {
            guard planPathToTarget(from: tankTile, to: work.tile, breakWalls: true, wallShells: 1) else {
                endLandingWork()
                return
            }
        }
        if let path = route.path, !path.isEmpty {
            followPathBreakingWalls(path, cmd: cmd, tolerance: SteeringController.exactPath)
        }
    }

    /// Shoots a wall that covers an attacker of a friendly pillbox to rubble, and
    /// has the builder mine the rubble.
    func removeCover(_ work: LandingWork, cmd: GSRobotCommandState) {
        if world.isWall(at: work.tile) {
            guard shootsLandingTile(work, limit: pillWallTimeout, cmd: cmd) else {
                fortWork.failedPlacements.insert(work.tile)
                endLandingWork()
                return
            }
            return
        }
        fortWork.failedPlacements.insert(work.tile)
        // The wall is rubble: the builder mines it as soon as it is free.
        landings.coverMines.insert(work.tile)
        if gameState.builder == .inTank, cmd.buildercommand == .BUILDERNILL { _ = layCoverMine(cmd: cmd) }
        endLandingWork()
    }

    /// Shoots down the friendly pillbox `number` that was a blocker, so that the
    /// tank can pick it up.
    func retrieveBlocker(_ number: Int, work: LandingWork, cmd: GSRobotCommandState) {
        guard let pill = world.pill(number: number), pill.ownership == .friendly, pill.pos == work.tile else {
            landings.blockers[work.tile] = nil
            endLandingWork()
            return
        }
        if pill.armorLevel == 0 {
            // The pillbox is dead: the tank picks it up next.
            NSLog("[Brain] The blocker pillbox %d is down — picking it up", number)
            landings.blockers[work.tile] = nil
            landings.retrievedBlockers[number] = tickCount
            endLandingWork()
            return
        }
        guard shootsLandingTile(work, limit: 2 * pillWallTimeout, cmd: cmd) else {
            landings.blockers[work.tile] = nil
            endLandingWork()
            return
        }
    }

    /// Drives to the firing tile of `work` and shoots its tile, for at most `limit`
    /// steps. Returns false when there is no path or no shot, or when the time is
    /// over.
    func shootsLandingTile(_ work: LandingWork, limit: Int, cmd: GSRobotCommandState) -> Bool {
        let dist = distance(gameState.tankposition, work.tile.vec2f)
        let inShot = dist >= 1.5 && dist <= coverShotDistance + 1
            && world.shellPathIsClear(from: gameState.tankposition, to: work.tile)
        // On the way to the firing tile, the tank shoots once the tile is
        // close and the target is in its shot.
        if let firing = work.firingTile, work.shotTick == nil,
           !(inShot && firing.floatDistance(to: tankTile) <= 1.5) {
            if route.needsPlan, !planPathToTarget(from: tankTile, to: firing) { return false }
            if let path = route.path, !path.isEmpty {
                followPathOverRoads(path, cmd: cmd, tolerance: SteeringController.exactPath)
            }
            return true
        }
        let shotTick = work.shotTick ?? tickCount
        guard inShot, tickCount - shotTick <= limit else { return false }
        updateLandingWork { $0.shotTick = shotTick }
        shoot(wall: work.tile, cmd: cmd)
        updateLandingWork { $0.waiting = true }
        return true
    }

    /// Walls in the landing tile of the builder of `player`, one wall at a time,
    /// while that builder is in the air.
    func trapEnemyBuilder(of player: Int, work: LandingWork, cmd: GSRobotCommandState) {
        guard let landing = landings.enemies[player], enemyBuilderIsInTheAir(player: player, landing: landing),
              let walls = trapWalls(around: work.tile) else {
            endLandingWork()
            return
        }
        guard let next = walls.min(by: { $0.floatDistance(to: tankTile) < $1.floatDistance(to: tankTile) }) else {
            NSLog("[Brain] The landing tile (%d, %d) of the builder of player %d is walled in",
                  work.tile.x, work.tile.y, player)
            landings.enemies[player] = nil
            endLandingWork()
            return
        }
        guard hasTrees(wallTrees, for: .landingWall) else {
            endLandingWork()
            return
        }
        let near = distance(next.vec2f, gameState.tankposition) <= builderReach - 1
        updateLandingWork { $0.waiting = near }
        if near {
            cmd.decelerate = true
            if gameState.builder == .inTank, cmd.buildercommand == .BUILDERNILL,
               builderIsSafe(at: next), world.builderCanWalk(from: gameState.tankposition, to: next) {
                NSLog("[Brain] Builder: wall at (%d, %d) round the landing tile", next.x, next.y)
                cmd.sendBuilder(.BUILDERWALL, to: next)
            }
            return
        }
        if route.needsPlan {
            guard planPathToTarget(from: tankTile, to: work.tile, breakWalls: false) else {
                endLandingWork()
                return
            }
        }
        if let path = route.path, !path.isEmpty {
            followPathOverRoads(path, cmd: cmd, tolerance: SteeringController.travelTolerance)
        }
    }

    /// Changes the work in progress at a landing tile.
    private func updateLandingWork(_ change: (inout LandingWork) -> Void) {
        guard var work = state.landingWork else { return }
        change(&work)
        state = .landingWork(work)
    }

    /// Ends the work at a landing tile and goes back to travel.
    func endLandingWork() {
        if let work = state.landingWork {
            // Each work gets one try.
            switch work.kind {
            case .trap(let player): landings.enemies[player] = nil
            case .retrieve: landings.blockers[work.tile] = nil
            case .cover: fortWork.failedPlacements.insert(work.tile)
            case .clear: landings.own = nil
            }
        }
        route.path = nil
        state = .scanning
        landings.interrupted = nil
    }
}
