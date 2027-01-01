//
//  TravisBrain+PillSorties.swift
//  Travis
//
//  The start and the end of a sortie against a pillbox, and the hits that it costs.
//

import Foundation
import BoloKit

extension TravisBrain {

    /// Returns the armour at which the tank stops firing at a pillbox
    /// `distance` tiles away: the armour that covers the hits that push it out
    /// of the reach of the pillbox's shells and `pillHomeReserve`, at least
    /// `pillCeaseArmour` and at most `pillCeaseMaxArmour` and the reserve.
    func pillCeaseArmourLevel(atDistance distance: Float) -> Int32 {
        let exitHits = Int32(max(0, ((pillShellReach - distance) / pillHitPush).rounded(.up)))
        return min(Int32(pillCeaseMaxArmour) + pillHomeReserve, max(Int32(pillCeaseArmour), 5 * exitHits + 5 + pillHomeReserve))
    }

    /// Returns about how many hits a tank takes while it stands in the fire of
    /// a pillbox for `ticks` ticks, when the pillbox fires once each `interval`
    /// ticks.
    func pillHits(overTicks ticks: Float, interval: Float) -> Int {
        return Int((ticks / max(interval, PillHeatTracker.hottestInterval)).rounded(.up))
    }

    /// Returns about how many hits a tank takes on its way out of the reach of
    /// a pillbox, from `distance` tiles away, when the pillbox fires once each
    /// `interval` ticks. A tank that stands still is pushed out by the hits.
    /// A tank that drives out from a stop takes the hits of the ticks that it
    /// needs for the drive. The tank takes the way with fewer hits.
    func pillExitHits(atDistance distance: Float, interval: Float) -> Int {
        let depth = max(0, pillShellReach - distance)
        let pushes = Int((depth / pillHitPush).rounded(.up))
        let driveTicks = Float(kTicksPerSec) * (2 * depth / kTankAcceleration).squareRoot()
        return min(pushes, pillHits(overTicks: driveTicks, interval: interval))
    }

    /// Returns the armour that a tank needs to drive back in to the firing
    /// distance of a pillbox, from `distance` tiles away, and to leave its
    /// reach again. The tank takes the hits of the drive back in and of the
    /// way out, which depend on the fire interval of the pillbox, and it keeps
    /// the armour of one more hit and `pillHomeReserve`. A hot pillbox gives a
    /// tank that is out of reach no armour to drive back in.
    func pillReapproachArmour(atDistance distance: Float, interval: Float) -> Int32 {
        let driveTicks = Float(kTicksPerSec) * (2 * max(0, distance - pillFiringDistance) / kTankAcceleration).squareRoot()
        let hitsIn = pillHits(overTicks: driveTicks + pillSettleTicks, interval: interval)
        let hitsOut = pillExitHits(atDistance: pillFiringDistance, interval: interval)
        return Int32(5 * (hitsIn + hitsOut) + 5) + pillHomeReserve
    }

    /// The longest flight of a pillbox shell, in ticks, with a margin of 3
    /// ticks.
    var pillShellFlightTicks: Int32 {
        Int32(((WorldModel.pillRange - kPillShellStart) / kShellVelocity * Float(kTicksPerSec)).rounded(.up)) + 3
    }

    /// Returns the hits that one sortie behind `walls` walls in the line of
    /// fire gives on a pillbox that fires once in `interval` ticks, when the
    /// tank leaves as the last wall falls. The walls stop 5 shells each, and
    /// each hit halves the interval, so a hot pillbox gives few hits.
    func walledSortieHits(interval: Float, walls: Int) -> Int {
        // From a model of a sortie: hits for the intervals 6, 12, 25, 50, 100.
        let intervals: [Float] = [6, 12, 25, 50, 100]
        let table: [[Float]] = [[2, 5, 7, 8, 9], [4, 7, 9, 10, 11], [7, 9, 11, 12, 14]]
        let row = table[max(0, min(table.count - 1, walls - 1))]
        let i = intervals.lastIndex { $0 <= interval } ?? 0
        if i >= intervals.count - 1 { return Int(row[row.count - 1]) }
        let f = (interval - intervals[i]) / (intervals[i + 1] - intervals[i])
        return Int(row[i] + f * (row[i + 1] - row[i]))
    }

