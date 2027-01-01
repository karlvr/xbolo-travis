//
//  WorldModel.swift
//  XBolo
//
//  Interprets the raw game state into structured, useful information.
//

import Foundation
import BoloKit

// MARK: - World Model

class WorldModel {
    private(set) var bases: [BaseInfo] = []
    private(set) var pills: [PillInfo] = []
    private(set) var friendlyBases: [BaseInfo] = []
    private(set) var hostileBases: [BaseInfo] = []
    private(set) var neutralBases: [BaseInfo] = []
    private(set) var hasBoat: Bool = false
    /// True when the builder can lay road on a river tile ahead of the tank:
    /// the builder is in the tank, the tank has trees for a few tiles, and
    /// `bridgePaths` is on. A path then counts a river tile as a road with
    /// a wait for the builder.
    private(set) var canBridgeRivers: Bool = false
    /// True when the tank must get across water fast, for example to reach
    /// a base to refuel: a river road may then use the last trees. The
    /// owner of the world model sets it before each update.
    var urgentCrossing = false
    /// True when the tank can replace the shells that it spends on walls soon.
    /// The owner of the world model sets it before each update.
    var shellsArePlentiful = false
    /// The conditions under which the tank wades through rivers, or nil when its
    /// stocks matter more than its way.
    var wading: Wading?

    /// What makes a river tile unsafe for a tank that wades through it.
    struct Wading {
        /// The numbers of the pillboxes that fire fast: a wall does not stop
        /// their shells for as long as the tank needs in the water.
        let hotPills: Set<Int>
        /// The distance in tiles from an enemy tank within which the tank does
        /// not wade.
        let enemyDistance: Float
    }
    /// The tile on which the builder lays a mine now, or nil. It counts as mined
    /// from the order on, before the map shows the mine.
    private(set) var plannedMine: TilePos?

    /// Notes the order of this step to the builder: the tile of a mine, or nil for
    /// every other order and for none. `isBuilderOut` is true while the builder
    /// still does an earlier order. Call this at the end of each step.
    func notePlannedMine(_ tile: TilePos?, isBuilderOut: Bool) {
        if tile != nil || !isBuilderOut { plannedMine = tile }
    }

    /// Returns true when `tile` shows a mine, or gets one from the builder now.
    func holdsMine(_ tile: TilePos) -> Bool {
        tile == plannedMine || BuilderHazards.isMined(self.tile(at: tile))
    }

    /// True when the tank has the shells to shoot mines on its path.
    private(set) var canClearMines: Bool = false
    /// The tanks of players who are not allies, that the player sees now.
    /// A tank that hides in forest is among them while its builder showed the
    /// place lately (`isHidden`).
    private(set) var enemyTanks: [EnemyTank] = []
    /// The enemy tanks that hide in forest.
    private(set) var hiddenTanks = HiddenTanks()
    /// The places of the tanks that hide in forest, by player.
    private var hiddenPlaces: [Int: Vec2f] = [:]
    /// The mines that enemy builders probably laid. `tile(at:)` shows them.
    private(set) var suspectedMines = SuspectedMines()

    /// Forgets where the tank of `player` hides. Use this when its builder died.
    func forgetHiddenTank(of player: Int) { hiddenTanks.forget(player) }

