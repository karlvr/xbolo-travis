//
//  TravisBrain+Forts.swift
//  Travis
//
//  Puts friendly pillboxes together around a group of bases, and makes them
//  fire fast when an enemy tank comes near.
//

import Foundation
import BoloKit

/// The work on the forts of the player: the places for pillboxes, and the moat.
struct FortWork {
    /// The moat work round fort bases: the mined tiles that the tank shoots
    /// to craters, and the number of tiles dug.
    var moat = MoatWork()
    /// The wall that the tank shoots to rubble so that the builder can put a
    /// pillbox there, or nil.
    var wallWork: PillWallWork?
    /// The tiles where the builder could not put a pillbox down.
    var failedPlacements: Set<TilePos> = []
}

/// A base for the carried pillboxes of the tank, and what they do there.
struct PillDelivery {
    enum Purpose {
        /// They cover a home base without cover.
        case home
        /// They cover another base without cover.
        case openBase
        /// They add to the fort.
        case fort
    }
    var base: BaseInfo
    var purpose: Purpose
}

extension TravisBrain {

    // MARK: - Forts

    /// True when the brain builds forts. A fort defends bases against other
    /// tanks, and the time that it takes costs captures when no other tank
    /// comes.
    var buildsForts: Bool { posture.buildsForts }

    /// The distance within which friendly bases form one group for a fort.
    var fortGroupDistance: Float { 10 }
    /// The friendly pillboxes that the builder puts around each base of the
    /// fort. Each pillbox is 2 to 3 tiles from its base, so the pillboxes of
    /// one base are in range of each other.
    var fortPillsPerBase: Int { 4 }
    /// The extra distance that the tank drives to put its pillboxes down at
    /// the fort, instead of at the nearest safe friendly base.
    var fortDetour: Float { 25 }
    /// The crossings after which a tile counts as busy for a pillbox that
    /// the builder puts down near an enemy tank. A friendly pillbox stops the
    /// tank too.
    var busyTileCrossings: Int { 3 }

    /// Returns the friendly bases within `fortGroupDistance` of `base`,
    /// `base` included.
    func baseGroup(of base: BaseInfo) -> [BaseInfo] {
        return world.friendlyBases.filter { $0.pos.floatDistance(to: base.pos) <= fortGroupDistance }
    }

    /// Returns the friendly base of the fort: the base with the most friendly
    /// bases within `fortGroupDistance`, and of those the nearest to
    /// `tankTile`. Returns nil when there is no safe friendly base.
    func fortBase(near tankTile: TilePos) -> BaseInfo? {
        let safe = world.friendlyBases.filter { world.pillsThreatening($0.pos).isEmpty }
        return safe.max { a, b in
            let groupA = baseGroup(of: a).count, groupB = baseGroup(of: b).count
            if groupA != groupB { return groupA < groupB }
            return a.pos.floatDistance(to: tankTile) > b.pos.floatDistance(to: tankTile)
        }
    }

    /// Returns the number of friendly pillboxes that the builder puts around
    /// `base`: more when `base` is in the group of the fort base `fort`.
    func pillTarget(for base: BaseInfo, fort: BaseInfo?) -> Int {
        guard buildsForts, let fort = fort, base.pos.floatDistance(to: fort.pos) <= fortGroupDistance else {
            return max(pillsPerBase, Int(Parameters.forts.basePills))
        }
        return fortPillsPerBase
    }

    /// The most distance in tiles between two friendly bases whose pillboxes
    /// count together.
    var pairBaseDistance: Float { 7 }

    /// Returns the most friendly pillboxes within 4 tiles of `base` for the
    /// next placement there. Two friendly bases near each other share
    /// `pairPills` pillboxes, which counts more than one base alone. Returns
    /// 0 when the bases already have their pillboxes.
    func pillLimit(around base: BaseInfo, fort: BaseInfo?) -> Int {
        // A base falls without a pillbox, and seldom falls with one. So each base
        // gets its first pillbox before another one gets its second.
        if Parameters.forts.coversEachBase, isDefended(base), openBaseToCover() != nil { return 0 }
        let target = pillTarget(for: base, fort: fort)
        let pairPills = Int(Parameters.forts.pairPills)
        guard pairPills > target, let partner = world.friendlyBases.first(where: {
            $0.pos != base.pos && $0.pos.floatDistance(to: base.pos) <= pairBaseDistance
        }) else { return target }
        let friendly = world.pills.filter { $0.ownership == .friendly }
        let near = friendly.filter { $0.pos.floatDistance(to: base.pos) <= 4 }.count
        let shared = friendly.filter {
            $0.pos.floatDistance(to: base.pos) <= 4 || $0.pos.floatDistance(to: partner.pos) <= 4
        }.count
        guard shared < pairPills else { return 0 }
        return max(target, near + 1)
    }