    /// Returns about how many hits a sortie lands on a pillbox whose fire
    /// interval is `interval` ticks at the start: about 8 on a calm pillbox,
    /// and fewer on a hot one, because each hit halves the interval.
    func expectedSortieHits(interval: Float) -> Int {
        return Int(2 * log2(max(interval, PillHeatTracker.hottestInterval) / PillHeatTracker.hottestInterval))
    }

    /// Returns the hits that the tank takes while it kills a pillbox of
    /// `armour` that fires each `interval` ticks when the tank comes in range.
    /// Each hit on the pillbox halves its interval.
    func hitsToFinish(armour: Int, interval: Float) -> Float {
        var hits = finishAimTicks / interval
        var current = interval
        for _ in 1..<max(armour, 1) {
            current = max(current / 2, PillHeatTracker.hottestInterval)
            hits += finishReloadTicks / current
        }
        return hits
    }

    /// Returns true when the armour of the tank covers the hits of the kill of
    /// `pill`, if the pillbox fires each `interval` ticks at the start.
    /// Another tank can take a weak pillbox with a few shells, so the tank
    /// spends its armour on the kill and refuels afterwards.
    func canFinish(_ pill: PillInfo, interval: Float) -> Bool {
        guard Parameters.sorties.finishWeakPills, pill.armorLevel > 0,
              Int(stocks.shells) > Int(pill.armorLevel) else { return false }
        return armourToFinish(pill, interval: interval) <= Float(stocks.armour)
    }

    /// Returns the armour with which the tank kills `pill` in one sortie from
    /// behind `walls` walls and keeps `Parameters.sorties.finishReserve`, if
    /// the pillbox fires each `interval` ticks at the start. Each wall stops
    /// `wallShells` shells.
    func armourToFinish(_ pill: PillInfo, interval: Float, walls: Int = 0) -> Float {
        let hits = hitsToFinish(armour: Int(pill.armorLevel), interval: interval) - Float(walls * wallShells)
        return 5 * max(hits, 0) + Parameters.sorties.finishReserve
    }

    /// The shells of a pillbox that one wall stops before it falls.
    var wallShells: Int { 5 }

    /// Returns the walls that the tank can expect to have in an attack on
    /// `pill` that it starts now: those of `wallCount`, when the builder lives
    /// and the tank has the trees for them. A pillbox for which the brain found
    /// no walls a short time ago gives 0.
    func expectedWalls(for pill: PillInfo) -> Int {
        let walls = wallCount(for: pill)
        guard gameState.builder != .dead, stocks.trees >= Int32(2 * walls),
              !pillMemory.withoutWalls.isPaused(pill.number, at: tickCount) else { return 0 }
        return walls
    }

    /// Throws the reason when the tank cannot go back in and finish the weak
    /// pillbox `pill` behind walls, with armour that is too low without them.
    /// An enemy tank near would find a tank with little armour.
    func checkFinishBehindWalls(of pill: PillInfo) throws(GoalSkip) {
        guard Parameters.sorties.finishWeakPills else { throw .off }
        guard isWeak(pill) else { throw GoalSkip("the pillbox is too strong") }
        guard world.pillsCovering(pill).isEmpty else { throw GoalSkip("another pillbox covers it") }
        guard fightOrFlight.threat == nil else { throw GoalSkip("an enemy tank is near") }
        guard Int(stocks.shells) > pill.armorLevel else { throw GoalSkip("too few shells") }
        guard gameState.builder != .dead else { throw GoalSkip("the builder is dead") }
        guard stocks.trees >= Int32(2 * wallCount(for: pill)) else { throw GoalSkip("too few trees") }
        let walls = expectedWalls(for: pill)
        guard walls > 0 else { throw GoalSkip("no walls fit there") }
        guard Float(stocks.armour) >= max(armourToFinish(pill, interval: PillHeatTracker.calmInterval, walls: walls),
                                          Parameters.sorties.weakPillArmour) else {
            throw GoalSkip("too little armour, also behind walls")
        }
    }

    /// True when the tank is on an attack that finishes a weak pillbox. It
    /// then does not break off to refuel.
    var finishesWeakPill: Bool {
        state.pillAttack?.finishing ?? false
    }

