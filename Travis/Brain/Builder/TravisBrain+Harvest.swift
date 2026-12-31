//
//  TravisBrain+Harvest.swift
//  Travis
//

import Foundation

/// The choice of the forest that the builder harvests while the tank drives
/// or waits on a base.
///
/// Forest grows back on grass next to other forest: the grass tile with the
/// most forest neighbours grows first. So a cut in the middle of a forest
/// grows back soon, and a cut at its edge or of a lone tile grows back late.
/// With `Parameters.trees.baseForestTiles`, the builder keeps the forest near
/// friendly bases alive and takes the edges of the forest near enemy bases.
/// With `Parameters.trees.aheadTreeReach`, the builder chooses forest that it
/// can harvest while the tank drives on, by the time that each of them needs.
extension TravisBrain {
    /// The seconds that the builder works on a tile.
    var builderWorkSeconds: Float { 0.4 }
    /// The tiles of the path ahead that the timed harvest compares.
    var aheadTreePathTiles: Int { 12 }
    /// The tiles within `builderLeash` that the gap between the tank and its
    /// builder keeps free in a timed harvest, for the error of the estimate.
    var aheadTreeMargin: Float { 0.5 }
    /// The seconds from the order to the builder until it leaves the tank.
    var builderStartSeconds: Float { 0.2 }
    /// The forest neighbours that a tile near a friendly base must have
    /// before the builder cuts it.
    var keptForestNeighbours: Int { 5 }

    /// Returns the number of the 8 neighbours of `tile` that are forest.
    func forestNeighbours(of tile: TilePos) -> Int {
        var count = 0
        for dy in -1...1 {
            for dx in -1...1 where dx != 0 || dy != 0 {
                if world.isForestTile(at: TilePos(x: tile.x + dx, y: tile.y + dy)) { count += 1 }
            }
        }
        return count
    }

    /// Returns true when the forest at `tile` lies within
    /// `Parameters.trees.baseForestTiles` of a friendly base.
    func isNearFriendlyBase(_ tile: TilePos) -> Bool {
        let tiles = Parameters.trees.baseForestTiles
        return tiles > 0 && world.friendlyBases.contains { $0.pos.floatDistance(to: tile) <= tiles }
    }

    /// Returns true when the forest at `tile` lies within
    /// `Parameters.trees.baseForestTiles` of a hostile base.
    func isNearHostileBase(_ tile: TilePos) -> Bool {
        let tiles = Parameters.trees.baseForestTiles
        return tiles > 0 && world.bases.contains { $0.ownership == .hostile && $0.pos.floatDistance(to: tile) <= tiles }
    }

    /// Returns true when the builder may cut the forest at `tile`. Near a
    /// friendly base (`Parameters.trees.baseForestTiles`), it cuts only a tile
    /// with at least `keptForestNeighbours` forest neighbours, which grows
    /// back soon. Elsewhere it cuts any tile. With
    /// `Parameters.trees.nearestTreesFirst` it cuts any tile everywhere.
    func mayHarvest(_ tile: TilePos) -> Bool {
        Parameters.trees.nearestTreesFirst || !isThinHomeForest(tile)
    }

    /// Returns true when the forest at `tile` is near a friendly base and has
    /// fewer than `keptForestNeighbours` forest neighbours, so that it grows
    /// back late.
    private func isThinHomeForest(_ tile: TilePos) -> Bool {
        isNearFriendlyBase(tile) && forestNeighbours(of: tile) < keptForestNeighbours
    }

    /// The tiles of walk that thick forest is worth against lone forest.
    private var regrowthTiles: Float { 1 }
    /// The tiles of walk that thick forest is worth against thin forest near a
    /// friendly base (`isThinHomeForest`).
    private var thinHomeForestTiles: Float { 3 }

    /// Returns the cost of a harvest at `tile`, lower first. With
    /// `Parameters.trees.nearestTreesFirst`, it is the walk of the builder from the
    /// tank, in tiles of road that take as long, plus a little for forest that
    /// grows back late. Otherwise `harvestRank` comes first, and then
    /// `distance`.
    private func harvestCost(_ tile: TilePos, distance: Float) -> Float {
        guard Parameters.trees.nearestTreesFirst else { return 100 * Float(harvestRank(tile)) + distance }
        return builderWalkSeconds(from: gameState.tankposition, to: tile.vec2f) * BuilderForecast.walkSpeed
            + regrowthTiles * Float(8 - forestNeighbours(of: tile)) / 8
            + (isThinHomeForest(tile) ? thinHomeForestTiles : 0)
    }

