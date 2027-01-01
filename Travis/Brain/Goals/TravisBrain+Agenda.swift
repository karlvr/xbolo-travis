import Foundation

/// One thing on the agenda of the brain: a pillbox to pick up, to finish or
/// to repair, with what it is worth and what it costs to get there.
struct AgendaEntry {
    /// What the tank does for the entry.
    enum Kind: String {
        /// Drive over a dead pillbox to take it.
        case pickUp = "pick up"
        /// Shoot a weak pillbox of another player, or a neutral one, to 0.
        case finish = "finish"
        /// Drive near a damaged friendly pillbox so that the builder repairs it.
        case repair = "repair"
    }

    let kind: Kind
    /// The number of the pillbox.
    let pill: Int
    /// What the entry is worth, in tiles of driving.
    let value: Float
    /// The drive to the pillbox, in tiles.
    let cost: Float

    /// The value less the cost.
    var score: Float { value - cost }
}

/// The starts of agenda entries for one pillbox, so that the brain stops an
/// entry that starts again and again without progress.
struct AgendaStarts {
    /// The tick of the first start in the current run of starts.
    var firstTick: Int
    /// The armour of the pillbox at that start.
    var armour: Int
    /// The starts in the run.
    var count: Int
}

/// The recent work on the entries of the agenda, by pillbox number.
struct AgendaMemory {
    /// The recent starts of agenda entries, by pillbox number.
    var starts: [Int: AgendaStarts] = [:]
    /// The pillboxes that the agenda skips for a while, by number.
    var paused = Cooldowns<Int>()
}

extension TravisBrain {
    /// The value of a dead pillbox, in tiles of driving.
    var agendaDeadValue: Float { 100 }
    /// The value of a pillbox of 0 armour that the tank must finish, in tiles.
    /// A pillbox with more armour is worth less, down to 0 at `agendaWeakArmour`.
    var agendaFinishValue: Float { 80 }
    /// The armour at or below which a live pillbox is on the agenda.
    var agendaWeakArmour: Int { 8 }
    /// The extra value of a weak pillbox for each dead pillbox in its range:
    /// a take gives both.
    var agendaCoverValue: Float { 60 }
    /// The value of a repair of a friendly pillbox, in tiles, and the extra
    /// value when an enemy tank is near it.
    var agendaRepairValue: Float { 50 }
    var agendaThreatValue: Float { 40 }
    /// The armour at or below which a friendly pillbox is on the agenda.
    var agendaRepairArmour: Int { 7 }
    /// The shells beyond the armour of a weak pillbox that the tank needs to
    /// finish it.
    var agendaShellMargin: Int { 4 }
    /// The most armour that the tank needs to start on a weak pillbox. It
    /// covers two hits more than the armour at which the tank stops firing.
    var agendaMinArmour: Int { 30 }
    /// The starts of an entry within `agendaStartWindow` steps, without a
    /// change of the armour of its pillbox, after which the brain pauses it.
    var agendaMaxStarts: Int { 4 }
    var agendaStartWindow: Int { 3000 }

    /// Returns true when `pill` is hostile and alive, with `agendaWeakArmour`
    /// armour or less.
    func isWeak(_ pill: PillInfo) -> Bool {
        return pill.ownership == .hostile && pill.armorLevel > 0 && pill.armorLevel <= agendaWeakArmour
    }

    /// Returns the entries of the agenda that the tank can act on now, best
    /// first, and the numbers of the weak pillboxes for which the tank has too
    /// few shells or too little armour. An entry needs a reachable pillbox and
    /// the stocks for it.
    func agendaEntries() -> (entries: [AgendaEntry], needsStocks: [Int]) {
        let dead = world.pills.filter { $0.armorLevel == 0 }
        var entries: [AgendaEntry] = []
        var needsStocks: [Int] = []
        for pill in world.pills {
            guard !isUnreachable(pill.pos), !world.liesInDeepWater(pill.pos),
                  !pillMemory.paused.isPaused(pill.pos, at: tickCount),
                  !agendaMemory.paused.isPaused(pill.number, at: tickCount) else { continue }
            let cost = pill.pos.floatDistance(to: tankTile)
            if pill.armorLevel == 0 {
                // Another tank that is nearer will likely take it first.
                let nearer = world.enemyTanks.contains { distance($0.position, pill.pos.vec2f) < cost }
                guard canPickUp(pill, from: tankTile) else { continue }
                entries.append(AgendaEntry(kind: .pickUp, pill: pill.number,
                                           value: agendaDeadValue * (nearer && !steals(at: cost) ? 0.5 : 1), cost: cost))
            } else if isWeak(pill) {
                guard Int(stocks.shells) >= pill.armorLevel + agendaShellMargin,
                      Int(stocks.armour) >= armourToAttack(pill, walls: expectedWalls(for: pill)) else {
                    needsStocks.append(pill.number)
                    continue
                }
                let covered = dead.filter { $0.number != pill.number && $0.pos.floatDistance(to: pill.pos) <= WorldModel.pillRange }
                let weakness = 1 - Float(pill.armorLevel) / Float(agendaWeakArmour + 1)
                let value = agendaFinishValue * weakness + agendaCoverValue * Float(covered.count) - repairCost(of: pill)
                    + (isBuilderless(pill.owner) ? builderlessFinishValue : 0)
                entries.append(AgendaEntry(kind: .finish, pill: pill.number, value: value, cost: cost))
            } else if pill.ownership == .friendly, pill.armorLevel > 0, pill.armorLevel <= agendaRepairArmour,
                      (try? checkRepairTrip(to: pill, isStart: true)) != nil {
                let threatened = world.enemyTanks.contains { distance($0.position, pill.pos.vec2f) <= 15 }
                let value = agendaRepairValue + (threatened ? agendaThreatValue : 0)
                entries.append(AgendaEntry(kind: .repair, pill: pill.number, value: value, cost: cost))
            }
        }
        return (entries.filter { $0.score > 0 }.sorted { $0.score > $1.score }, needsStocks)
    }