    /// Notes a shot of the tank at a mine on `tile`.
    func noteMineShot(at tile: TilePos, tick: Int) { suspectedMines.noteShot(at: tile, tick: tick) }
    /// The motion of the visible enemy tanks over the last ticks.
    private var tankMotion = TankMotionTracker()
    /// The builders of players who are not allies, out of their tanks, that
    /// the player sees now.
    private(set) var enemyBuilders: [EnemyBuilder] = []
    /// The motion of the visible enemy builders over the last ticks.
    private var builderMotion = TankMotionTracker()
    /// For each visible enemy builder, its position and the tick from which
    /// it has stood there.
    private var builderStill: [Int: (position: Vec2f, since: Int32)] = [:]
    /// The lines along which live friendly pillboxes fire at enemy tanks now.
    /// A tank or a builder on one is in danger.
    private(set) var fireLines: [FireLine] = []
    /// The numbers of the pillboxes that fire much faster than a calm one,
    /// because a tank hit them recently. Set this before the pathfinder
    /// runs.
    var hotPills: Set<Int> = [] {
        didSet {
            if hotPills != oldValue {
                dangerCache.removeAll(keepingCapacity: true)
                boatDangerCache.removeAll(keepingCapacity: true)
            }
        }
    }
    /// How much more a hot pillbox counts in `dangerCost` than a calm one.
    static let hotPillDangerFactor: Float = 4.0
    /// The fire interval in ticks of each pillbox that fires faster than a
    /// calm one, by number. Round the intervals coarsely, because each
    /// change clears the stored danger of all tiles. Set this before the
    /// pathfinder runs.
    var pillIntervals: [Int: Float] = [:] {
        didSet {
            if pillIntervals != oldValue {
                dangerCache.removeAll(keepingCapacity: true)
                boatDangerCache.removeAll(keepingCapacity: true)
            }
        }
    }
    /// The number of the pillbox that the tank attacks, or nil. Its fire is
    /// part of the cost of the attack, which the attack weighs, so paths do
    /// not count it.
    var attackedPill: Int? {
        didSet {
            if attackedPill != oldValue {
                dangerCache.removeAll(keepingCapacity: true)
                boatDangerCache.removeAll(keepingCapacity: true)
            }
        }
    }
    /// The time in seconds that the tank takes to cross a tile of cost 1 (a
    /// road tile) at full speed.
    static let costUnitSeconds: Float = 1 / kRoadMaxSpeed
    /// The cost of the armour of one hit, in the time units of a road tile:
    /// the time on a base to get the armour back.
    static let repairCost: Float = 6
    /// The armour that one pillbox shell takes from a tank.
    static let armourPerHit: Float = 5
    /// True when the tank is in a hurry, so that time counts more than armour:
    /// pillbox fire on a path then costs as much as for a tank with full
    /// armour, except for the hit that would kill the tank. Set this before
    /// the pathfinder runs.
    var inHurry = false {
        didSet {
            if inHurry != oldValue {
                dangerCache.removeAll(keepingCapacity: true)
                boatDangerCache.removeAll(keepingCapacity: true)
            }
        }
    }
    /// The tiles where the tank died recently. A place where the tank died
    /// once is likely to kill it again, for reasons that the danger of
    /// pillboxes does not show, so tiles near it count as dangerous.
    var deathSpots: [TilePos] = [] {
        didSet {
            if deathSpots != oldValue {
                dangerCache.removeAll(keepingCapacity: true)
                boatDangerCache.removeAll(keepingCapacity: true)
            }
        }
    }
    /// Tiles that stopped the tank although the map shows them as passable,
    /// such as a hostile base with armour or the tile of an enemy tank, and
    /// the step count at which each tile opens again. Paths do not use them.
    private(set) var blockedTiles: [TilePos: Int] = [:]

    /// Closes `tile` to paths until the step count `until`. A tile that is
    /// closed for longer stays closed for longer.
    func block(_ tile: TilePos, until: Int) {
        blockedTiles[tile] = max(blockedTiles[tile] ?? until, until)
    }

    /// Opens the blocked tiles whose time is over at the step count `now`.
    func openBlockedTiles(at now: Int) {
        if blockedTiles.contains(where: { $0.value <= now }) {
            blockedTiles = blockedTiles.filter { $0.value > now }
        }
    }

    /// Returns true when deep water is on three or four sides of `pos`. The map
    /// shows a pillbox and not the ground under it, but a dead pillbox there
    /// most likely fell from a tank that drowned: the next tank drowns on the
    /// same tile.
    func liesInDeepWater(_ pos: TilePos) -> Bool {
        [(0, -1), (0, 1), (-1, 0), (1, 0)].filter { isDeepWater(at: TilePos(x: pos.x + $0.0, y: pos.y + $0.1)) }.count >= 3
    }

    /// Returns true when a tank can drive the straight line from `from` to the
    /// centre of `target`: nothing that stops a tank stands on its tiles.
    func driveLineIsClear(from: Vec2f, to target: TilePos) -> Bool {
        let end = target.vec2f
        let steps = max(Int(distance(from, end) / 0.1), 1)
        return (0...steps).allSatisfy { i in
            let t = Float(i) / Float(steps)
            return tankSpeed(on: tilePosFromVec2f(Vec2f(x: from.x + (end.x - from.x) * t, y: from.y + (end.y - from.y) * t))) > 0
        }
    }

