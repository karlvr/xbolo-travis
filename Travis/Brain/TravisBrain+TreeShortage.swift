import Foundation

/// A kind of work that the tank does not start, or stops, when it has too
/// few trees. Use it to name the work in a log line of a tree shortage.
enum TreeJob: String {
    case placePill = "a carried pillbox near a base"
    case repairPill = "a pillbox repair"
    case repairTrip = "a repair trip"
    case repairTripEnd = "the rest of a repair trip"
    case road = "a road"
    case bridge = "a bridge for a pillbox"
    case takeWalls = "the walls of a pillbox attack"
    case laneRoad = "a road on the lane of a pillbox attack"
    case causeway = "a causeway to the walls of a pillbox attack"
    case blockerPill = "a blocker pillbox in a pillbox attack"
    case shieldWall = "a shield wall for a pickup"
    case landingWalls = "the walls round an enemy landing"
    case landingWall = "the next wall round an enemy landing"
    case urgentPill = "a pillbox before the tank dies"
    case nearEnemyPill = "a pillbox against a near enemy tank"
    case fieldPill = "a pillbox in the field"
}

extension TravisBrain {
    /// The steps after the last shortage of a job within which a new
    /// shortage of that job counts as the same one.
    var treeShortageGapSteps: Int { 500 }

    /// Returns true when the tank has at least `needed` trees. When it has
    /// fewer, the brain logs the shortage for `job`, once for each spell of
    /// shortage. Use it only where `job` would start or go on with the trees,
    /// so that the log counts the work that the trees stop. It does not
    /// change what the brain does.
    func hasTrees(_ needed: Int32, for job: TreeJob, gameState: GSRobotGameState) -> Bool {
        let have = gameState.tanktrees
        guard have < needed else { return true }
        let last = treeSupply.shortageTicks[job]
        if last.map({ tickCount - $0 > treeShortageGapSteps }) ?? true {
            NSLog("[Brain] Too few trees for %@: has %d, needs %d", job.rawValue, have, needed)
        }
        treeSupply.shortageTicks[job] = tickCount
        return false
    }
}