    /// Starts an attack that finishes the weak pillbox `pill`. A tank with less
    /// armour than it needs without walls plans walls, and a tank with less
    /// than `agendaMinArmour` stays until the pillbox is dead: it has the
    /// armour for that, and not for a second sortie.
    private func startFinish(of pill: PillInfo) {
        let armour = Int(stocks.armour)
        let countsOnWalls = armour < armourToAttack(pill, walls: 0)
        startPillAttack(pill, wantsWalls: countsOnWalls)
        if armour < agendaMinArmour, var attack = state.pillAttack {
            NSLog("[Brain] Finishing pillbox %d (armour %d) with %d armour, %d walls expected", pill.number,
                  pill.armorLevel, armour, expectedWalls(for: pill))
            attack.finishing = true
            attack.countsOnWalls = countsOnWalls
            state = .attackingPill(attack)
        }
    }

    /// Returns true when the tank races an enemy tank for a dead pillbox
    /// `tiles` away: it is near enough to steal it.
    func steals(at tiles: Float) -> Bool {
        Parameters.goals.enemyClaimTiles > 0 && tiles <= deadPillReach
    }

    /// Starts the best entry of the agenda, when the agenda is on
    /// (`Parameters.goals.agenda`): dead, weak and damaged pillboxes.
    func startAgendaGoal(_ scan: GoalScan) throws(GoalSkip) {
        guard Parameters.goals.agenda else { throw .off }
        // A carried pillbox goes to a home base without cover before the next
        // attack: a death would drop it. So do more pillboxes than the tank
        // keeps as cover, to any base.
        let delivers = pillDelivery().map { $0.purpose == .home || carriesSparePills } ?? false
        let savesPills = canSaveCarriedPills()
        let agenda = agendaEntries()
        for entry in agenda.entries {
            if delivers, entry.kind == .finish { continue }
            guard let pill = world.pill(number: entry.pill) else { continue }
            if entry.kind == .finish, savesPills, !isSafeTake(pill) { continue }
            guard noteAgendaStart(of: pill) else { continue }
            NSLog("[Brain] Agenda: %@ pillbox %d (armour %d), value %.0f, %.0f tiles away",
                  entry.kind.rawValue, pill.number, pill.armorLevel, entry.value, entry.cost)
            noteRule("agenda")
            switch entry.kind {
            case .pickUp:
                startPillAttack(pill)
            case .finish:
                startFinish(of: pill)
            case .repair:
                startRepairTrip(to: pill)
            }
            return
        }
        if delivers, agenda.entries.contains(where: { $0.kind == .finish }) {
            throw GoalSkip("a carried pillbox goes to a base first")
        }
        guard agenda.needsStocks.isEmpty else {
            let pills = agenda.needsStocks.map(String.init).joined(separator: ", ")
            throw GoalSkip("too few shells or too little armour to finish pillbox \(pills)")
        }
        throw GoalSkip("no dead, weak or damaged pillbox to go to")
    }

    /// Counts a start of an agenda entry for `pill`. Returns false, and pauses
    /// the entries of the pillbox for a minute, when they started too often
    /// without a change of its armour.
    private func noteAgendaStart(of pill: PillInfo) -> Bool {
        if var run = agendaMemory.starts[pill.number], tickCount - run.firstTick <= agendaStartWindow,
           run.armour == pill.armorLevel {
            run.count += 1
            agendaMemory.starts[pill.number] = run
            if run.count > agendaMaxStarts {
                NSLog("[Brain] Agenda: pausing pillbox %d, %d starts without progress", pill.number, run.count - 1)
                agendaMemory.paused.pause(pill.number, for: agendaStartWindow, at: tickCount)
                agendaMemory.starts[pill.number] = nil
                return false
            }
        } else {
            agendaMemory.starts[pill.number] = AgendaStarts(firstTick: tickCount, armour: pill.armorLevel, count: 1)
        }
        return true
    }
}
