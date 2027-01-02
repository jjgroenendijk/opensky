// The 30-second window of a seen crime: until it closes, killing every witness erases the
// crime and takes the gold back. When it closes, the crime is final and sends `ADCR`. The
// clock is real time and stops while the game is paused. See docs/skyrim/crime/reports.md.

public import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyFactionsInterface
public import OpenSkyFormatsESM
import OpenSkyGameData
import simd

/// The assault charged for the player's first blow on a victim, and the blows since.
struct AssaultBlows: Equatable {
    /// A witness that turns on the player later can still put gold on it.
    var outcome: CrimeOutcome
    var blows = 1
    /// The faction the first such witness put on the crime.
    var laterFaction: ReferenceKey?
}

/// One charged crime whose witnesses can still be killed to erase it.
nonisolated public struct PendingCrimeReport: Equatable, Sendable {
    public internal(set) var faction: ReferenceKey
    public let gold: Int32
    public let violent: Bool
    public let witnesses: [ReferenceKey]
    /// What the `ADCR` event carries once the crime is final.
    public let victim: ReferenceKey?
    public let crime: StoryCrimeType
    /// Real seconds since the crime, counted only while the game runs.
    public internal(set) var age: Double = 0

    /// A crime is not checked until it is this old.
    static let firstCheck: Double = 1
    /// After this many seconds the crime is final.
    static let window: Double = 30

    var held: HeldCrime {
        HeldCrime(faction: faction, gold: gold, victim: victim)
    }
}

extension CrimeCoordinator {
    /// A seen crime by the player that cost gold. It stays open for the window.
    func track(_ event: CrimeEvent, outcome: CrimeOutcome, witnesses: [ReferenceKey]) {
        ReportSteps(owner: self).track(event, outcome: outcome, witnesses: witnesses)
    }

    /// What every recorded crime changes besides the bounty: the stats, a caught
    /// pickpocket's line, and the theft mark of a theft no witness charged.
    func recorded(_ event: CrimeEvent, outcome: CrimeOutcome) {
        ReportSteps(owner: self).recorded(event, outcome: outcome)
    }

    /// One tick of `seconds` real time: erases each open crime whose witnesses all
    /// died inside the window, and makes each crime past the window final.
    public func advanceReports(by seconds: Double = 0) {
        ReportSteps(owner: self).advanceReports(by: seconds)
    }

    public func reportVampireFeed(on victim: ReferenceKey) {
        let sparing = reporter?.runtime.factions.vampireFeedNoCrimeFaction
        guard sparing.map({ crimeActor(victim).memberships.isMember(of: $0) }) != true
        else { return }
        alarm.alert(victim, owesGold: false)
        refreshGuardHostility()
    }

    /// `witness` fights and searches for the player because of a blow on `victim`. It charges
    /// its own crime faction's assault value, when the crime has no gold yet.
    /// See docs/skyrim/crime/violent-crimes.md#the-later-charge-of-a-witness.
    public func chargeLaterAssault(on victim: ReferenceKey, by witness: ReferenceKey) {
        guard
            let reporter, let assault = assaultBlows[victim], assault.outcome.gold == 0,
            let own = owners.crimeParty(witness, for: .assault).crimeFaction
        else { return }
        let faction = assault.laterFaction ?? own
        let gold = CrimeGoldTable(prices: reporter.runtime.prices(of: faction)).bounty(
            for: CrimeEvent(kind: .assault, perpetrator: .player, victim: victim)
        )
        assaultBlows[victim]?.laterFaction = faction
        assaultBlows[victim]?.outcome = CrimeOutcome(
            gold: gold, faction: faction, recorded: true, refusal: nil
        )
        reporter.modifyCrimeGold(by: gold, violent: true, of: faction)
        showBountyNotice(gold: gold, added: true, faction: faction)
        guards.markEnemy(faction, now: world.gameSeconds ?? 0)
        pendingCommands.append(.setPlayerEnemy(true, of: faction))
        isBeingArrested = false
        refreshGuardHostility()
    }

    /// Takes back an assault charge: its gold, its open report, and its count.
    func withdraw(_ assault: CrimeOutcome, against victim: ReferenceKey) {
        if countedAssaults.remove(victim) != nil {
            pendingCommands.append(.incrementStat("Assaults", by: -1))
        }
        guard let faction = assault.faction, assault.gold > 0, let reporter else { return }
        reporter.modifyCrimeGold(by: -assault.gold, violent: true, of: faction)
        if let open = pendingReports.firstIndex(where: {
            $0.faction == faction && $0.gold == assault.gold && $0.violent
        }) {
            let report = pendingReports.remove(at: open)
            dropHeldCrime(report.held)
        } else if let held = heldCrimes.first(where: {
            $0.faction == faction && $0.gold == assault.gold
        }) {
            dropHeldCrime(held)
        }
    }

    /// The crime faction `key` polices as a guard, or nil.
    func policedFaction(of key: ReferenceKey) -> ReferenceKey? {
        ReportSteps(owner: self).policedFaction(of: key)
    }
}

extension CrimeSessionWorld {
    /// The crime faction `key` polices as a guard, or nil.
    func policedFaction(of key: ReferenceKey, guardFaction: ReferenceKey?) -> ReferenceKey? {
        guard let guardFaction, let profile = socialProfile(of: key) else { return nil }
        return GuardRecognition.policedFaction(of: profile, guardFaction: guardFaction)
    }
}

extension CrimeCoordinator {
    /// The journal's crime stats (<https://ck.uesp.net/wiki/QueryStat_-_Game>). The
    /// container menu counts pickpockets itself.
    func count(_ event: CrimeEvent) {
        ReportSteps(owner: self).count(event)
    }
}