    /// Returns true when the straight line from `from` to the centre of
    /// `target` crosses a blocked tile, `target` included.
    func lineCrossesBlockedTile(from: Vec2f, to target: TilePos) -> Bool {
        guard !blockedTiles.isEmpty else { return false }
        let end = target.vec2f
        let steps = max(Int(distance(from, end) / 0.1), 1)
        for i in 0...steps {
            let t = Float(i) / Float(steps)
            let pos = tilePosFromVec2f(Vec2f(x: from.x + (end.x - from.x) * t, y: from.y + (end.y - from.y) * t))
            if blockedTiles[pos] != nil { return true }
        }
        return false
    }

    /// The danger of a tile within `deathSpotRadius` tiles of a death spot.
    static let deathSpotDanger: Float = 10.0
    static let deathSpotRadius: Float = 3.0
    /// The number of bases and pillboxes whose tiles the player has not
    /// seen. A pillbox that a tank carries does not count. While this is
    /// more than 0, exploration can find more targets.
    private(set) var unseenTargets = 0
    /// The number of bases whose tiles the player has not seen.
    private(set) var unseenBases = 0
    /// The risk that the brain takes. The owner of the world model sets it,
    /// and `armourFactor` follows it.
    var risk = RiskProfile.alone
    /// True when a player who is not an ally is in the game.
    private(set) var hasOpponents = false
    /// The numbers of the connected players who are not allies.
    private(set) var opponentPlayers: [Int] = []
    /// How much more the brain fears pillbox fire than at full armour: 1 at
    /// full armour (40), 4 at 10 armour, and at most the highest factor of
    /// `risk`.
    var armourFactor: Float {
        min(Float(kMaxArmor) / Float(max(tankArmour, 5)), risk.maxArmourFactor)
    }
    /// The armour of the tank at the last update.
    private(set) var tankArmour: Int32 = Int32(kMaxArmor)

    private(set) var tiles: UnsafeMutablePointer<GSTileType>?

    /// The distance in tiles at which a pillbox fires at a tank. It is also
    /// the distance that a pillbox shell flies from the pillbox.
    static let pillRange: Float = 8.5

    /// The danger of each tile that the pathfinder asked for. It stays valid
    /// while the pills and the boat do not change.
    var dangerCache: [TilePos: Float] = [:]
    /// The danger of water tiles for a tank in a boat, as `dangerCache`.
    var boatDangerCache: [TilePos: Float] = [:]
    /// The pills and the boat that `dangerCache` was made for.
    private var dangerSignature: [Int] = []
    private(set) var width: Int = 0
    private(set) var height: Int = 0