    /// Returns true when a sortie without walls ends after a burst: the
    /// shells in flight can kill the pillbox, or the tank took its hits or is
    /// down to `burstMinArmour`, or a shell will hit it. When a few more shells can kill the pillbox, the
    /// tank stays and fires them (`Parameters.sorties.burstFinishShells`).
    func burstIsOver(_ attack: PillAttack, pill: PillInfo, dist: Float) -> Bool {
        guard Parameters.sorties.burstHits > 0, Int(pill.armorLevel) < attack.firingPillArmour,
              WorldModel.pillRange - dist <= pillCeaseMaxDepth else { return false }
        if Parameters.sorties.burstFinishShells > 0 {
            let shellsToKill = attack.firingPillArmour - Int(attack.firingShells - stocks.shells)
            if shellsToKill <= 0 { return true }
            if shellsToKill <= Int(Parameters.sorties.burstFinishShells) { return false }
        }
        return stocks.armour <= attack.firingArmour - Int32(5 * Parameters.sorties.burstHits)
            || (Parameters.sorties.burstMinArmour > 0 && Float(stocks.armour) <= Parameters.sorties.burstMinArmour)
            || (Parameters.sorties.burstEarlyExit && dodger.hitIsComing(gameState: gameState, current: .brake))
    }

    /// Ends the fire on `pill`. Near the edge of the pillbox's range, the tank
    /// stands still and a few hits push it out of range. Farther in, the hits
    /// cost too much, so the tank drives out of range.
    func endPillSortie(_ attack: inout PillAttack, pill: PillInfo, dist: Float, reason: String) {
        NSLog("[Brain] Sortie on pillbox %d ends (%@): the tank has %d armour and %d shells, the pillbox %d armour at %.1f tiles",
              pill.number, reason, stocks.armour, stocks.shells, pill.armorLevel, dist)
        attack.endedWithBurst = reason == burstReason
        if WorldModel.pillRange - dist <= pillCeaseMaxDepth {
            var cease = PillAttack.Cease(tick: gameState.tick, distance: dist, armour: stocks.armour)
            if reason == burstReason {
                // After a burst the tank turns less far: a sharper turn
                // keeps it longer in the fire of the angry pillbox.
                cease.dodgeAngle = Parameters.sorties.burstDodgeAngle
            }
            attack.phase = .ceasing(cease)
        } else if let safe = world.nearestSafeTile(from: tankTile) {
            NSLog("[Brain] Too deep in the range of pillbox %d — escaping", pill.number)
            attack.phase = .approaching
            planPathToTarget(from: tankTile, to: safe)
            state = .escaping(to: safe)
        } else {
            attack.phase = .ceasing(PillAttack.Cease(tick: gameState.tick, distance: dist, armour: stocks.armour))
        }
    }

    /// Returns true when a shell that `pill` fired is in flight: a shell
    /// within the reach of its shells that flies away from the pillbox.
    func pillShellsInFlight(from pill: PillInfo) -> Bool {
        guard gameState.shellscount > 0 else { return false }
        let shells = gameState.shells
        let centre = pill.pos.vec2f
        for i in 0..<Int(gameState.shellscount) {
            let shell = shells[i]
            let d = distance(shell.position, centre)
            guard d > 0.3, d <= pillShellReach + 0.5 else { continue }
            if abs(normalizeAngle(shell.direction - angleTo(from: centre, to: shell.position))) < 0.3 {
                return true
            }
        }
        return false
    }

    /// Returns the side of the turn out of the range of `pill`: +1 for a
    /// turn to the left of the line from the pillbox to the tank, -1 for the
    /// right. The tank turns through a half circle, so the brain picks the
    /// side where the tank can drive further across the line.
    func dodgeSide(from pill: PillInfo) -> Float {
        let away = angleTo(from: pill.pos.vec2f, to: gameState.tankposition)
        func room(_ side: Float) -> Int {
            let heading = away + side * Float.pi / 2
            var tiles = 0
            for step in 1...4 {
                let p = Vec2f(x: gameState.tankposition.x + cosf(heading) * Float(step),
                               y: gameState.tankposition.y - sinf(heading) * Float(step))
                guard world.tankSpeed(on: tilePosFromVec2f(p)) > 0 else { break }
                tiles += 1
            }
            return tiles
        }
        return room(1) >= room(-1) ? 1 : -1
    }

    /// The half tiles ahead in which the way out looks at the ground.
    var wayOutSteps: Int { 6 }
    /// The share of a way out over fast ground that a kept heading still
    /// needs. Below it, the tank looks for a better way.
    var keptWayOutShare: Float { 0.6 }