    /// The distance in tiles from the tank within which a base without cover gets
    /// a carried pillbox before a covered base does.
    var openBaseReach: Float { 45 }

    /// Returns the nearest friendly base without cover where the tank can put a
    /// carried pillbox down, or nil when there is none within `openBaseReach`.
    func openBaseToCover() -> BaseInfo? {
        guard world.hasOpponents, canPlacePill else { return nil }
        return world.friendlyBases
            .filter { $0.pos.floatDistance(to: tankTile) <= openBaseReach && !isDefended($0)
                && world.pillsThreatening($0.pos).isEmpty && !isUnreachable($0.pos) }
            .sorted { $0.pos.floatDistance(to: tankTile) < $1.pos.floatDistance(to: tankTile) }
            .first { pillSpot(around: $0, fort: nil) != nil }
    }

    /// The shells that the tank needs to shoot a wall to rubble (5), and some
    /// more for shots that miss.
    var pillWallMinShells: Int32 { 8 }
    /// The steps after which the brain gives up shooting a wall for a
    /// pillbox: 8 seconds.
    var pillWallTimeout: Int { 400 }

    /// Returns the kinds of work for a pillbox tile that the tank can do now.
    /// A bridge takes 2 trees on top of the 4 of the pillbox, and the wall
    /// needs shells and a tank that stays on the base while it shoots.
    var possiblePillWork: Set<PillSpot.Preparation> {
        var work: Set<PillSpot.Preparation> = [.ready, .road, .cutForest]
        if stocks.trees >= roadMinTrees { work.insert(.buildBridge) }
        if buildsForts && stocks.shells >= pillWallMinShells { work.insert(.shootWall) }
        return work
    }

    /// The cost of each crossing of the tank over a tile, in tiles of
    /// distance to the nearest friendly pillbox, when the builder chooses a
    /// tile for a pillbox. A pillbox stops the tank, so it goes best where
    /// the tank does not drive. The cost counts at most `busyTileMaxCrossings`
    /// crossings.
    var busyTileCost: Float { 1.0 }
    var busyTileMaxCrossings: Int { 6 }

    /// Returns the tile around `base` where the builder puts a carried
    /// pillbox down, with the work that the tile needs first, or nil when
    /// `base` has its pillboxes or no tile is free. Tiles where a placement
    /// failed and tiles that the builder cannot reach safely from `base` do
    /// not count, and neither do tiles where a pillbox cuts a passage. Tiles
    /// that the tank crosses often count less, because a pillbox stops the
    /// tank.
    func pillSpot(around base: BaseInfo, fort: BaseInfo?) -> PillSpot? {
        let maxPills = pillLimit(around: base, fort: fort)
        let excluded = fortWork.failedPlacements.union(groundWork.failedRoads.paused(at: tickCount))
        let cost: (TilePos) -> Float = { Float(min(self.traffic.count(at: $0), self.busyTileMaxCrossings)) * self.busyTileCost }
        if let spot = world.pillPlacementSpot(around: base, maxPills: maxPills, excluding: excluded, allowing: possiblePillWork,
                                              isAllowed: { self.builderIsSafe(at: $0, from: base.pos.vec2f) && !self.world.pillBlocksPassage(at: $0) },
                                              cost: cost) {
            return spot
        }
        // In a maze, the tank shoots the walls next to a tile to make room.
        let most = Int(Parameters.walls.mazeWalls)
        guard most > 0, stocks.shells >= pillWallMinShells else { return nil }
        var openings: [TilePos: [TilePos]] = [:]
        guard let spot = world.pillPlacementSpot(around: base, maxPills: maxPills, excluding: excluded, allowing: possiblePillWork,
                                                 isAllowed: { tile in
                                                     guard self.builderIsSafe(at: tile, from: base.pos.vec2f),
                                                           let walls = self.world.passageOpenings(at: tile, most: most) else { return false }
                                                     openings[tile] = walls
                                                     return true
                                                 }, cost: cost) else { return nil }
        return PillSpot(tile: spot.tile, preparation: spot.preparation, openings: openings[spot.tile] ?? [])
    }

