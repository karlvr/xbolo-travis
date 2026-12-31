//
//  TravisBrain+Retreat.swift
//  Travis
//
//  The retreat to a base, and the choice between a retreat and a fight.
//

import Foundation
import BoloKit

extension TravisBrain {

    /// The shells with which a tank on its way to a base with shells plans
    /// its path through walls: one wall and a shell to spare.
    var retreatWallShells: Int32 { 6 }

    /// The shells that a tank needs to shoot through walls on its way to a
    /// base that refills its shells.
    var refillWallShells: Int32 { 2 }

    /// The shells that a base needs for a tank on its way there to shoot
    /// walls.
    var retreatWallBaseShells: Float { 20 }

    /// The tiles by which the drive to another base must be shorter before the
    /// tank changes its target.
    var baseSwitchMargin: Float { 2 }

    /// The most steps that a tank waits for a pillbox to calm down: 40
    /// seconds.
    var calmCrossingSteps: Int { 2000 }

    /// Returns true when the tank needs to refuel and a friendly base exists
    /// to refuel on. Without such a base, the brain goes on and avoids danger.
    func shouldRetreat(gameState: GSRobotGameState) -> Bool {
        return (Float(gameState.tankarmor) <= fightOrFlight.retreatArmour || fightOrFlight.advice == .retreat)
            && !deathRefuel.isActive
            && world.nearestSafeFriendlyBase(to: tilePosFromVec2f(gameState.tankposition)) != nil
    }

    /// Returns the weighing of a retreat against a fight for the enemy tank
    /// that is nearest to the tank, with the distance to the best refuel base.
    func makeFightOrFlight(gameState: GSRobotGameState, tankTile: TilePos) -> FightOrFlight {
        let tank = gameState.tankposition
        var threat: TankThreat?
        var baseTiles: Float?
        if let enemy = world.enemyTanks.min(by: { distance($0.position, tank) < distance($1.position, tank) }) {
            let dist = distance(enemy.position, tank)
            if dist <= FightOrFlight.hunterDistance && dist > 0.01 {
                let approach = approachSpeed(of: enemy, toward: tank)
                threat = TankThreat(player: enemy.player, distance: dist, approach: approach,
                                    armour: enemyWatch.armour(of: enemy.player, at: gameState.tick),
                                    chaseRate: huntersRate,
                                    canShoot: dist <= fightEngageDistance && hasClearShot(at: enemy, gameState: gameState)
                                        && gameState.tankhasboat == 0)
                baseTiles = rankedRefuelBases(near: tankTile).first.map { $0.base.pos.floatDistance(to: tankTile) * 1.25 }
            }
        }
        return FightOrFlight(armour: Float(gameState.tankarmor), shells: Float(gameState.tankshells), threat: threat,
                             baseTiles: baseTiles, profileRetreatArmour: Float(world.risk.retreatArmour))
    }

    func transitionToRetreat(tankTile: TilePos) {
        noteRule("retreat")
        state = .retreatingToRefuel(to: nil)
        refuel.calmCrossingTick = nil
        if let threat = fightOrFlight.threat, fightOrFlight.isHunted {
            NSLog("[Brain] Retreating at %.0f armour from the tank of player %d, %.1f tiles away, with about %.0f armour, "
                  + "which hits %.2f times a second; the retreat armour is %.0f, the profile %.0f",
                  fightOrFlight.armour, threat.player, threat.distance, threat.armour, threat.chaseRate,
                  fightOrFlight.retreatArmour, fightOrFlight.profileRetreatArmour)
        }
        if let base = refuelBaseCandidate(near: tankTile) {
            state = .retreatingToRefuel(to: base)
            logRefuelChoice("Refuelling at", base: base)
        }
        route.restart() // Force immediate replan
    }

    /// Returns true when the tank at `tankTile` does better to go to `base`
    /// than to go on to its target `current`: `base` is neutral and `current`
    /// is not, or the path to `base` is shorter. As in `pickTargetBase`, each
    /// pillbox that covers a base counts as 40 more tiles.
    func isBetterDrive(to base: BaseInfo, than current: BaseInfo, from tankTile: TilePos) -> Bool {
        guard let now = world.base(at: current.pos), now.ownership == base.ownership else { return true }
        func cost(_ target: BaseInfo) -> Float? {
            pathfinder.findPath(from: tankTile, to: target.pos, breakWalls: stocks.shells >= wallBreakMinShells).map {
                $0.totalCost / grassPathCost
                    + Parameters.bases.baseCoverTiles * world.armourFactor * Float(world.pillsThreatening(target.pos).count)
            }
        }
        guard let currentCost = cost(now) else { return true }
        guard let otherCost = cost(base) else { return false }
        return otherCost + baseSwitchMargin < currentCost
    }