    /// Turns the tank away from `pill` while it accelerates. A pillbox aims
    /// where a tank at its present velocity will be, so the shells miss a
    /// tank that turns and speeds up. A tank that drives straight away at
    /// full speed leaves the reach of the shells before they catch it.
    /// `cease` gives the side and the angle of the way out from the line
    /// from the pillbox to the tank, and keeps the heading that the tank
    /// takes. Set its side first.
    func dodgeOut(from pill: PillInfo, cease: inout PillAttack.Cease,
                  cmd: GSRobotCommandState) {
        let away = angleTo(from: pill.pos.vec2f, to: gameState.tankposition)
        let side = cease.side
        let base = cease.dodgeAngle
        // The nearest heading to the way out along which the tank can drive
        // 3 tiles on land: deep water or a wall ahead turns the way out.
        // Slow ground, such as swamp, counts only with `fastWayOut` off: a
        // slow tank stays long in the fire.
        let fastOnly = Parameters.sorties.fastWayOut
        // The ground of a way out: the sum over 3 tiles, 1 for each half tile
        // of fast ground, less for forest, which hides the tank and stops
        // shells, and little for other slow ground. Water and walls end it.
        func ground(_ heading: Float) -> Float {
            var sum: Float = 0
            for step in 1...wayOutSteps {
                let reach = Float(step) * 0.5
                let p = Vec2f(x: gameState.tankposition.x + cosf(heading) * reach,
                              y: gameState.tankposition.y - sinf(heading) * reach)
                let tile = tilePosFromVec2f(p)
                guard world.tankSpeed(on: tile) > 0, !world.isWaterTile(at: tile) else { break }
                sum += !fastOnly || world.tankSpeed(on: tile) >= kGrassMaxSpeed ? 1
                    : world.isForestTile(at: tile) ? 0.7 : 0.2
            }
            return sum
        }
        let best = Float(wayOutSteps)
        var target = away + side * base * Float.pi / 180
        var offsets = [base, -base, base + 20, -base - 20, base + 40, -base - 40, base + 60, base + 80, base + 100]
        // On a lane of road, the tank leaves straight along it.
        if world.tile(at: tilePosFromVec2f(gameState.tankposition)) == .roadTile {
            offsets.insert(0, at: 0)
        }
        if Parameters.sorties.keepWayOut, let held = cease.heading, ground(held) >= best * keptWayOutShare {
            target = held
        } else {
            var bestGround: Float = -1
            for offset in offsets {
                let heading = away + side * offset * Float.pi / 180
                let sum = ground(heading)
                if sum > bestGround + 0.1 { bestGround = sum; target = heading }
                if sum >= best { break }
            }
            cease.heading = target
        }
        let diff = normalizeAngle(target - gameState.tankangle)
        if diff > 0.05 {
            cmd.left = true
        } else if diff < -0.05 {
            cmd.right = true
        }
        if turnsOffFastGround(diff: diff) {
            cmd.decelerate = true
        } else {
            cmd.accelerate = true
        }
    }

    /// The angle in radians to its way out below which a tank drives on.
    var wayOutTurnAngle: Float { 0.5 }
    /// The distance in tiles ahead of the tank at which slow ground makes it
    /// turn on the spot.
    var wayOutLookAhead: Float { 0.8 }

    /// Returns true when the tank still turns by `diff` to its way out, stands
    /// on fast ground and would drive onto slow ground or water now.
    private func turnsOffFastGround(diff: Float) -> Bool {
        guard Parameters.sorties.turnOnFastGround, abs(diff) > wayOutTurnAngle,
              world.tankSpeed(on: tankTile) >= kGrassMaxSpeed else { return false }
        let ahead = tilePosFromVec2f(pointAhead(tiles: wayOutLookAhead))
        return world.isWaterTile(at: ahead) || world.tankSpeed(on: ahead) < kGrassMaxSpeed
    }