    /// True when the tank carries a pillbox and the trees to put it down.
    var canPlacePill: Bool {
        return stocks.pills > 0 && stocks.trees >= pillTrees
    }

    /// Returns true when the tank can put a carried pillbox down around
    /// `base`: it has a pillbox and the trees, and a tile is free.
    func isPlacingPill(on base: BaseInfo) -> Bool {
        return buildsForts && canPlacePill && pillSpot(around: base, fort: fortBase(near: tankTile)) != nil
    }

    /// Shoots the wall that is the next tile for a pillbox around `base`,
    /// while the tank stands on `base` with the builder in it. When the wall
    /// does not fall within `pillWallTimeout` steps, the brain gives up the
    /// tile. Call this on each step while the tank waits on `base`.
    func shootPillWall(on base: BaseInfo, cmd: GSRobotCommandState) {
        guard canPlacePill, tankTile == base.pos, gameState.builder == .inTank,
              let spot = pillSpot(around: base, fort: fortBase(near: tankTile)) else {
            fortWork.wallWork = nil
            return
        }
        // The walls that make room in a maze come first, then a wall on the
        // pillbox tile itself.
        let wall: TilePos
        if let opening = spot.openings.first(where: { world.isWall(at: $0) }) {
            wall = opening
        } else if spot.preparation == .shootWall, buildsForts {
            wall = spot.tile
        } else {
            fortWork.wallWork = nil
            return
        }
        if let work = fortWork.wallWork, work.tile == wall {
            if tickCount - work.startTick > pillWallTimeout {
                NSLog("[Brain] The wall at (%d, %d) did not fall — giving up the tile (%d, %d)", wall.x, wall.y,
                      spot.tile.x, spot.tile.y)
                fortWork.failedPlacements.insert(spot.tile)
                fortWork.wallWork = nil
                return
            }
        } else {
            NSLog("[Brain] Shooting the wall at (%d, %d) for a pillbox at (%d, %d) at the base at (%d, %d)", wall.x, wall.y,
                  spot.tile.x, spot.tile.y, base.pos.x, base.pos.y)
            fortWork.wallWork = PillWallWork(tile: wall, startTick: tickCount)
        }
        shoot(wall: wall, cmd: cmd)
    }

    /// Returns where the tank takes its carried pillboxes, or nil when it cannot
    /// put them down now. Every rule about carried pillboxes goes by this
    /// answer. A home base without cover comes first, then another base without
    /// cover, and then the fort.
    func pillDelivery() -> PillDelivery? {
        if let home = openHomeBase() { return PillDelivery(base: home, purpose: .home) }
        if Parameters.forts.coversEachBase, mayPlaceCarriedPills, let open = openBaseToCover() {
            return PillDelivery(base: open, purpose: .openBase)
        }
        return fortDeliveryBase().map { PillDelivery(base: $0, purpose: .fort) }
    }

    /// True when the tank puts carried pillboxes down at a base now: it does not
    /// need them as cover for attacks.
    private var mayPlaceCarriedPills: Bool {
        (buildsForts || (Parameters.pickup.protectCarriedPills && (!blockerHasUse || carriesSparePills)))
            && gameState.builder != .dead
    }

    /// Returns the friendly base where the tank puts its carried pillboxes
    /// down: the base of the fort group with a free tile nearest to the fort
    /// base. A base can have no free tile, for example when walls and roads
    /// surround it. Then the nearest other safe friendly base with a free tile
    /// is the choice. Returns nil when the tank cannot put a pillbox down, or
    /// when that base is more than `fortDetour` farther than the nearest safe
    /// friendly base and the tank does not put its pillboxes down before it
    /// attacks (`Parameters.pickup.protectCarriedPills`).
    private func fortDeliveryBase() -> BaseInfo? {
        guard mayPlaceCarriedPills, canPlacePill, let fort = fortBase(near: tankTile),
              let nearest = world.nearestSafeFriendlyBase(to: tankTile) else { return nil }
        func isOpen(_ base: BaseInfo) -> Bool {
            return world.pillsThreatening(base.pos).isEmpty && !isUnreachable(base.pos)
                && pillSpot(around: base, fort: fort) != nil
        }
        let best = baseGroup(of: fort).filter(isOpen)
            .min(by: { $0.pos.floatDistance(to: fort.pos) < $1.pos.floatDistance(to: fort.pos) })
            ?? world.friendlyBases.filter(isOpen)
                .min(by: { $0.pos.floatDistance(to: tankTile) < $1.pos.floatDistance(to: tankTile) })
        guard let base = best,
              carriesPillsToPlace || (Parameters.pickup.protectCarriedPills && stocks.pills > 0)
                || base.pos.floatDistance(to: tankTile) <= nearest.pos.floatDistance(to: tankTile) + fortDetour else { return nil }
        return base
    }

