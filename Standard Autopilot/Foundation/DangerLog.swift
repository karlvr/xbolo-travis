//
//  DangerLog.swift
//  Standard Autopilot
//
//  Writes samples of pillbox danger for the training of a hit model.
//

import Foundation

/// Writes one JSON line for each tick on which a live hostile pillbox is in
/// range of the tank, or on which the tank lost armour or died. Each line
/// gives what the player sees of the tank and of each such pillbox. A
/// training tool reads the lines and learns the chance of a hit from them.
///
/// Only a tuning build (the compilation condition `FIGHT_TUNING`) writes the
/// log, to the file that the environment variable `XBDANGERLOG` names. In
/// other builds, and without the variable, `shared` is nil.
final class DangerLog {
    /// The distance in tiles from the tank within which a pillbox goes into a
    /// sample: the range of a pillbox and a margin of 1 tile.
    static let reach: Float = WorldModel.pillRange + 1

    /// The log of this process, or nil when it writes none.
    static let shared: DangerLog? = LineLog(environment: "XBDANGERLOG").map(DangerLog.init)

    private let file: LineLog

    private init(file: LineLog) {
        self.file = file
    }

    /// Writes the line of one tick on which the tank lives. `armourBefore` is
    /// the armour of the tank on the tick before. `heat` gives the estimated
    /// fire interval of each pillbox, and `attacked` is the number of the
    /// pillbox that the tank attacks, or nil.
    func record(tick: Int32, gameState: GSRobotGameState, armourBefore: Int32, world: WorldModel,
                heat: PillHeatTracker, attacked: Int?) {
        let position = gameState.tankposition
        let tile = tilePosFromVec2f(position)
        let pills = world.pills.filter {
            $0.ownership == .hostile && $0.armorLevel > 0 && distance($0.pos.vec2f, position) <= Self.reach
        }
        let lost = armourBefore - gameState.tankarmor
        guard !pills.isEmpty || lost > 0 else { return }
        let visible = Set(world.pillsThreatening(tile).map(\.number))
        var entries: [String] = []
        for pill in pills {
            let offset = Vec2f(x: pill.pos.vec2f.x - position.x, y: pill.pos.vec2f.y - position.y)
            let bearing = normalizeAngle(atan2f(-offset.y, offset.x) - gameState.tankangle)
            entries.append(String(format: "{\"n\":%d,\"d\":%.3f,\"b\":%.3f,\"i\":%.1f,\"arm\":%d,\"see\":%d,\"att\":%d}",
                                  pill.number, distance(pill.pos.vec2f, position), bearing,
                                  heat.fireInterval(of: pill.number), pill.armorLevel,
                                  visible.contains(pill.number) ? 1 : 0, attacked == pill.number ? 1 : 0))
        }
        let cost = world.movementCost(at: tile) ?? -1
        let line = String(format: "{\"t\":%d,\"x\":%.3f,\"y\":%.3f,\"a\":%.3f,\"v\":%.3f,\"arm\":%d,\"lost\":%d,"
                          + "\"boat\":%d,\"water\":%d,\"forest\":%d,\"deep\":%d,\"cost\":%.2f,\"p\":[%@]}\n",
                          tick, position.x, position.y, gameState.tankangle, gameState.tankspeed,
                          gameState.tankarmor, lost, gameState.tankhasboat != 0 ? 1 : 0,
                          world.isWaterTile(at: tile) ? 1 : 0, world.isForestTile(at: tile) ? 1 : 0,
                          world.isDeepForest(at: tile) ? 1 : 0, cost, entries.joined(separator: ","))
        file.append(line)
    }

    /// Writes the line of the tick on which the tank died, with its armour on
    /// the tick before.
    func recordDeath(tick: Int32, armourBefore: Int32) {
        file.append(String(format: "{\"t\":%d,\"death\":1,\"arm\":%d}\n", tick, armourBefore))
        file.flush()
    }

}

/// Writes lines of text to a file in blocks. Only a tuning build (the
/// compilation condition `FIGHT_TUNING`) opens a file: use it for the logs
/// that training tools read.
final class LineLog {
    private let handle: FileHandle
    private var buffer = Data()

    /// Opens the file that the environment variable `environment` names, and
    /// empties it. In the name, `%PID%` stands for the number of the process,
    /// so that the robots of one game, each in its own process, write their
    /// own files. Returns nil when the variable is not set, when the file does
    /// not open, and in a build without `FIGHT_TUNING`.
    init?(environment: String) {
        #if FIGHT_TUNING
        guard let name = ProcessInfo.processInfo.environment[environment], !name.isEmpty else { return nil }
        let path = name.replacingOccurrences(of: "%PID%", with: String(ProcessInfo.processInfo.processIdentifier))
        FileManager.default.createFile(atPath: path, contents: nil)
        guard let handle = FileHandle(forWritingAtPath: path) else { return nil }
        self.handle = handle
        #else
        return nil
        #endif
    }

    /// Adds `line` to the file. The file gets the text in blocks of about 16
    /// KB, so the last lines of a process that stops can be lost.
    func append(_ line: String) {
        buffer.append(Data(line.utf8))
        if buffer.count > 1 << 14 { flush() }
    }

    /// Writes all added text to the file.
    func flush() {
        guard !buffer.isEmpty else { return }
        handle.write(buffer)
        buffer.removeAll(keepingCapacity: true)
    }
}