    /// Brings the tank out of the range of `pill` after a sortie. Then the brain
    /// chooses how the attack goes on.
    func leavePillRange(of pill: PillInfo, cease started: PillAttack.Cease, attack: inout PillAttack, dist: Float,
                        otherPillFires: Bool, cmd: GSRobotCommandState) {
        var cease = started
        // Stand still and let the hits push the tank out of range. The
        // shells in flight reach `pillShellReach` tiles, so wait until the tank is out
        // of their reach too, or until they had time to land. Then the
        // brain refuels, and attacks again when the pillbox is cool.
        if stocks.armour < cease.armour {
            cease.lastHitTick = gameState.tick
        }
        cease.armour = stocks.armour
        attack.phase = .ceasing(cease)
        let quietTicks = gameState.tick - cease.lastHitTick
        let outOfRange = dist > WorldModel.pillRange
        if dist > pillShellReach || (outOfRange && quietTicks >= pillShellFlightTicks) || otherPillFires {
            if Parameters.sorties.dodgeExit && gameState.tankspeed > 0.3 && !otherPillFires {
                // The way out ends at full speed: stop first, so that
                // the tank does not drive on into water.
                cmd.decelerate = true
                return
            }
            chooseAfterSortie(against: pill, attack: &attack, otherPillFires: otherPillFires)
            return
        }
        if Parameters.sorties.dodgeExit {
            if cease.side == 0 {
                cease.side = dodgeSide(from: pill)
                attack.phase = .ceasing(cease)
            }
            dodgeOut(from: pill, cease: &cease, cmd: cmd)
            attack.phase = .ceasing(cease)
            return
        }
        // When something behind the tank stops the hits from pushing it,
        // or the hits stop before the tank is out of range, drive out of
        // range.
        let pushed = dist - cease.startDistance
        let stuck = gameState.tick - cease.startTick >= pillCeaseStuckTicks && pushed < 0.25
        if !outOfRange && (stuck || quietTicks >= 2 * pillShellFlightTicks),
           let safe = world.nearestSafeTile(from: tankTile) {
            NSLog("[Brain] Hits do not push the tank from pillbox %d — escaping", pill.number)
            attack.phase = .approaching
            planPathToTarget(from: tankTile, to: safe)
            state = .escaping(to: safe)
            return
        }
        cmd.decelerate = true
        return
    }

    /// Chooses what the tank does out of range after a sortie: another pillbox,
    /// new walls, a wait until `pill` is cool, or another goal.
    func chooseAfterSortie(against pill: PillInfo, attack: inout PillAttack, otherPillFires: Bool) {
        NSLog("[Brain] Out of range of pillbox %d (armour %d)", pill.number, pill.armorLevel)
        attack.phase = .approaching
        if Parameters.fights.leavesPillsUnderTankFire, isShotByTank {
            attack.finishing = false
            state = .scanning
            return
        }
        if attack.endedWithBurst, !otherPillFires, canReturnAfterBurst(),
           let partner = coolPartner(of: pill) {
            // Another pillbox near is cool: the tank attacks it while
            // this one cools, and comes back to this one after.
            NSLog("[Brain] Pillbox %d while pillbox %d cools", partner.number, pill.number)
            startPillAttack(partner)
            return
        }
        if attack.endedWithBurst, !otherPillFires, canWallWhileCooling(pill: pill) {
            // The builder builds the walls for the next sortie while
            // the pillbox cools, and the tank goes back in behind them.
            NSLog("[Brain] Walls for pillbox %d while it cools: the tank has %d armour", pill.number, stocks.armour)
            attack.returns += 1
            attack.take = nil
            attack.spot = nil
            attack.wallsPlanned = false
            attack.wantsWalls = true
            attack.endedWithBurst = false
            route.restart()
            return
        }
        if attack.endedWithBurst, !otherPillFires, canReturnAfterBurst() {
            NSLog("[Brain] Waiting for pillbox %d to cool: the tank has %d armour", pill.number, stocks.armour)
            attack.phase = .cooling(startTick: tickCount)
            return
        }
        if Parameters.walls.walledRetry, attack.take != nil, !otherPillFires,
           stocks.armour >= Int32(pillRetryArmour), stocks.shells > Int32(kLowShellsThreshold),
           stocks.armour > armourToCease(attack, dist: pillFiringDistance) {
            // Build the walls again and attack again when the
            // pillbox is cool enough (see buildWalls).
            NSLog("[Brain] Walls again for pillbox %d", pill.number)
            attack.take = nil
            attack.spot = nil
            attack.wallsPlanned = false
            route.restart()
            return
        }
        if !otherPillFires, attack.returns < finishReturnsLimit,
           !canFinish(pill, interval: PillHeatTracker.calmInterval) {
            do throws(GoalSkip) {
                try checkFinishBehindWalls(of: pill)
                NSLog("[Brain] Walls to finish pillbox %d (armour %d) with %d armour", pill.number, pill.armorLevel,
                      stocks.armour)
                attack.returns += 1
                attack.take = nil
                attack.spot = nil
                attack.wallsPlanned = false
                attack.wantsWalls = true
                attack.countsOnWalls = true
                attack.finishing = true
                attack.endedWithBurst = false
                route.restart()
                return
            } catch {
                NSLog("[Brain] No finish behind walls of pillbox %d (armour %d) with %d armour, %d trees: %@", pill.number,
                      pill.armorLevel, stocks.armour, stocks.trees, error.reason)
            }
        }
        if !otherPillFires, attack.returns < finishReturnsLimit,
           canFinish(pill, interval: PillHeatTracker.calmInterval) {
            NSLog("[Brain] Staying to finish pillbox %d: the tank has %d armour, the pillbox %d",
                  pill.number, stocks.armour, pill.armorLevel)
            attack.phase = .cooling(startTick: tickCount)
            attack.finishing = true
            return
        }
        attack.finishing = false
        state = .scanning
    }