/// One seen crime of the player that its faction still holds against them.
nonisolated struct HeldCrime: Equatable, Sendable {
    var faction: ReferenceKey
    let gold: Int32
    let victim: ReferenceKey?
}

extension CrimeCoordinator {
    /// A crime that was withdrawn, taken back, or lost with its witnesses.
    func dropHeldCrime(_ crime: HeldCrime) {
        if let index = heldCrimes.firstIndex(of: crime) {
            heldCrimes.remove(at: index)
        }
    }

    /// Drops the crimes against `victim`. A faction that holds no other crime stops counting
    /// the player as an enemy; its bounty stays.
    func dropHeldCrimes(against victim: ReferenceKey) {
        let factions = Set(heldCrimes.filter { $0.victim == victim }.map(\.faction))
        heldCrimes.removeAll { $0.victim == victim }
        for faction in factions where !heldCrimes.contains(where: { $0.faction == faction }) {
            guards.forgive(faction)
            pendingCommands.append(.setPlayerEnemy(false, of: faction))
        }
        if !factions.isEmpty {
            refreshGuardHostility()
        }
    }
}

extension CrimeCoordinator {
    /// Tracks reported crimes until they settle.
    struct ReportSteps {
        let owner: CrimeCoordinator

        func track(_ event: CrimeEvent, outcome: CrimeOutcome, witnesses: [ReferenceKey]) {
            guard
                outcome.gold > 0, let faction = outcome.faction,
                !witnesses.isEmpty else { return }
            if event.perpetrator == .player {
                if event.kind == .assault || event.kind == .murder {
                    owner.startSeeking(for: faction)
                }
                owner.isBeingArrested = false
                owner.heldCrimes.append(
                    HeldCrime(faction: faction, gold: outcome.gold, victim: event.victim)
                )
                owner.pendingReports.append(PendingCrimeReport(
                    faction: faction, gold: outcome.gold, violent: event.kind.isViolent,
                    witnesses: witnesses, victim: event.victim, crime: event.kind.storyCrimeType
                ))
            }
            owner.raiseAlarm(event, faction: faction, gold: outcome.gold, direct: witnesses)
            // After the alarm, so this theft's own witnesses decide without its mark.
            if event.kind == .theft, event.perpetrator == .player, event.victim != nil {
                owner.noteTheftMark()
            }
        }

        func recorded(_ event: CrimeEvent, outcome: CrimeOutcome) {
            owner.count(event)
            owner.sayWitnessLines(about: event)
            owner.reactToPickpocket(event, outcome: outcome)
            if
                event.kind == .theft, event.perpetrator == .player, event.victim != nil,
                outcome.gold <= 0
            {
                owner.noteTheftMark()
            }
        }

        func advanceReports(by seconds: Double = 0) {
            let storyEvents = owner.storyEvents
            let world = owner.world
            owner.playSeconds += max(0, seconds)
            owner.advanceAlarms(by: seconds)
            guard !owner.pendingReports.isEmpty, let reporter = owner.reporter else { return }
            owner.pendingReports = owner.pendingReports.compactMap { report in
                var report = report
                report.age += max(0, seconds)
                guard report.age > PendingCrimeReport.firstCheck else { return report }
                if
                    report.age < PendingCrimeReport.window,
                    report.witnesses.allSatisfy({ world.isDead($0) })
                {
                    erase(report, reporter: reporter)
                    return nil
                }
                guard report.age >= PendingCrimeReport.window else { return report }
                storyEvents?.reportStoryEvent(.crimeGold(
                    (.player, report.victim), crimeFaction: report.faction, gold: report.gold,
                    crime: report.crime
                ))
                owner.lastCrime = .reportFinal(
                    gold: report.gold,
                    faction: owner.factionName(report.faction)
                )
                return nil
            }
        }

        func erase(_ report: PendingCrimeReport, reporter: CrimeReporter) {
            owner.dropHeldCrime(report.held)
            let crimeTexts = owner.crimeTexts
            let removed = min(
                report.gold,
                reporter.runtime.crimeGold(of: report.faction, violent: report.violent)
            )
            reporter.modifyCrimeGold(by: -removed, violent: report.violent, of: report.faction)
            owner.lastCrime = .reportLost(gold: removed, faction: owner.factionName(report.faction))
            owner.pendingCommands.append(.showNotice(crimeTexts.witnessKilled))
            owner.showBountyNotice(gold: removed, added: false, faction: report.faction)
        }

        func policedFaction(of key: ReferenceKey) -> ReferenceKey? {
            let world = owner.world
            return world.policedFaction(
                of: key,
                guardFaction: owner.reporter?.runtime.factions.guardFactionKey
            )
        }

        func count(_ event: CrimeEvent) {
            guard event.perpetrator == .player else { return }
            switch event.kind {
            case .theft where event.stolenCount > 0:
                if event.isHorseTheft {
                    owner.pendingCommands.append(.incrementStat("Horses Stolen", by: 1))
                } else if !event.isScripted {
                    owner.pendingCommands.append(
                        .incrementStat("Items Stolen", by: event.stolenCount)
                    )
                }
                let faction = event.witnessed ? event.crimeFaction : event.placeFaction
                if let faction, event.stolenValue > 0 {
                    owner.pendingCommands.append(.stoleFromFaction(
                        faction, value: event.stolenValue, witnessed: event.witnessed
                    ))
                }
            case .assault where event.witnessed:
                owner.pendingCommands.append(.incrementStat("Assaults", by: 1))
                if let victim = event.victim {
                    owner.countedAssaults.insert(victim)
                }
            case .murder: owner.pendingCommands.append(.incrementStat("Murders", by: 1))
            case .trespass where !event.isScripted:
                owner.pendingCommands.append(.incrementStat("Trespasses", by: 1))
            default: break
            }
        }
    }
}
