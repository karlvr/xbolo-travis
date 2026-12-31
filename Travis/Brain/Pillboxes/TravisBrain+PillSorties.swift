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
}