    /// The distance from the fort base within which the brain takes live
    /// pillboxes for the fort.
    var fortPillReach: Float { PlayStyle.current.fortPillReach }

    /// Returns a live hostile pillbox near the fort to capture for the fort,
    /// or nil when the fort has its pillboxes or no such pillbox is ready to
    /// attack. No other hostile pillbox may cover it, so that one sortie at a
    /// time takes it.
    func fortPillTarget() -> PillInfo? {
        guard buildsForts, let fort = fortBase(near: tankTile), pillSpot(around: fort, fort: fort) != nil else { return nil }
        return pickTargetPill(includeLive: true) { pill in
            pill.armorLevel > 0 && pill.pos.floatDistance(to: fort.pos) <= self.fortPillReach
                && self.world.pillsCovering(pill).isEmpty
        }
    }

    // MARK: - Angry pillboxes

    /// The fire interval in ticks below which a friendly pillbox is fast
    /// enough. A calm pillbox fires each 100 ticks, and each hit halves the
    /// interval, so 3 hits make it fire each 12 ticks.
    var angryInterval: Float { 13 }
    /// The armour that a friendly pillbox must keep. Each hit costs 1 of its
    /// 15 armour, and the builder repairs it later.
    var angryMinArmour: Int { 8 }
    /// The ticks after which the brain gives up making a pillbox angry.
    var angryTimeout: Int { 150 }

    /// Starts to shoot a friendly pillbox when an enemy tank is in its range
    /// and the pillbox fires slowly. A pillbox fires only at the nearest
    /// hostile tank, and each hit on it halves its fire interval, also a hit
    /// by its owner. So a few shells make the pillbox fire fast at the enemy.
    /// It does not start while the tank is on or near the fire line of a
    /// friendly pillbox.
    func considerAngeringPill() {
        switch state {
        case .angeringPill, .escaping, .buildingBoat:
            return
        case .attackingPill where state.isUnderPillFire:
            return
        case _ where retreatComesFirst:
            return
        default:
            break
        }
        guard buildsForts || !spikes.spots.isEmpty || Parameters.fights.luresWithNeutralPills,
              gameState.tankhasboat == 0, stocks.shells > Int32(kLowShellsThreshold) + 3 else { return }
        let tank = gameState.tankposition
        // An angry pillbox fires fast at the enemy tank, and its shells hit
        // each tank on the way.
        guard !world.isOnFireLine(tank, margin: WorldModel.fireLineClearance) else { return }
        let candidates = world.pills.filter { pill in
            (pill.ownership == .friendly && pill.armorLevel >= angryMinArmour && (buildsForts || spikes.spots.contains(pill.pos))
                && world.enemyTanks.contains { distance($0.position, pill.pos.vec2f) <= WorldModel.pillRange }
                || stocks.armour >= neutralLureArmour && enemyDrawsFire(of: pill))
                && pillHeat.fireInterval(of: pill.number) > angryInterval
                && distance(tank, pill.pos.vec2f) >= 1.5
                && aiming.canReach(tile: pill.pos, from: tank)
                && world.shellPathIsClear(from: tank, to: pill.pos)
        }
        guard let pill = candidates.min(by: { distance(tank, $0.pos.vec2f) < distance(tank, $1.pos.vec2f) }) else { return }
        NSLog("[Brain] Enemy tank near %@ pillbox %d at (%d, %d) — making it angry",
              pill.ownership == .friendly ? "friendly" : "neutral", pill.number, pill.pos.x, pill.pos.y)
        route.path = nil
        state = .angeringPill(number: pill.number, startTick: tickCount)
    }

