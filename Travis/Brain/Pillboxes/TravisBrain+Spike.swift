import Foundation

/// A spike: a carried pillbox that the builder puts down so that a pillbox
/// of an enemy stands between it and an enemy base. When the enemy tank
/// sits on the base, the spike fires at it, and each shell hits the enemy
/// pillbox on the way. A pillbox shell hits every pillbox in its way, so
/// the spike wears the enemy pillbox down while the enemy refuels.
struct SpikePlan {
    /// The number of the enemy pillbox that the spike shoots through, or nil
    /// for a pillbox that covers the enemy base before the tank takes it.
    let target: Int?
    /// The enemy base on the far side of the target pillbox.
    let base: TilePos
    /// The tile for the spike.
    let spot: TilePos
    /// The tile outside the range of every hostile pillbox from which the
    /// builder walks to the spike tile.
    let stand: TilePos
    /// The tick at which the tank set out to place the spike.
    let startTick: Int
    /// The tick since which the tank waits at `stand` for a safe way for the
    /// builder, or nil.
    var waitTick: Int?
}

/// The spikes that stand, and the tiles that failed.
struct SpikeMemory {
    /// The tiles of the spikes that the tank placed. The tank makes these
    /// pillboxes angry when an enemy tank is in their range.
    var spots: Set<TilePos> = []
    /// The spike tiles that the tank does not try again for a while.
    var failedSpots = Cooldowns<TilePos>()
    /// The enemy base that a forward pillbox covers, with the step at which
    /// the pillbox stood. The tank takes this base next.
    var forwardBase: (pos: TilePos, step: Int)?
}

extension TravisBrain {
    /// The steps that the tank may take to place a spike: 60 seconds.
    var spikeSteps: Int { 3000 }
    /// The steps that the tank waits near a spike tile for a safe way for the
    /// builder: 8 seconds.
    var spikeWaitSteps: Int { 400 }
    /// The steps before the tank tries a failed spike tile again: 3 minutes.
    var spikeRetrySteps: Int { 9000 }

    /// Returns a spike for a carried pillbox, or throws when there is none: the
    /// spike rule is on (`Parameters.goals.spikePills`), an enemy is in the
    /// game, a friendly pillbox already covers a friendly base, the tank
    /// carries a pillbox and the trees for it, and its builder is in the
    /// tank. The target is a fort: a live enemy pillbox that covers an enemy
    /// base. The spike tile is in the range of a pillbox
    /// from the enemy base, the live enemy pillbox is on the line from the
    /// tile to the base, and the builder can put a pillbox there.
    func spikePlan() throws(GoalSkip) -> SpikePlan {
        guard Parameters.goals.spikePills else { throw .off }
        guard keepsSpikePill else { throw GoalSkip("no opponent, or the home needs its pillboxes first") }
        guard stocks.pills > 0 else { throw GoalSkip("no spare pillbox") }
        guard stocks.trees >= pillTrees else { throw GoalSkip("too few trees to put a pillbox down") }
        guard gameState.builder == .inTank else { throw GoalSkip("the builder is out") }
        guard readyToAttackPills else { throw GoalSkip("the tank lacks the stocks to go near an enemy fort") }
        let reach = WorldModel.pillRange - 0.5
        var best: (plan: SpikePlan, cost: Float)?
        for base in world.hostileBases {
            for pill in world.pills where pill.ownership == .hostile && pill.owner >= 0 && pill.armorLevel > 0 {
                let away = pill.pos.vec2f - base.pos.vec2f
                let length = sqrtf(away.x * away.x + away.y * away.y)
                guard length >= 1, length <= reach - 1 else { continue }
                let unit = Vec2f(x: away.x / length, y: away.y / length)
                for step in 1...3 {
                    let point = pill.pos.vec2f + Vec2f(x: unit.x * Float(step), y: unit.y * Float(step))
                    let spot = tilePosFromVec2f(point)
                    guard spot != pill.pos, spot.floatDistance(to: base.pos) <= reach,
                          !spikes.failedSpots.isPaused(spot, at: tickCount), world.canPlacePill(at: spot),
                          !world.pills.contains(where: { $0.pos == spot }),
                          Self.distanceToSegment(pill.pos.vec2f, from: spot.vec2f, to: base.pos.vec2f) <= 0.45
                    else { continue }
                    guard let stand = spikeStand(for: spot) else { continue }
                    let cost = stand.floatDistance(to: tankTile)
                    if best == nil || cost < best!.cost {
                        best = (SpikePlan(target: pill.number, base: base.pos, spot: spot, stand: stand,
                                          startTick: tickCount), cost)
                    }
                }
            }
        }
        guard let best else { throw GoalSkip("no enemy fort with a free tile for a spike") }
        return best.plan
    }

    /// True when the spike rule is on, an enemy is in the game, and a live
    /// friendly pillbox already covers a friendly base. A carried pillbox is
    /// then spare, and the tank keeps one for a spike on an enemy fort.
    var keepsSpikePill: Bool {
        Parameters.goals.spikePills && world.hasOpponents && !isSecuringHome && !defendedBases.isEmpty
    }

    /// The furthest that the builder walks from the tank to a spike tile, in
    /// tiles.
    var spikeWalk: Float { 12 }

