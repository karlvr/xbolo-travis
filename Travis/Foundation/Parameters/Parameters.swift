//
//  Parameters.swift
//  Travis
//
//  The values that shape how the brain plays, and their change in a tuning
//  build.
//

import Foundation

/// The values that shape how the brain plays, in one group for each activity.
///
/// To add a value, declare it once in its group, with its default:
///
///     @Parameter var wallCount: Float = 2
///     @Parameter var alwaysWalls = true
///     @Experiment var coolWalls = false
///
/// A tuning build reads other values from the JSON file that the environment
/// variable `XBTAKEPARAMS` names, by the name of the value. A switch is 0 or 1
/// there. So a search can measure other values without a new build.
enum Parameters {
    /// The walls for a pillbox attack, and the firing spot behind them.
    static var walls: WallParameters { all.walls }
    /// The start and the end of a sortie against a pillbox, and the way out.
    static var sorties: SortieParameters { all.sorties }
    /// The passes of a take on fast, open ground.
    static var takePass: TakePassParameters { all.takePass }
    /// The pickup of dead pillboxes, and the place for carried ones.
    static var pickup: PickupParameters { all.pickup }
    /// The choice of the next pillbox to attack.
    static var pillChoice: PillChoiceParameters { all.pillChoice }
    /// The order of the goals, and the phases of the game.
    static var goals: GoalParameters { all.goals }
    /// The choice of the next base, and raids on hostile bases.
    static var bases: BaseParameters { all.bases }
    /// The refuel on friendly bases, and the retreat to them.
    static var refuel: RefuelParameters { all.refuel }
    /// The friendly pillboxes: their places, their repair and their defence.
    static var forts: FortParameters { all.forts }
    /// The supply of trees, and the forest that the builder cuts.
    static var trees: TreeParameters { all.trees }
    /// The roads that the builder lays.
    static var roads: RoadParameters { all.roads }
    /// The own builder, and the landing tiles of builders.
    static var builder: BuilderParameters { all.builder }
    /// The fights with other tanks and their builders, and the alliances.
    static var fights: FightChoiceParameters { all.fights }
    /// The cost of paths, above all the danger from pillboxes.
    static var paths: PathParameters { all.paths }
    /// The steering, the dodge of shells and the gun range.
    static var driving: DrivingParameters { all.driving }

    /// The groups of this process.
    private static let all = Groups()

    private final class Groups {
        let walls = WallParameters()
        let sorties = SortieParameters()
        let takePass = TakePassParameters()
        let pickup = PickupParameters()
        let pillChoice = PillChoiceParameters()
        let goals = GoalParameters()
        let bases = BaseParameters()
        let refuel = RefuelParameters()
        let forts = FortParameters()
        let trees = TreeParameters()
        let roads = RoadParameters()
        let builder = BuilderParameters()
        let fights = FightChoiceParameters()
        let paths = PathParameters()
        let driving = DrivingParameters()

        init() {
            #if FIGHT_TUNING
            guard let path = ProcessInfo.processInfo.environment["XBTAKEPARAMS"],
                  let data = FileManager.default.contents(atPath: path),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Double] else { return }
            var stored: [String: AdjustableParameter] = [:]
            for group in Mirror(reflecting: self).children {
                // A property wrapper stores the value `name` as `_name`.
                for value in Mirror(reflecting: group.value).children {
                    guard let label = value.label, let parameter = value.value as? AdjustableParameter else { continue }
                    stored[String(label.dropFirst())] = parameter
                }
            }
            for (name, number) in object {
                guard let parameter = stored[name] else {
                    NSLog("[Brain] Unknown take parameter %@", name)
                    continue
                }
                parameter.set(number)
            }
            #endif
        }
    }
}

/// A type that a parameter can have: a number or a switch.
protocol ParameterValue {
    /// Makes the value from a number of a tuning file.
    init(tuning number: Double)
}

extension Float: ParameterValue {
    init(tuning number: Double) { self = Float(number) }
}

extension Bool: ParameterValue {
    init(tuning number: Double) { self = number > 0 }
}

/// A parameter that a tuning file can change.
private protocol AdjustableParameter: AnyObject {
    func set(_ number: Double)
}

/// A value of the shipped play.
@propertyWrapper
final class Parameter<Value: ParameterValue>: AdjustableParameter {
    private(set) var wrappedValue: Value
    init(wrappedValue: Value) { self.wrappedValue = wrappedValue }
    fileprivate func set(_ number: Double) { wrappedValue = Value(tuning: number) }
}

/// A value of a rule that is not part of the shipped play: its default turns
/// the rule off. The rule stays for tests, and for another try later.
@propertyWrapper
final class Experiment<Value: ParameterValue>: AdjustableParameter {
    private(set) var wrappedValue: Value
    init(wrappedValue: Value) { self.wrappedValue = wrappedValue }
    fileprivate func set(_ number: Double) { wrappedValue = Value(tuning: number) }
}