    /// Returns the rank of the forest at `tile` for a harvest, lower first.
    /// Near a hostile base the builder takes lone tiles and edges first, so
    /// that the forest there grows back late. Elsewhere it takes the tiles
    /// with the most forest neighbours first, so that the forest grows back
    /// soon. Without `Parameters.trees.baseForestTiles`, and for a tank with
    /// fewer trees than `Parameters.trees.forestStopTrees`, every tile has the
    /// same rank, so that the nearest one comes first.
    func harvestRank(_ tile: TilePos) -> Int {
        guard Parameters.trees.baseForestTiles > 0,
              Float(stocks.trees) >= Parameters.trees.forestStopTrees else { return 0 }
        let neighbours = forestNeighbours(of: tile)
        return isNearHostileBase(tile) ? neighbours - 9 : 8 - neighbours
    }

    /// Returns true when the builder can cut the forest at `tile` from a tank
    /// that stands. A pillbox fires only at tanks, so with
    /// `Parameters.trees.fillsWhileWaiting` a pillbox near the forest does not count
    /// while the tank is out of the range of every pillbox.
    func builderCanCut(_ tile: TilePos) -> Bool {
        builderIsSafe(at: tile)
            || (Parameters.trees.fillsWhileWaiting && world.pillsInRange(tankTile).isEmpty && avoidsBuilderHazards(at: tile))
    }

    /// Returns the forest that the builder harvests while the tank waits, on a
    /// friendly base for example, or nil when there is none: unmined forest within
    /// `reach` tiles of the tank, `builderReach` by default, that the builder may cut (`mayHarvest`), can walk to
    /// and is safe on. The lowest `harvestCost` comes first.
    func baseHarvestForest(within reach: Float? = nil) -> TilePos? {
        let reach = reach ?? builderReach
        let radius = Int(reach.rounded(.up))
        var best: (tile: TilePos, cost: Float)?
        for dy in -radius...radius {
            for dx in -radius...radius {
                let spot = TilePos(x: tankTile.x + dx, y: tankTile.y + dy)
                let d = spot.floatDistance(to: tankTile)
                guard d <= reach, world.tile(at: spot) == .forestTile, !groundWork.failedRoads.contains(spot),
                      mayHarvest(spot) else { continue }
                let cost = harvestCost(spot, distance: d)
                if let current = best, current.cost <= cost { continue }
                guard world.builderCanWalk(from: gameState.tankposition, to: spot), builderCanCut(spot) else { continue }
                best = (spot, cost)
            }
        }
        return best?.tile
    }

    /// The trees that the builder gets while the tank waits on a friendly
    /// base: all that the tank can carry with `Parameters.trees.baseTreeFill`,
    /// else the target of the harvest on the way.
    var baseTreeTarget: Int32 {
        Parameters.trees.baseTreeFill ? Int32(kMaxTrees) - 1 : passingTreeTarget
    }

    /// Returns the seconds that the builder needs to walk in a straight line
    /// from `from` to `to`, by the terrain on the way.
    func builderWalkSeconds(from: Vec2f, to: Vec2f) -> Float {
        let length = distance(from, to)
        let steps = max(Int(length / 0.25), 1)
        let step = length / Float(steps)
        var seconds: Float = 0
        for i in 0..<steps {
            let t = (Float(i) + 0.5) / Float(steps)
            let pos = Vec2f(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t)
            seconds += step / world.builderSpeed(on: tilePosFromVec2f(pos))
        }
        return seconds
    }