    func handleRetreating(cmd: GSRobotCommandState, gameState: GSRobotGameState, tankTile: TilePos) {
        guard let base = state.refuelBase else {
            // No friendly base known - scan for one
            if let fb = refuelBaseCandidate(near: tankTile) {
                state = .retreatingToRefuel(to: fb)
            } else {
                // No friendly base at all - just keep fighting
                state = .scanning
                return
            }
            return
        }

        let distToBase = distance(gameState.tankposition, base.pos.vec2f)

        if handleShelter(cmd: cmd, gameState: gameState, tankTile: tankTile) {
            return
        }
        if handleHiding(cmd: cmd, gameState: gameState, tankTile: tankTile) {
            return
        }

        // Check if we've arrived
        // A base refuels a tank on its tile.
        if tankTile == base.pos && gameState.tankspeed < 1.0 {
            state = .refueling(at: base)
            return
        }

        // Near the base, brake in time to stop on it: a tank that slides
        // past a base on the coast drowns.
        if distToBase <= stoppingDistance(speed: gameState.tankspeed) + 2.0
            && world.shellPathIsClear(from: gameState.tankposition, to: base.pos)
            && !world.lineCrossesBlockedTile(from: gameState.tankposition, to: base.pos) {
            let steer = steering.steerToward(target: parkingPoint(on: base), gameState: gameState, stopAtTarget: true)
            applySteeringToCmd(steer, cmd: cmd)
            return
        }

        // The stocks of a base that the tank passes can differ from the
        // estimate. Change to a base that serves the tank better.
        if route.planIsOld, distToBase > 3,
           pillDeliveryBase(tankTile: tankTile)?.number != base.number,
           let better = betterBase(than: base, near: tankTile) {
            logRefuelChoice("Changing the refuel base to", base: better)
            state = .retreatingToRefuel(to: better)
            route.restart()
            return
        }

        // Replan periodically (not every tick — A* is expensive). When no
        // path leads to this base, for example because an enemy tank blocks
        // it, refuel on another one.
        // A base with shells refills the shells that the walls cost.
        let shootsWalls = fightOrFlight.threat == nil && stocksOf(base, at: gameTick).shells >= retreatWallBaseShells
        // A tank that already shoots its way through a wall keeps going
        // while it has shells: the way round costs more time than the shells.
        let isShootingWall = route.path.flatMap { nextWall(on: $0, gameState: gameState) } != nil
        if route.planIsOld
            && !planPathToTarget(from: tankTile, to: base.pos, breakWalls: shootsWalls, avoidingTanks: true,
                                 wallShells: isShootingWall ? 1 : retreatWallShells),
           let other = rankedRefuelBases(near: tankTile, excluding: [base.number]).first?.base {
            NSLog("[Brain] No path to the base at (%d, %d) — refuelling at (%d, %d)",
                  base.pos.x, base.pos.y, other.pos.x, other.pos.y)
            state = .retreatingToRefuel(to: other)
            // Plan to the other base now. When no path leads there either, the
            // next try waits for the replan interval, so that two blocked
            // bases do not cost a full search in each step.
            planPathToTarget(from: tankTile, to: other.pos, avoidingTanks: true)
            return
        }

        // A tank that one more hit kills waits out of range until a hot
        // pillbox on its way is calm.
        if waitsForCalmCrossing(gameState: gameState, tankTile: tankTile) {
            cmd.decelerate = true
            return
        }
        refuel.calmCrossingTick = nil

        // Follow path to friendly base
        if let path = route.path, !path.isEmpty {
            followPathBreakingWalls(path, cmd: cmd, gameState: gameState, tolerance: SteeringController.travelTolerance)
        } else {
            // No path to friendly base — stop and wait for the next scheduled replan
            cmd.decelerate = true
        }
    }

    /// Returns true when the tank waits before it drives on to its base: one
    /// more hit kills it, it is out of the range of every pillbox, and the
    /// next tiles of its path lie in the range of a hot pillbox. Walls do not
    /// count as cover: shells break them. The tank waits at
    /// most `calmCrossingSteps`.
    func waitsForCalmCrossing(gameState: GSRobotGameState, tankTile: TilePos) -> Bool {
        guard Parameters.refuel.calmCrossing, gameState.tankarmor < 5,
              world.pillsInRange(tankTile).isEmpty, let path = route.path else { return false }
        if let start = refuel.calmCrossingTick, tickCount - start > calmCrossingSteps { return false }
        let ahead = path.waypoints.prefix(10)
        guard let hot = ahead.lazy.flatMap({ self.world.pillsInRange($0) })
            .first(where: { self.pillHeat.fireInterval(of: $0.number) < PillHeatTracker.calmInterval }) else { return false }
        if refuel.calmCrossingTick == nil {
            NSLog("[Brain] Waiting for pillbox %d to calm down before the way to the base", hot.number)
            refuel.calmCrossingTick = tickCount
        }
        return true
    }
}