    /// Update the world model from the current game state.
    func update(from gameState: GSRobotGameState) {
        tiles = gameState.visibletiles
        width = Int(gameState.worldwidth)
        height = Int(gameState.worldheight)
        hasBoat = gameState.tankhasboat != 0
        canClearMines = gameState.tankshells > Int32(kLowShellsThreshold) && gameState.tankhasboat == 0
        // Forest near the tank gives the trees on the way: 4 trees each.
        canBridgeRivers = Parameters.roads.bridgePaths && Parameters.roads.riverRoads && gameState.builder == .inTank
            && (gameState.tanktrees >= 6 || (urgentCrossing && gameState.tanktrees >= 2)
                || nearestForest(to: tilePosFromVec2f(gameState.tankposition), within: Self.bridgeForestReach) != nil)
        let playerList = UnsafeBufferPointer(start: gameState.players, count: Int(gameState.playerscount))
        hasOpponents = playerList.contains { $0.connected && !$0.allied }
        opponentPlayers = playerList.indices.filter { playerList[$0].connected && !playerList[$0].allied }
        tankArmour = gameState.tankarmor

        bases.removeAll()
        pills.removeAll()
        friendlyBases.removeAll()
        hostileBases.removeAll()
        neutralBases.removeAll()

        // The lists in the game state give each base and pillbox that the
        // player has seen, with the owner as the status panels show it.
        let baseList = UnsafeBufferPointer(start: gameState.bases, count: Int(gameState.basescount))
        let pillList = UnsafeBufferPointer(start: gameState.pills, count: Int(gameState.pillscount))
        unseenBases = baseList.filter { $0.x < 0 }.count
        unseenTargets = unseenBases + pillList.filter { $0.x < 0 && !$0.carried }.count
        for (number, base) in baseList.enumerated() where base.x >= 0 {
            let ownership: BaseInfo.Ownership = base.friendly ? .friendly : (base.owner < 0 ? .neutral : .hostile)
            let info = BaseInfo(number: number, pos: TilePos(x: Int(base.x), y: Int(base.y)), ownership: ownership)
            bases.append(info)
            switch ownership {
            case .friendly: friendlyBases.append(info)
            case .hostile: hostileBases.append(info)
            case .neutral: neutralBases.append(info)
            }
        }
        enemyTanks.removeAll()
        let tankList = UnsafeBufferPointer(start: gameState.tanks, count: Int(gameState.tankscount))
        let tankPlayers = UnsafeBufferPointer(start: gameState.tankplayers, count: Int(gameState.tankscount))
        let tankSpeeds = UnsafeBufferPointer(start: gameState.tankspeeds, count: Int(gameState.tankscount))
        for i in 0..<tankList.count {
            let player = Int(tankPlayers[i])
            if player < playerList.count && playerList[player].allied { continue }
            tankMotion.observe(player: player, position: tankList[i].position, tick: gameState.tick)
            if let motion = tankMotion.motion(of: player) {
                enemyTanks.append(EnemyTank(player: player, position: tankList[i].position, velocity: motion.velocity,
                                            turnRate: motion.turnRate))
                continue
            }
            // Tank.direction rounds down, so the heading is one step higher.
            let angle = Float((Int(tankList[i].direction) + 1) & 15) * .pi / 8
            let velocity = Vec2f(x: cosf(angle) * tankSpeeds[i], y: -sinf(angle) * tankSpeeds[i])
            enemyTanks.append(EnemyTank(player: player, position: tankList[i].position, velocity: velocity, turnRate: 0))
        }
        tankMotion.forget(except: Set(enemyTanks.map { $0.player }))
        enemyBuilders.removeAll()
        let builderList = UnsafeBufferPointer(start: gameState.builders, count: Int(gameState.builderscount))
        let builderPlayers = UnsafeBufferPointer(start: gameState.builderplayers, count: Int(gameState.builderscount))
        for i in 0..<builderList.count {
            let player = Int(builderPlayers[i])
            if player < playerList.count && playerList[player].allied { continue }
            let position = builderList[i].position
            builderMotion.observe(player: player, position: position, tick: gameState.tick)
            if let still = builderStill[player], distance(still.position, position) < 0.01 {
                // The builder stands where it stood.
            } else {
                builderStill[player] = (position, gameState.tick)
            }
            let stillTicks = Int(gameState.tick - (builderStill[player]?.since ?? gameState.tick))
            let isStill = stillTicks > 0
            enemyBuilders.append(EnemyBuilder(
                player: player, position: position,
                velocity: isStill ? Vec2f(x: 0, y: 0) : builderMotion.motion(of: player)?.velocity ?? Vec2f(x: 0, y: 0),
                stillTicks: isStill ? stillTicks : nil, isParachute: builderList[i].isParachute.boolValue))
        }
        let visibleBuilders = Set(enemyBuilders.map { $0.player })
        builderMotion.forget(except: visibleBuilders)
        builderStill = builderStill.filter { visibleBuilders.contains($0.key) }
        for (number, pill) in pillList.enumerated() where pill.x >= 0 {
            pills.append(PillInfo(number: number, pos: TilePos(x: Int(pill.x), y: Int(pill.y)),
                                  ownership: pill.friendly ? .friendly : .hostile, armorLevel: Int(pill.armour),
                                  owner: Int(pill.owner)))
        }

        readEnemyBuilders(gameState)
        fireLines = makeFireLines()

        let signature = pills.flatMap { [$0.pos.x, $0.pos.y, $0.ownership == .hostile ? 1 : 0, $0.armorLevel] }
            + [hasBoat ? 1 : 0, Int(gameState.tankarmor)]
        if signature != dangerSignature {
            dangerCache.removeAll(keepingCapacity: true)
            boatDangerCache.removeAll(keepingCapacity: true)
            dangerSignature = signature
        }
    }