    /// Returns the forest that the builder harvests while the tank drives,
    /// with `Parameters.trees.aheadTreeReach`, or nil when there is none. The
    /// forest lies within that many tiles of the tank, and the builder may
    /// cut it (`mayHarvest`), can walk to it and is safe on it.
    ///
    /// The tank waits as soon as its builder is more than `builderLeash`
    /// tiles away. So the brain moves the tank along the next
    /// `aheadTreePathTiles` tiles of its path at top speed, and the builder
    /// to the forest at its walk speed on the terrain, through its start and
    /// its work. A forest qualifies when the gap between them stays within
    /// `builderLeash` less `aheadTreeMargin` tiles until the work ends. After
    /// the work the builder walks after the tank, and it closes the gap off
    /// road. Top speed is the most that the tank can drive, so the gap is
    /// never larger than the estimate. The lowest `harvestCost` comes first,
    /// with the gap as the distance. The spare is the margin in tiles to the
    /// leash.
    func aheadHarvestForest() -> (tile: TilePos, spare: Float)? {
        let reach = Parameters.trees.aheadTreeReach
        guard reach > 0, let waypoints = route.path?.waypoints, !waypoints.isEmpty else { return nil }
        let here = waypoints.firstIndex(of: tankTile)
            ?? waypoints.indices.min { waypoints[$0].distance(to: tankTile) < waypoints[$1].distance(to: tankTile) }!
        var route: [(position: Vec2f, seconds: Float)] = [(gameState.tankposition, 0)]
        for tile in waypoints[min(here + 1, waypoints.count)..<min(here + 1 + aheadTreePathTiles, waypoints.count)] {
            let speed = world.tankSpeed(on: tile)
            guard speed > 0 else { break }
            let last = route[route.count - 1]
            route.append((tile.vec2f, last.seconds + distance(last.position, tile.vec2f) / speed))
        }
        func tankPosition(at seconds: Float) -> Vec2f {
            guard let next = route.firstIndex(where: { $0.seconds >= seconds }) else { return route[route.count - 1].position }
            guard next > 0 else { return route[0].position }
            let a = route[next - 1], b = route[next]
            let t = (seconds - a.seconds) / max(b.seconds - a.seconds, 0.001)
            return Vec2f(x: a.position.x + (b.position.x - a.position.x) * t, y: a.position.y + (b.position.y - a.position.y) * t)
        }
        let limit = builderLeash - aheadTreeMargin
        let radius = Int(reach.rounded(.up))
        var best: (tile: TilePos, cost: Float, gap: Float)?
        for dy in -radius...radius {
            for dx in -radius...radius {
                let spot = TilePos(x: tankTile.x + dx, y: tankTile.y + dy)
                guard distance(spot.vec2f, gameState.tankposition) <= reach, world.tile(at: spot) == .forestTile,
                      !groundWork.failedRoads.contains(spot), mayHarvest(spot) else { continue }
                // The builder walks to the forest, and stays there for its work.
                let walk = builderWalkSeconds(from: gameState.tankposition, to: spot.vec2f)
                let start = builderStartSeconds
                var gap: Float = 0
                for step in 1...4 {
                    let seconds = (start + walk) * Float(step) / 4
                    let walked = max(seconds - start, 0) / max(walk, 0.001)
                    let builder = Vec2f(x: gameState.tankposition.x + (spot.vec2f.x - gameState.tankposition.x) * walked,
                                        y: gameState.tankposition.y + (spot.vec2f.y - gameState.tankposition.y) * walked)
                    gap = max(gap, distance(builder, tankPosition(at: seconds)))
                }
                gap = max(gap, distance(spot.vec2f, tankPosition(at: start + walk + builderWorkSeconds)))
                guard gap <= limit else { continue }
                let cost = harvestCost(spot, distance: gap)
                if let current = best, current.cost <= cost { continue }
                guard world.builderCanWalk(from: gameState.tankposition, to: spot), builderIsSafe(at: spot) else { continue }
                best = (spot, cost, gap)
            }
        }
        return best.map { ($0.tile, builderLeash - $0.gap) }
    }

    /// The steps for which a spot where enemies took forest counts
    /// as the forest that the enemy uses.
    var enemyHarvestMemory: Int { 15000 }
    /// The steps between two scans of the map for forest that enemies cut.
    var forestScanInterval: Int { 250 }