    /// Returns true when an enemy tank takes the fire of the neutral pillbox `pill`
    /// in place of the tank. A pillbox fires only at the nearest tank that it sees,
    /// and a neutral one fires at every player. So while the enemy is nearer, each
    /// shell at the pillbox makes it fire faster at the enemy. With
    /// `Parameters.fights.luresWithNeutralPills` off, it is always false.
    func enemyDrawsFire(of pill: PillInfo) -> Bool {
        guard Parameters.fights.luresWithNeutralPills, pill.owner < 0, pill.armorLevel > 0 else { return false }
        let own = distance(gameState.tankposition, pill.pos.vec2f)
        return world.enemyTanks.contains { enemy in
            let away = distance(enemy.position, pill.pos.vec2f)
            return away <= WorldModel.pillRange && away + fireDrawMargin < own
                && !enemy.isHidden && !world.isDeepForest(at: tilePosFromVec2f(enemy.position))
        }
    }
    /// The tiles by which an enemy tank must be nearer to a neutral pillbox, so that
    /// it stays the target while both tanks move.
    private var fireDrawMargin: Float { 1 }
    /// The least armour with which the tank stands to shoot a neutral pillbox while
    /// an enemy tank is near.
    private var neutralLureArmour: Int32 { 20 }

    /// Stands and shoots the pillbox until it fires fast, the enemy tank leaves
    /// its range, or the time is over. It stops shooting a neutral pillbox as soon
    /// as the enemy tank no longer draws its fire.
    func handleAngeringPill(cmd: GSRobotCommandState) {
        guard case .angeringPill(let number, let startTick) = state, let pill = world.pill(number: number),
              pill.ownership == .friendly || enemyDrawsFire(of: pill) else {
            endAngeringPill()
            return
        }
        let enemyNear = world.enemyTanks.contains { distance($0.position, pill.pos.vec2f) <= WorldModel.pillRange + 1 }
        let onFireLine = world.isOnFireLine(gameState.tankposition)
        if pillHeat.fireInterval(of: pill.number) <= angryInterval || !enemyNear
            || (pill.ownership == .friendly && pill.armorLevel < angryMinArmour)
            || (pill.ownership != .friendly && stocks.armour < neutralLureArmour)
            || tickCount - startTick > angryTimeout || stocks.shells <= Int32(kLowShellsThreshold) || onFireLine {
            if onFireLine {
                NSLog("[Brain] The tank is on the fire line of pillbox %d — stop making it angry", pill.number)
            }
            NSLog("[Brain] Pillbox %d fires each %.0f ticks", pill.number, pillHeat.fireInterval(of: pill.number))
            endAngeringPill()
            return
        }
        cmd.decelerate = true
        let dist = distance(gameState.tankposition, pill.pos.vec2f)
        let diff = normalizeAngle(angleTo(from: gameState.tankposition, to: pill.pos.vec2f) - gameState.tankangle)
        let turnThreshold = aiming.hitTolerance(distance: dist) / 2
        if diff > turnThreshold {
            cmd.left = true
        } else if diff < -turnThreshold {
            cmd.right = true
        }
        let aim = aiming.aimAtSolid(tile: pill.pos, gameState: gameState)
        cmd.gunup = aim.gunup
        cmd.gundown = aim.gundown
        cmd.fire = aim.fire
    }

    // MARK: - Fire lines

    /// The states in which the tank stands and waits.
    private var isWaitingState: Bool {
        switch state {
        case .refueling, .scanning, .angeringPill, .gettingTrees, .buildingBoat, .shootingBuilder:
            return true
        case .defending(let defence):
            return tilePosFromVec2f(lastTankPosition) == defence.stand
        case .navigatingToBase, .attackingBase, .retreatingToRefuel, .exploring, .escaping, .attackingPill,
             .fightingTank, .fetchingBuilder, .repairingPill, .spiking, .landingWork:
            return false
        }
    }