    /// Get the tile at a given position. Returns kUnknownTile if out of bounds.
    func tile(at pos: TilePos) -> GSTileType {
        guard let tiles = tiles,
              pos.x >= 0, pos.x < width,
              pos.y >= 0, pos.y < height else {
            return .unknownTile
        }
        return suspectedMines.kind(of: pos, seenAs: tiles[pos.y * width + pos.x])
    }

    /// Adds what the enemy builders show: hidden mines, and tanks in forest.
    private func readEnemyBuilders(_ gameState: GSRobotGameState) {
        let tick = Int(gameState.tick)
        if Parameters.fights.notesEnemyMines, gameState.hiddenmines, let tiles {
            let found = suspectedMines.update(
                builders: enemyBuilders,
                seen: { pos in
                    guard pos.x >= 0, pos.x < self.width, pos.y >= 0, pos.y < self.height else { return .unknownTile }
                    return tiles[pos.y * self.width + pos.x]
                },
                driven: gameState.tankalive && !hasBoat ? tilePosFromVec2f(gameState.tankposition) : nil, at: tick)
            for tile in found { NSLog("[Brain] An enemy builder probably laid a mine at (%d, %d)", tile.x, tile.y) }
        }
        if Parameters.fights.findsHiddenTanks {
            for tank in enemyTanks {
                guard let place = hiddenPlaces[tank.player] else { continue }
                NSLog("[Brain] The tank of player %d shows itself %.1f tiles from where it hid", tank.player,
                      distance(place, tank.position))
            }
            let hidden = hiddenTanks.update(
                builders: enemyBuilders, visible: Set(enemyTanks.map(\.player)), tank: gameState.tankposition,
                isForest: { self.isForestTile(at: tilePosFromVec2f($0)) },
                isInView: { self.isInPlainView($0, from: gameState.tankposition) }, at: tick)
            for tank in hidden where hiddenPlaces[tank.player] == nil {
                NSLog("[Brain] The tank of player %d hides in the forest at (%.1f, %.1f), tick %d", tank.player,
                      tank.position.x, tank.position.y, tick)
            }
            hiddenPlaces = Dictionary(hidden.map { ($0.player, $0.position) }, uniquingKeysWith: { $1 })
            enemyTanks += hidden
        }
    }

    /// Returns true when the player sees a builder at `point`, with some margin: it
    /// is well inside the view of the tank at `tank` or of a friendly pillbox.
    func isInPlainView(_ point: Vec2f, from tank: Vec2f) -> Bool {
        func covers(_ centre: Vec2f, _ reach: Float) -> Bool {
            abs(centre.x - point.x) <= reach && abs(centre.y - point.y) <= reach
        }
        return covers(tank, Self.tankViewReach)
            || pills.contains { $0.ownership == .friendly && $0.armorLevel > 0 && covers($0.pos.vec2f, Self.pillViewReach) }
    }
    /// The reach of the view of a tank on each axis, less a margin of 2 tiles.
    private static let tankViewReach: Float = 12
    /// The reach of the view of a pillbox on each axis, less a margin of a tile.
    private static let pillViewReach: Float = 6

    /// The distance from the tank, in tiles, within which forest counts as
    /// trees for river roads on the way.
    static let bridgeForestReach = 8

    /// The path cost of a river tile on which the builder lays road before
    /// the tank drives on: the road, and the wait for the builder.
    static let bridgedRiverCost: Float = 8

    /// The extra path cost of a tile with a mine that the player sees.
    static let minedTileCost: Float = 40
    /// The extra path cost of a mine that the tank shoots first: the stop
    /// for the shot, and the crater, which is slow.
    static let clearedMineCost: Float = 6

    /// Find the nearest friendly base to a position.
    /// Returns the base on `pos`, or nil when the player knows no base there.
    func base(at pos: TilePos) -> BaseInfo? {
        return bases.first { $0.pos == pos }
    }

    /// Returns the pillbox with the number `number`, or nil when the map does
    /// not show it.
    func pill(number: Int) -> PillInfo? {
        return pills.first { $0.number == number }
    }

    func nearestFriendlyBase(to pos: TilePos) -> BaseInfo? {
        return friendlyBases.min(by: { $0.pos.floatDistance(to: pos) < $1.pos.floatDistance(to: pos) })
    }