    /// Notes the forest that enemies cut, with `Parameters.trees.deforestTiles`.
    /// Every `forestScanInterval` steps the brain compares the forest of its
    /// map with the forest of the last scan. Forest that became grass, and
    /// that the builder of the tank did not work on, counts as an enemy
    /// harvest. Shells that destroy forest count too.
    func noteEnemyHarvests() {
        guard Parameters.trees.deforestTiles > 0, tickCount % forestScanInterval == 0 else { return }
        let size = ForestWar.mapSize
        var forest = [Bool](repeating: false, count: size * size)
        for y in 0..<size {
            for x in 0..<size where world.tile(at: TilePos(x: x, y: y)) == .forestTile { forest[y * size + x] = true }
        }
        if let last = forestWar.lastForest {
            for index in 0..<(size * size) where last[index] && !forest[index] {
                let tile = TilePos(x: index % size, y: index / size)
                guard world.tile(at: tile) == .grassTile, !forestWar.ownWork.contains(tile) else { continue }
                if forestWar.enemyHarvests[tile] == nil {
                    NSLog("[Brain] Enemies took the forest at (%d, %d)", tile.x, tile.y)
                }
                forestWar.enemyHarvests[tile] = tickCount
            }
        }
        forestWar.lastForest = forest
    }

    /// Returns forest for the builder to cut, with the hostile base or the
    /// enemy harvest that it is near, or nil when there is none. With
    /// `Parameters.trees.deforestTiles`, the builder cuts the forest within
    /// that many tiles of a hostile base, and within half that many tiles of
    /// a spot where enemies took forest in the last
    /// `enemyHarvestMemory` steps. So an enemy has to walk further for the
    /// trees that repair its pillboxes and walls. It cuts whatever trees
    /// the tank has: the tank drops the trees above its limit. The forest is
    /// unmined and within `builderReach` of the tank, and the builder can
    /// walk to it and is safe on it. Forest that the enemy uses comes first.
    /// Then come lone tiles and edges, because the grass that they leave
    /// grows back last, and then the tiles nearest to the base or harvest.
    func deforestSpot() -> (tile: TilePos, near: TilePos)? {
        let tiles = Parameters.trees.deforestTiles
        guard tiles > 0, world.hasOpponents else { return nil }
        let bases = world.bases.filter { $0.ownership == .hostile && $0.pos.floatDistance(to: tankTile) <= builderReach + tiles }
            .map { $0.pos }
        let harvests = forestWar.enemyHarvests.filter { tickCount - $0.value <= enemyHarvestMemory }.map { $0.key }
            .filter { $0.floatDistance(to: tankTile) <= builderReach + tiles / 2 }
        guard !bases.isEmpty || !harvests.isEmpty else { return nil }
        let radius = Int(builderReach)
        var best: (tile: TilePos, near: TilePos, used: Int, neighbours: Int, distance: Float)?
        for dy in -radius...radius {
            for dx in -radius...radius {
                let spot = TilePos(x: tankTile.x + dx, y: tankTile.y + dy)
                guard spot.floatDistance(to: tankTile) <= builderReach, world.tile(at: spot) == .forestTile,
                      !groundWork.failedRoads.contains(spot) else { continue }
                let harvest = harvests.min { $0.floatDistance(to: spot) < $1.floatDistance(to: spot) }
                    .flatMap { $0.floatDistance(to: spot) <= tiles / 2 ? $0 : nil }
                let base = bases.min { $0.floatDistance(to: spot) < $1.floatDistance(to: spot) }
                    .flatMap { $0.floatDistance(to: spot) <= tiles ? $0 : nil }
                guard let near = harvest ?? base else { continue }
                let used = harvest == nil ? 1 : 0
                let d = near.floatDistance(to: spot)
                let neighbours = forestNeighbours(of: spot)
                if let current = best, (current.used, current.neighbours, current.distance) <= (used, neighbours, d) { continue }
                guard world.builderCanWalk(from: gameState.tankposition, to: spot), builderIsSafe(at: spot) else { continue }
                best = (spot, near, used, neighbours, d)
            }
        }
        return best.map { ($0.tile, $0.near) }
    }

    /// Returns true when the tank waits anyway, so that work of the builder
    /// costs it no time: it refuels, waits for a pillbox to cool, angers a
    /// pillbox, builds a boat or stands to defend, at less than 1 tile a
    /// second.
    func isInLull(_ gameState: GSRobotGameState) -> Bool {
        guard gameState.tankspeed < 1 else { return false }
        switch state {
        case .refueling, .angeringPill, .buildingBoat:
            return true
        case .defending(let defence):
            return tilePosFromVec2f(gameState.tankposition) == defence.stand
        default:
            return isCoolingPill
        }
    }