    /// Starts to leave the fire line of a friendly pillbox when the tank
    /// stands on it and waits. The shells of the pillbox hit each tank on the
    /// way to the enemy. A tank that needs to refuel stays on its base: a
    /// retreat chooses a base that is off the fire lines when one is near.
    func considerLeavingFireLine() {
        guard isWaitingState, gameState.tankhasboat == 0, gameState.tankspeed < 1.0,
              world.isOnFireLine(gameState.tankposition),
              !(state.kind == .refueling && shouldRetreat()),
              let safe = world.nearestSafeTile(from: tankTile) else { return }
        NSLog("[Brain] The tank waits on the fire line of a friendly pillbox — moving to (%d, %d)", safe.x, safe.y)
        planPathToTarget(from: tankTile, to: safe)
        state = .escaping(to: safe)
    }

    private func endAngeringPill() {
        route.planSoon()
        // The tank stays the one farther from an angry neutral pillbox: it leaves
        // the range, and the enemy tank takes the fire.
        if case .angeringPill(let number, _) = state, let pill = world.pill(number: number), pill.ownership != .friendly,
           !isOutOfPillFire, let safe = world.nearestSafeTile(from: tankTile) {
            planPathToTarget(from: tankTile, to: safe)
            state = .escaping(to: safe)
            return
        }
        state = .scanning
    }
}

/// The moat that the brain digs round fort bases.
///
/// To dig a tile, the builder lays a mine on it, and the tank shoots the
/// mine. The blast leaves a crater, and water next to the crater floods
/// it to river. A river round a fort slows enemy tanks and drains their
/// shells.
struct MoatWork {
    /// The tiles of the row: mined, or ordered to the builder and not mined
    /// yet.
    var mined: Set<TilePos> = []
    /// The step at which the builder got the order for each tile that it
    /// has not mined yet.
    var ordered: [TilePos: Int] = [:]
    /// The number of tiles that turned to crater or river.
    var dug = 0
    /// The tile that the tank shoots now, and the step at which it started.
    var shot: (tile: TilePos, startTick: Int)?
}

extension TravisBrain {

    /// The steps after which a moat tile that the builder did not mine is
    /// given up.
    var moatMineTimeout: Int { 500 }

    /// The most distance in tiles between the point where a moat shell lands
    /// and the centre of the mine.
    static let moatAimError: Float = 0.4

    /// The number of moat mines in a row that one shot sets off.
    static let moatRowLength = 3

    /// The steps after which the tank gives up a shot at a moat mine.
    var moatShotTimeout: Int { 750 }

    /// Returns a tile next to water near the friendly `base` to dig, or nil
    /// when there is none or the moat is done. The base must be a fort
    /// base: two friendly pillboxes or more cover it. The tile is out of the
    /// tank's way, and the tank can shoot it from the base.
    func moatSpot(around base: BaseInfo) -> TilePos? {
        let limit = Int(Parameters.forts.fortMoat)
        guard limit > 0, fortWork.moat.dug + fortWork.moat.mined.count < limit, world.hasOpponents,
              stocks.mines >= Int32(kMaxMines / 2), stocks.shells >= Int32(kMaxShells / 2),
              gameState.builder == .inTank,
              world.pills.filter({ $0.ownership == .friendly && $0.armorLevel > 0
                  && $0.pos.floatDistance(to: base.pos) <= WorldModel.pillRange }).count >= 2 else { return nil }
        let position = gameState.tankposition
        var best: (tile: TilePos, distance: Float)?
        for dy in -5...5 {
            for dx in -5...5 {
                let tile = TilePos(x: base.pos.x + dx, y: base.pos.y + dy)
                let d = tile.floatDistance(to: base.pos)
                guard d >= 3, d <= 5, [.grassTile, .swampTile, .rubbleTile].contains(world.tile(at: tile)),
                      world.base(at: tile) == nil, !world.pills.contains(where: { $0.pos == tile }),
                      traffic.count(at: tile) == 0, !roadFails(at: tile), !fortWork.moat.mined.contains(tile),
                      // Next to water, or next to a moat mine: one shot sets
                      // off a row of mines that touch, and the water floods
                      // all of the craters.
                      [(0, 1), (1, 0), (0, -1), (-1, 0)].contains(where: { offset in
                          let side = TilePos(x: tile.x + offset.0, y: tile.y + offset.1)
                          return [.riverTile, .seaTile].contains(world.tile(at: side)) || fortWork.moat.mined.contains(side)
                      }),
                      // A mine of the fort that touches the row would go off
                      // with it.
                      !(-1...1).contains(where: { oy in (-1...1).contains { ox in
                          let near = TilePos(x: tile.x + ox, y: tile.y + oy)
                          return BuilderHazards.isMined(world.tile(at: near)) && !fortWork.moat.mined.contains(near)
                      } }),
                      world.shellPathIsClear(from: base.pos.vec2f, to: tile),
                      builderIsSafe(at: tile), world.builderCanWalk(from: position, to: tile) else { continue }
                if best == nil || d < best!.distance { best = (tile, d) }
            }
        }
        return best?.tile
    }