    /// A friendly base that passes the safety rules for refuelling.
    struct RefuelCandidate {
        let base: BaseInfo
        /// True when a friendly pillbox fires along the base. A tank there
        /// can be hit by a pillbox of its own side, so the base ranks lower.
        let onFireLine: Bool
        /// True when a hostile pillbox has the base in its range and cover
        /// stops its shells (`isSheltered`). The shells wear the cover down.
        let isSheltered: Bool
    }


    /// The chance of `PillHitModel` for a shell from next to the tank, on
    /// a road.
    static let learnedNearChance = PillHitModel.chance(distance: 0, cost: 1, forest: false, boatOnWater: false)

    /// Returns the chance that a pillbox shot hits a moving tank at
    /// `distance` tiles. A shot from near arrives before the tank can move
    /// out of its way, and the tank dodges most shots from further away.
    /// The values come from the shots and hits in games on Everard Island:
    /// about 0.6 up to 2.5 tiles, 0.3 at 3.5 tiles, and 0.1 from 5 tiles.
    static func hitChance(atDistance distance: Float) -> Float {
        let near: Float = 2.5, nearChance: Float = 0.6
        let far: Float = 5, farChance: Float = 0.1
        guard distance > near else { return nearChance }
        guard distance < far else { return farChance }
        return nearChance + (farChance - nearChance) * (distance - near) / (far - near)
    }

    /// The distances from a base, in tiles, between which the builder puts
    /// a pillbox, in the order of the search: 2 to 3 tiles from the base, so
    /// that the pillboxes of one base cover each other, and then the
    /// tiles next to the base, for a base that has no tile farther out.
    static let pillDistances: [ClosedRange<Float>] = [2...3, 1...1.5]

    /// The distance from a base, in tiles, that a tank must be able to
    /// reach on foot for the way to the base to count as open.
    static let wayOutDistance: Float = 6

    /// The distance from a pillbox spot within which its open neighbours must
    /// connect.
    static let passageRadius: Float = 6

    /// Returns a counter of unknown and known land tiles for the map as it
    /// is now.
    func unknownTileCounter() -> UnknownTileCounter {
        return UnknownTileCounter(tiles: tiles, size: width)
    }

    // MARK: - Private

    /// Classify tile terrain. Costs are proportional to inverse speed from the
    /// game engine's maxspeed() function (road = 3.125 as baseline cost 1.0).
    /// Water tiles are handled separately in movementCost(at:) based on boat status.
    static func classifyTile(_ tile: GSTileType) -> TerrainClass {
        switch tile {
        // Fast terrain — road speed 3.125
        case .roadTile, .minedRoadTile:
            return .passable(cost: 1.0)
        case .boatTile:
            return .passable(cost: 1.0)
        case .friendlyBaseTile, .hostileBaseTile, .neutralBaseTile:
            return .passable(cost: 1.0)

        // Medium terrain — grass speed 2.344 → cost 1.33
        case .grassTile, .minedGrassTile:
            return .passable(cost: 1.33)

        // Slow terrain — forest speed 1.172 → cost 2.67
        case .forestTile, .minedForestTile:
            return .passable(cost: 2.67)

        // Very slow terrain — rubble speed 0.586 → cost 5.33
        case .craterTile, .minedCraterTile:
            return .passable(cost: 5.33)
        case .swampTile, .minedSwampTile:
            return .passable(cost: 5.33)
        case .rubbleTile, .minedRubbleTile:
            return .passable(cost: 5.33)

        // Water — handled dynamically in movementCost(at:) based on boat status.
        // Classify as passable here; movementCost overrides for water tiles.
        case .riverTile:
            return .passable(cost: 5.33)
        case .seaTile, .minedSeaTile:
            return .impassable

        // Impassable walls
        case .wallTile, .damagedWallTile:
            return .impassable

        // A live pillbox, friendly or hostile, stops tanks. A tank drives
        // onto a dead pillbox to pick it up.
        default:
            let raw = tile.rawValue
            if tile == .friendlyPill00Tile || tile == .hostilePill00Tile {
                return .passable(cost: 1.0)
            } else if raw >= GSTileType.friendlyPill00Tile.rawValue && raw <= GSTileType.hostilePill15Tile.rawValue {
                return .impassable
            } else if tile == .unknownTile {
                return .unknown
            }
            return .passable(cost: 2.0)
        }
    }
}