    /// The seconds that the builder keeps free at the end of a refuel.
    var lullMarginSeconds: Float { 1 }

    /// Returns true when the builder can work on `tile` and be back in the
    /// tank before the lull ends. Outside a refuel, or without
    /// `Parameters.trees.deforestLulls`, this is always true. On a refuel the
    /// base gives 5 armour a second up to 40, and then a shell each 8 steps
    /// up to 40. The walk there and back, the start and the work of the
    /// builder, with `lullMarginSeconds`, must take no longer.
    func fitsInLull(to tile: TilePos) -> Bool {
        guard Parameters.trees.deforestLulls, state.kind == .refueling else { return true }
        let armour = Float(max(0, kMaxArmor - Int(stocks.armour))) / 5
        let shells = Float(max(0, kMaxShells - Int(stocks.shells))) * 8 / 50
        let trip = builderStartSeconds + 2 * builderWalkSeconds(from: gameState.tankposition, to: tile.vec2f)
            + builderWorkSeconds + lullMarginSeconds
        return trip <= armour + shells
    }

    /// The pillboxes near which rubble counts as the place of an enemy wall.
    var deniedWallReach: Float { 2.5 }

    /// Returns a tile for a mine that denies the enemy, or nil when there is
    /// none, while the builder has laid fewer than `Parameters.trees.denyMines`
    /// such mines. An enemy builder that builds a road, a wall or a pillbox
    /// on a mine dies, and it does not see the mines of other players. So
    /// the builder mines the grass that it left when it cut forest near a
    /// hostile base, and the rubble of walls within `deniedWallReach` of a
    /// hostile pillbox. The tile lies within `builderReach` of the tank, and
    /// the builder can walk to it and is safe on it. The tank keeps 1 mine.
    func denyMineSpot() -> TilePos? {
        let limit = Int(Parameters.trees.denyMines)
        guard limit > 0, forestWar.deniedTiles.count < limit, world.hasOpponents, stocks.mines > 1 else { return nil }
        let cut = forestWar.cutTiles.filter { $0.floatDistance(to: tankTile) <= builderReach && world.tile(at: $0) == .grassTile }
        let pills = world.pills.filter { $0.ownership == .hostile && $0.pos.floatDistance(to: tankTile) <= builderReach + deniedWallReach }
        var rubble: [TilePos] = []
        let reach = Int(deniedWallReach.rounded(.up))
        for pill in pills {
            for dy in -reach...reach {
                for dx in -reach...reach {
                    let spot = TilePos(x: pill.pos.x + dx, y: pill.pos.y + dy)
                    if spot.floatDistance(to: pill.pos) <= deniedWallReach, spot.floatDistance(to: tankTile) <= builderReach,
                       world.tile(at: spot) == .rubbleTile { rubble.append(spot) }
                }
            }
        }
        let candidates = (rubble + cut.sorted { ($0.x, $0.y) < ($1.x, $1.y) })
            .filter { !forestWar.deniedTiles.contains($0) }
            .sorted { $0.floatDistance(to: tankTile) < $1.floatDistance(to: tankTile) }
        return candidates.first { world.builderCanWalk(from: gameState.tankposition, to: $0) && builderIsSafe(at: $0) }
    }
}

/// The forest that the brain contests with enemies: where enemy builders get
/// trees, the forest that the builder cut near hostile bases, and the tiles
/// that it mined to deny the enemy. Use it to keep an enemy short of trees
/// near its bases and pillboxes.
struct ForestWar {
    /// The step at which an enemy builder last worked on each forest tile.
    var enemyHarvests: [TilePos: Int] = [:]
    /// The forest tiles near hostile bases or enemy harvests that the builder
    /// cut.
    var cutTiles: Set<TilePos> = []
    /// The tiles that the builder mined to deny the enemy.
    var deniedTiles: Set<TilePos> = []
    /// The tiles on which the builder of the tank worked.
    var ownWork: Set<TilePos> = []
    /// The forest of the map at the last scan, by row, or nil before the
    /// first scan.
    var lastForest: [Bool]?
    /// The width and height of a map in tiles.
    static let mapSize = 256
}