    /// Shoots a moat mine near `base` while the tank waits on it, with the
    /// builder in the tank, away from the blast. A mine that is gone counts
    /// as dug when a crater or river is left.
    func shootMoatMine(near base: BaseInfo, cmd: GSRobotCommandState) {
        for tile in fortWork.moat.mined where !BuilderHazards.isMined(world.tile(at: tile)) {
            if let order = fortWork.moat.ordered[tile] {
                // The builder may still be on its way: it fails only after a
                // while.
                guard tickCount - order > moatMineTimeout, gameState.builder == .inTank else { continue }
                NSLog("[Brain] The builder did not mine (%d, %d) for the moat", tile.x, tile.y)
                fortWork.moat.ordered[tile] = nil
                fortWork.moat.mined.remove(tile)
                noteFailedRoad(at: tile)
                continue
            }
            fortWork.moat.mined.remove(tile)
            if [.craterTile, .riverTile].contains(world.tile(at: tile)) {
                fortWork.moat.dug += 1
                NSLog("[Brain] Dug (%d, %d) for the moat of the base at (%d, %d): %d tiles", tile.x, tile.y,
                      base.pos.x, base.pos.y, fortWork.moat.dug)
            }
            if fortWork.moat.shot?.tile == tile { fortWork.moat.shot = nil }
        }
        for tile in fortWork.moat.mined where BuilderHazards.isMined(world.tile(at: tile)) { fortWork.moat.ordered[tile] = nil }
        // The tank shoots only when no mine of the row waits for the builder,
        // and the builder is in the tank. The time for a shot counts only
        // the steps in which the tank can fire.
        guard fortWork.moat.ordered.isEmpty, tankTile == base.pos, gameState.builder == .inTank,
              stocks.shells > Int32(kLowShellsThreshold), cmd.fire == false, fortWork.wallWork == nil else {
            if let shot = fortWork.moat.shot { fortWork.moat.shot = (shot.tile, shot.startTick + 1) }
            return
        }
        if let shot = fortWork.moat.shot, tickCount - shot.startTick > moatShotTimeout {
            NSLog("[Brain] The moat mine at (%d, %d) did not go off — giving up the tile", shot.tile.x, shot.tile.y)
            fortWork.moat.mined.remove(shot.tile)
            noteFailedRoad(at: shot.tile)
            fortWork.moat.shot = nil
            return
        }
        // The tank shoots when the row is long enough, or when no tile is
        // left to add to it.
        if fortWork.moat.shot == nil, fortWork.moat.mined.count < Self.moatRowLength,
           moatSpot(around: base) != nil { return }
        guard let tile = fortWork.moat.shot?.tile ?? fortWork.moat.mined.min(by: {
            $0.floatDistance(to: tankTile) < $1.floatDistance(to: tankTile)
        }) else { return }
        if fortWork.moat.shot == nil {
            NSLog("[Brain] Shooting the moat mine at (%d, %d)", tile.x, tile.y)
            fortWork.moat.shot = (tile, tickCount)
        }
        cmd.decelerate = true
        // A shell sets off a mine only when it lands on the tile: the gun
        // range is the distance to its centre, and the line passes within
        // `moatAimError` tiles of it.
        let dist = distance(gameState.tankposition, tile.vec2f)
        let desired = angleTo(from: gameState.tankposition, to: tile.vec2f)
        let turn = normalizeAngle(desired - gameState.tankangle)
        let pointsAtMine = abs(turn) <= atanf(Self.moatAimError / max(dist, 1))
        if !pointsAtMine {
            if turn > 0 { cmd.left = true } else { cmd.right = true }
        }
        if gameState.gunrange < dist - Self.moatAimError / 2 {
            cmd.gunup = true
        } else if gameState.gunrange > dist + Self.moatAimError / 2 {
            cmd.gundown = true
        }
        cmd.fire = pointsAtMine && abs(gameState.gunrange - dist) <= Self.moatAimError / 2
    }
}