    /// Returns the tile nearest the tank, outside the range of every hostile
    /// pillbox, from which the builder can walk in a straight line to
    /// `spot`, or nil when there is none.
    func spikeStand(for spot: TilePos) -> TilePos? {
        let reach = Int(spikeWalk)
        var best: (tile: TilePos, cost: Float)?
        for dy in -reach...reach {
            for dx in -reach...reach {
                let tile = TilePos(x: spot.x + dx, y: spot.y + dy)
                let walk = tile.floatDistance(to: spot)
                guard walk >= 2, walk <= spikeWalk, !world.isWall(at: tile), !world.isWaterTile(at: tile),
                      world.base(at: tile) == nil, !world.pills.contains(where: { $0.pos == tile }),
                      world.pillsThreatening(tile).isEmpty,
                      world.builderCanWalk(from: tile.vec2f, to: spot) else { continue }
                let cost = tile.floatDistance(to: tankTile) + walk
                if best == nil || cost < best!.cost { best = (tile, cost) }
            }
        }
        return best?.tile
    }

    /// Returns true when the builder can walk from `origin` to the spike tile
    /// `spot` without an enemy tank or a mine in the way. Pillboxes do not
    /// fire at builders, so the hostile pillboxes near the tile do not count.
    func spikeBuilderIsSafe(at spot: TilePos, from origin: Vec2f) -> Bool {
        !hazards.threatens(from: origin, to: spot, world: world)
            && !world.enemyTanks.contains { distance($0.position, spot.vec2f) < builderEnemyDistance }
    }

    /// Returns the distance from `point` to the segment from `start` to `end`.
    static func distanceToSegment(_ point: Vec2f, from start: Vec2f, to end: Vec2f) -> Float {
        let line = end - start
        let lengthSquared = line.x * line.x + line.y * line.y
        guard lengthSquared > 0 else { return distance(point, start) }
        let along = max(0, min(1, ((point.x - start.x) * line.x + (point.y - start.y) * line.y) / lengthSquared))
        return distance(point, Vec2f(x: start.x + line.x * along, y: start.y + line.y * along))
    }

    /// Drives the tank near the spike tile and sends the builder to put the
    /// pillbox down. The spike ends when the pillbox stands, when the target
    /// pillbox or the base is gone, or when the time is over.
    func handleSpiking(cmd: GSRobotCommandState) {
        guard case .spiking(var plan) = state else { return }
        if world.pills.contains(where: { $0.pos == plan.spot && $0.ownership == .friendly }) {
            if let target = plan.target {
                NSLog("[Brain] Spike at (%d, %d) stands: it shoots through pillbox %d at the base at (%d, %d)",
                      plan.spot.x, plan.spot.y, target, plan.base.x, plan.base.y)
                spikes.spots.insert(plan.spot)
            } else {
                NSLog("[Brain] Pillbox at (%d, %d) covers the enemy base at (%d, %d): taking the base",
                      plan.spot.x, plan.spot.y, plan.base.x, plan.base.y)
                spikes.forwardBase = (plan.base, tickCount)
            }
            endSpike()
            return
        }
        let targetStands = plan.target.map { number in
            world.pill(number: number).map { $0.ownership == .hostile && $0.armorLevel > 0 } ?? false
        } ?? true
        guard targetStands, world.base(at: plan.base)?.ownership == .hostile, tickCount - plan.startTick <= spikeSteps,
              stocks.pills > 0 else {
            NSLog("[Brain] Spike at (%d, %d) ends without a pillbox", plan.spot.x, plan.spot.y)
            spikes.failedSpots.pause(plan.spot, for: spikeRetrySteps, at: tickCount)
            endSpike()
            return
        }
        // The builder is out: the tank waits for it.
        guard gameState.builder == .inTank else {
            cmd.decelerate = true
            return
        }
        if tankTile.floatDistance(to: plan.stand) <= 1, isOutOfPillFire,
           distance(plan.spot.vec2f, gameState.tankposition) <= spikeWalk + 1,
           spikeBuilderIsSafe(at: plan.spot, from: gameState.tankposition),
           world.builderCanWalk(from: gameState.tankposition, to: plan.spot) {
            NSLog("[Brain] Builder: forward pillbox at (%d, %d) for the base at (%d, %d)", plan.spot.x, plan.spot.y,
                  plan.base.x, plan.base.y)
            builderJob = .pill(spot: plan.spot, pillCount: stocks.pills)
            cmd.sendBuilder(.BUILDERPILL, to: plan.spot)
            cmd.decelerate = true
            return
        }
        if route.needsPlan {
            guard planPathToTarget(from: tankTile, to: plan.stand, breakWalls: false) else {
                spikes.failedSpots.pause(plan.spot, for: spikeRetrySteps, at: tickCount)
                endSpike()
                return
            }
        }
        if tankTile.floatDistance(to: plan.stand) <= 1 {
            let since = plan.waitTick ?? tickCount
            guard tickCount - since <= spikeWaitSteps else {
                NSLog("[Brain] Spike at (%d, %d) ends: no safe way for the builder", plan.spot.x, plan.spot.y)
                spikes.failedSpots.pause(plan.spot, for: spikeRetrySteps, at: tickCount)
                endSpike()
                return
            }
            plan.waitTick = since
            state = .spiking(plan)
            cmd.decelerate = true
        } else if let path = route.path, !path.isEmpty {
            followPathOverRoads(path, cmd: cmd, tolerance: SteeringController.exactPath)
        }
    }

    /// Ends the spike and goes back to scanning.
    func endSpike() {
        route.path = nil
        state = .scanning
    }
}