    /// Fires at `pill` when the tank stands at its firing spot, or brings a
    /// tank that fires back to the spot. Returns true when it did, or when the
    /// attack ends here, and false when the tank must drive to a spot first.
    func firesAtPill(_ pill: PillInfo, attack: inout PillAttack, dist: Float, otherPillFires: Bool,
                     cmd: GSRobotCommandState) -> Bool {
        // A shell from a boat explodes on land, so the tank fires from land.
        let onLand = gameState.tankhasboat == 0 && !world.isWaterTile(at: tankTile)
        // Behind walls, the tank aims past them at a part of the pillbox
        // tile, not at its centre.
        // With `forestLanes`, the tank cuts a lane through the forest and
        // keeps the forest of the plan, which stops the pillbox's shells.
        let window = attack.take.flatMap {
            world.aimWindow(at: pill.pos, from: gameState.tankposition,
                            walls: Parameters.walls.forestLanes > 0 ? Set($0.allWalls) : [],
                            cutForest: Parameters.walls.forestLanes > 0)
        }.flatMap { $0.isUsable ? $0 : nil }
        let reaches = window != nil || aiming.canReach(tile: pill.pos, from: gameState.tankposition)
        let lineIsOpen = window != nil
            || (world.coverShells(from: gameState.tankposition, to: pill.pos).map { $0 <= attack.coverLimit } ?? false)
        let canFire = onLand && !otherPillFires && reaches && lineIsOpen
        let firing: Bool
        if case .firing = attack.phase { firing = true } else { firing = false }
        // In the range of a pillbox that it passes, a tank that turns back
        // stays in the fire longer than one that drives on.
        let passesPill = Parameters.sorties.driveOnPastPills && otherPillFires
        if !firing && stocks.armour <= Int32(armourToGiveUp(attack, on: pill)) && !deathRefuel.isActive && !passesPill {
            // Hits on the way cost too much armour: refuel first.
            NSLog("[Brain] Armour too low to attack pillbox %d", pill.number)
            attack.phase = .approaching
            state = .scanning
            return true
        }
        // Brake in time to stop near the edge of the gun's reach: each tile
        // deeper in the pillbox's range costs more hits on the way out.
        let stopping = stoppingDistance(speed: gameState.tankspeed)
        // In a lane take, the walls cover the whole lane, but the tank's
        // shells pass them only from the spot: the tank stops on it.
        if !firing, let take = attack.take, take.lane {
            let toSpot = distance(gameState.tankposition, take.spot.vec2f)
            if toSpot < 3 && toSpot >= 0.3 {
                let steer = steering.steerToward(target: take.spot.vec2f, gameState: gameState, stopAtTarget: true)
                applySteeringToCmd(steer, cmd: cmd)
                if gameState.tankspeed > sqrtf(2 * kTankAcceleration * max(toSpot - 0.15, 0)) + 0.2 {
                    cmd.accelerate = false
                    cmd.decelerate = true
                }
                return true
            }
        }
        let atSpot = attack.take.map { !$0.lane || distance(gameState.tankposition, $0.spot.vec2f) < 0.3 } ?? true
        // On the way to its spot, the tank can get a clear shot from much
        // nearer. There, nearly each shell of the pillbox hits it, so it
        // drives on.
        let tooNear = attack.take == nil && Float(pill.armorLevel) > Parameters.sorties.pointBlankArmour
            && dist - stopping < Parameters.sorties.minFireDistance
        if canFire && atSpot && (firing || (dist - stopping <= pillFiringDistance && !tooNear)) {
            // Stand, turn the gun to the pillbox and fire.
            if !firing {
                attack.firingArmour = stocks.armour
                attack.firingPillArmour = Int(pill.armorLevel)
                attack.firingShells = stocks.shells
            }
            attack.phase = .firing
            attack.blockedSteps = 0
            cmd.decelerate = true
            aim(at: pill, through: window, dist: dist, startsNow: !firing, cmd: cmd)
            endSortieWhenSpent(against: pill, attack: &attack, dist: dist)
            return true
        }
        if firing && dist <= pillFireReach && onLand {
            // The tank can lose the clear line for a moment while it brakes
            // and drifts from the firing spot. It drives back to the spot,
            // and does not end the sortie with its armour whole.
            if !otherPillFires && reaches && !lineIsOpen && attack.blockedSteps < pillBlockedStepsLimit,
               let spot = attack.spot {
                attack.blockedSteps += 1
                applySteeringToCmd(steering.steerToward(target: spot.vec2f, gameState: gameState, stopAtTarget: true), cmd: cmd)
                return true
            }
            // A hit pushes the tank 0.5 to 1 tile from the pillbox, and a firing
            // spot lies at the edge of the reach of the gun, so one hit can
            // put the tank out of reach with armour to spare. While the tank
            // has that armour, it drives the short way back in and fires on.
            // The armour must also cover the hits of the drive back in, which
            // depend on how fast the pillbox fires.
            // Behind walls the aim window needs the reach of the gun, so a
            // tank that a hit pushed out of reach has no window. The walls
            // still stand between the tank and the pillbox, so the way back
            // in is open.
            let wayBackIsOpen = lineIsOpen || attack.take != nil
            let canStepBack = !otherPillFires && wayBackIsOpen && !reaches && dist <= pillFiringDistance + pillStepBackDistance
            var stepBackArmour = pillReapproachArmour(atDistance: dist, interval: pillHeat.fireInterval(of: pill.number))
            // With `wallReturn`, walls that still stand stop most hits on
            // the way back in.
            if Parameters.walls.wallReturn > 0, let take = attack.take, !take.allWalls.isEmpty,
               take.allWalls.allSatisfy({ world.isShellBlock(at: $0) }) {
                stepBackArmour = min(stepBackArmour, 10 + pillHomeReserve)
            }
            if canStepBack && (deathRefuel.isActive || attack.finishing || stocks.armour > stepBackArmour) {
                applySteeringToCmd(steering.steerToward(target: pill.pos.vec2f, gameState: gameState), cmd: cmd)
                return true
            }
            endPillSortie(&attack, pill: pill, dist: dist,
                          reason: otherPillFires ? "another pillbox fires"
                              : (reaches ? "no clear shot"
                                 : (canStepBack ? "pushed out of the reach of the gun, the way back in needs \(stepBackArmour) armour"
                                    : "pushed out of the reach of the gun")))
            cmd.decelerate = true
            return true
        }
        return false
    }

    /// Turns the gun to `pill` and fires, through `window` when the tank stands
    /// behind walls.
    func aim(at pill: PillInfo, through window: AimWindow?, dist: Float, startsNow: Bool, cmd: GSRobotCommandState) {
        if let window = window {
            if startsNow {
                NSLog("[Brain] Firing at pillbox %d behind walls: %@, window %.3f", pill.number,
                      world.wallsProtect(from: gameState.tankposition, pill: pill.pos) ? "protected" : "open", window.halfWidth)
            }
            aimThrough(window, cmd: cmd)
        } else {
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
    }

    /// Returns the armour at which the tank stops firing at `pill` from `dist`
    /// tiles. A sortie makes sense only with more armour than this.
    func armourToCease(_ attack: PillAttack, dist: Float) -> Int32 {
        if attack.finishing { return 0 }
        return attack.returns > 0 ? Int32(pillCeaseArmour) : pillCeaseArmourLevel(atDistance: dist)
    }

    /// The shells that still kill a pillbox at which the tank goes on firing
    /// while an enemy tank shoots at it.
    var shotSortieShells: Int { 2 }
    /// The steps for which the tank leaves a pillbox alone after the fire of an
    /// enemy tank ended its sortie: 10 seconds.
    var shotSortiePause: Int { 500 }

    /// Ends the sortie when an enemy tank shoots at the tank, or when the
    /// armour, the shells, the walls or the burst of the tank are spent.
    func endSortieWhenSpent(against pill: PillInfo, attack: inout PillAttack, dist: Float) {
        // Stop firing while the armour still covers the hits that push
        // the tank out of the reach of the pillbox's shells.
        // Deeper in the range, the tank drives out (see endPillSortie), so
        // it never keeps more than pillCeaseMaxArmour for the way out.
        // A tank that came back for another burst drives out at once after
        // the burst, so it keeps less.
        // Behind cover that no pillbox shoots past, it needs none for the way out.
        let isCovered = isOutOfPillFire
        let ceaseArmour = isCovered ? min(Int32(pillCeaseArmour), armourToCease(attack, dist: dist))
            : armourToCease(attack, dist: dist)
        let outOfShells = stocks.shells <= Int32(kLowShellsThreshold)
        if deathRefuel.isActive {
            // A tank that a death refuels keeps firing: it has no trip to a
            // base to save its armour for. Without shells it stays in the
            // fire of the pillbox until the pillbox kills it. When the
            // pillbox does not hit it, another pillbox must.
            if outOfShells {
                let since = attack.deathWaitSince ?? gameState.tick
                attack.deathWaitSince = since
                if gameState.tick - max(since, lastHitTick) > deathWaitTicks {
                    abandonPillAttack(pill, reason: "no shells, and it does not hit the tank")
                    attack.deathWaitSince = nil
                }
            }
        } else if Parameters.fights.leavesPillsUnderTankFire, isShotByTank, !enemyDrawsFire(of: pill),
                  attack.firingPillArmour - Int(attack.firingShells - stocks.shells) > shotSortieShells {
            // The fire of two sides costs more than the pillbox is worth.
            attack.finishing = false
            pillMemory.paused.pause(pill.pos, for: shotSortiePause, at: tickCount)
            endPillSortie(&attack, pill: pill, dist: dist, reason: "an enemy tank shoots")
        } else if stocks.armour <= ceaseArmour || outOfShells {
            endPillSortie(&attack, pill: pill, dist: dist,
                          reason: stocks.armour <= ceaseArmour ? "armour" : "shells")
        } else if let take = attack.take, wallsAreSpent(take, pill: pill) {
            endPillSortie(&attack, pill: pill, dist: dist, reason: "walls")
        } else if attack.take == nil, !attack.finishing, !enemyDrawsFire(of: pill), burstIsOver(attack, pill: pill, dist: dist) {
            // Without walls, the hits come faster with each hit on the
            // pillbox. The tank leaves after a burst, while its shells are
            // still in flight.
            endPillSortie(&attack, pill: pill, dist: dist, reason: burstReason)
        }
    }

    /// Turns the gun toward a range of `range` tiles, at most the reach of
    /// the gun, so that the tank can fire as soon as it stands on its spot.
    /// The gun changes its range slowly.
    func setGunRange(_ range: Float, cmd: GSRobotCommandState) {
        let wanted = min(range, kMaxRange)
        if gameState.gunrange < wanted - 0.25 {
            cmd.gunup = true
        } else if gameState.gunrange > wanted + 0.75 {
            cmd.gundown = true
        }
    }

    /// Turns the tank into the middle of `window`, sets the gun range to
    /// reach the pillbox tile, and fires when the tank points inside the
    /// window.
    func aimThrough(_ window: AimWindow, cmd: GSRobotCommandState) {
        let diff = normalizeAngle(window.centre - gameState.tankangle)
        let threshold = max(window.halfWidth / 3, 0.004)
        if diff > threshold {
            cmd.left = true
        } else if diff < -threshold {
            cmd.right = true
        }
        // The gun must reach at least past the entry into the pillbox tile,
        // or the tank never fires.
        let wantedRange = min(window.entryDistance + 1.0, kMaxRange)
        if gameState.gunrange < min(max(wantedRange - 0.25, window.entryDistance + 0.2), kMaxRange) {
            cmd.gunup = true
        } else if gameState.gunrange > wantedRange + 0.75 {
            cmd.gundown = true
        }
        cmd.fire = abs(diff) < window.halfWidth - AimWindow.edge && gameState.gunrange >= window.entryDistance + 0.15
    }
}
