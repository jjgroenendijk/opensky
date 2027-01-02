// The shell of the crime domain: owns the bounty reporter, ownership, guard
// response, and the crime and faction state. It is the
// reporter's `CrimeWorld`. The rules live in `CrimeCore`, `CrimeRuntime`, and
// `GuardResponseState`. See docs/opensky/core/coordinators.md and docs/skyrim/crime/bounty.md.

public import OpenSkyConditions
public import OpenSkyCrimeInterface
import OpenSkyFactionsInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// The load order's crime data. `locations` is nil when the provider carries
/// no LCTN index; then no place has a crime faction.
public struct CrimeSessionData {
    public let runtime: CrimeRuntime
    public let locations: LocationStore?
    public let pluginName: String
    public let texts: CrimeTexts
    /// Where an encounter zone's owner is read. Nil leaves out the zone step of ownership.
    public let encounterZones: EncounterZoneStore?
    /// Where a faction's shared crime list (`CRGR`) is read. Nil: no faction shares.
    public let formLists: FormListStore?
    /// Where a `RELA` rank with the player is read. Nil: only scripts make friends.
    public let relationships: RelationshipStore?

    public init(
        runtime: CrimeRuntime,
        locations: LocationStore?,
        pluginName: String,
        texts: CrimeTexts = .vanilla,
        encounterZones: EncounterZoneStore? = nil,
        formLists: FormListStore? = nil,
        relationships: RelationshipStore? = nil
    ) {
        self.runtime = runtime
        self.locations = locations
        self.pluginName = pluginName
        self.texts = texts
        self.encounterZones = encounterZones
        self.formLists = formLists
        self.relationships = relationships
    }
}

/// Owns the crime runtimes and reads the world through `CrimeSessionWorld`.
/// Without a FACT index the reporter stays nil, and every take is honest.
@MainActor
public final class CrimeCoordinator {
    public private(set) var reporter: CrimeReporter?

    /// The owner a script set on a reference with `SetActorOwner` or `SetFactionOwner`.
    /// `.some(nil)` means a script cleared the owner; nil means no script set one.
    public var scriptedOwner: ((ReferenceKey) -> ReferenceOwner??)? {
        get { owners.scriptedOwner }
        set {
            owners.scriptedOwner = newValue
            conditionRevision &+= 1
        }
    }

    /// Whether the owner opened the interior cell `key` or a script made it public.
    public var scriptedCellOpened: ((ReferenceKey) -> Bool)? {
        get { owners.scriptedCellOpened }
        set { owners.scriptedCellOpened = newValue }
    }

    /// The lock list of the player's cell is active. The pursuit sets it every step.
    public var isLockListActive = false
    /// Rises whenever a script sets or clears an owner, so the crime seam is rebuilt.
    public var scriptedOwnerRevision: (() -> UInt64)?
    /// The reporter's world: who owns what, and which faction polices where.
    let owners: CrimeOwnershipWorld
    let pluginName: String?

    /// Actors the player struck first. A later death counts as murder. Session
    /// state: a reloaded save restarts every fight.
    var assaultedActors: Set<ReferenceKey> = [] {
        didSet { conditionRevision &+= 1 }
    }

    /// The victims an object struck last, such as a trap: their death has no killer
    /// (docs/skyrim/physics/traps.md#the-cause-of-a-trap).
    var struckWithoutKiller: Set<ReferenceKey> = []

    /// The player's assault charge on each victim, and how many blows landed since.
    var assaultBlows: [ReferenceKey: AssaultBlows] = [:]

    /// The victims whose assault raised the "Assaults" stat.
    var countedAssaults: Set<ReferenceKey> = []

    /// Each murder's outcome, so a death reports once and `KILL` can read it.
    var murders: [ReferenceKey: CrimeOutcome] = [:] {
        didSet { conditionRevision &+= 1 }
    }

    /// Takes `ARRT` and `JAIL`, and is passed on to the reporter.
    public weak let storyEvents: (any StoryEventReporting)?

    /// So a new cell starts a new warning watch.
    var lastPlayerCell: CellSceneLocation?
    /// The warning and grace period of the current stay.
    public internal(set) var trespassWatch = TrespassWatch()
    /// The trespass lines each owner of the player's cell spoke in the current stay.
    var ownerWarnings: [ReferenceKey: Int] = [:] {
        didSet { conditionRevision &+= 1 }
    }

    /// Seen crimes whose window is still open. Session state, as `assaultedActors` is.
    public internal(set) var pendingReports: [PendingCrimeReport] = []
    /// The player's seen crimes that nobody paid for yet. Session state too.
    var heldCrimes: [HeldCrime] = []
    /// `SendPlayerToJail(abRemoveInventory = false)`: the next stay takes nothing.
    var keepsBelongings = false
    /// Whether the next stay is a real jail, which hides the player's quest items.
    var hidesQuestItems = true
    /// The player's stay in jail, from the cell door to release or escape.
    public internal(set) var jailStay: JailStay?
    /// Followers waiting at the jail door. Session state: a reloaded save lets them follow.
    public internal(set) var jailFollowers: [ReferenceKey] = []
    /// Blows between actors other than the player: who struck whom first.
    var actorFirstStrikes: Set<ActorStrike> = []
    /// The alarms seen crimes raised, and who fights whom because of them.
    public internal(set) var alarm = CrimeAlarmState() {
        didSet { conditionRevision &+= 1 }
    }

    public internal(set) var lastAlarm = AlarmNote.idle
    /// The player stands in a cell whose owner they may not use.
    public internal(set) var isPlayerTrespassing = false {
        didSet { conditionRevision &+= 1 }
    }

    /// Days served in the last jail sentence, for `GetDaysInJail`.
    var lastSentenceDays = 0 {
        didSet { conditionRevision &+= 1 }
    }

    var guards = GuardResponseState() {
        didSet { conditionRevision &+= 1 }
    }

    /// Seconds of play since the session began. It stops while the game is paused.
    var playSeconds: Double = 0
    /// The player's latest reported assault or murder, which guards take up at a surrender.
    var lastViolentCrime: ReportedViolence?
    /// The player left jail before the sentence was over, so nobody lets it yield.
    public internal(set) var hasEscapedJail = false
    /// The mark `StopCombatAlarm` leaves on the player: whoever knows its crimes drops them.
    var isBeingArrested = false

    /// Rises on every change of the in-memory state the crime condition seam reads.
    private(set) var conditionRevision: UInt64 = 0
    let conditionCache = CrimeConditionCache()
    /// Where each pursuing guard was last sent.
    var pursuitTargets: [ReferenceKey: SIMD3<Float>] = [:] {
        didSet { conditionRevision &+= 1 }
    }

    /// A guard walks toward the player or holds the arrest talk. Fast travel
    /// refuses with `sNoFastTravelAlarm` meanwhile.
    public var isPlayerPursued: Bool {
        !pursuitTargets.isEmpty || guards.active != nil
    }

    public func isPursuing(_ actor: ReferenceKey) -> Bool {
        pursuitTargets[actor] != nil
    }

    public func chasedCriminal(by actor: ReferenceKey) -> ReferenceKey? {
        guard pursuitTargets[actor] == nil else { return .player }
        return alarm.witnesses[actor]
            .flatMap { $0.role == .pursue ? alarm.criminal(of: $0) : nil }
    }

    public internal(set) var lastCrime = CrimeNote.idle
    /// The crime names the bounty readout uses.
    public let crimeTexts: CrimeTexts
    public internal(set) var lastGuard = GuardNote.idle
    let factionPanel: CrimeFactionPanel

    let world: any CrimeSessionWorld
    /// What crime asked of the app. The guard step returns and empties it.
    var pendingCommands: [CrimeCommand] = []

    /// Without `data` the reporter stays nil. `witnesses` decides which crimes
    /// someone saw.
    public init(
        world: any CrimeSessionWorld,
        data: CrimeSessionData?,
        witnesses: (any CrimeWitnessSource)?,
        storyEvents: (any StoryEventReporting)?
    ) {
        self.world = world
        factionPanel = CrimeFactionPanel(world: world)
        self.storyEvents = storyEvents
        crimeTexts = data?.texts ?? .vanilla
        pluginName = data?.pluginName
        owners = CrimeOwnershipWorld(world: world, data: data)
        factionPanel.host = self
        guard let data else { return }
        var runtime = data.runtime
        runtime.placedBase = { [weak owners] in owners?.actorBaseKey(of: $0) }
        owners.runtime = runtime
        runtime.onPlayerBountyChange = { [weak self] faction, old, new in
            self?.countBountyChange(of: faction, from: old, to: new)
        }
        let reporter = CrimeReporter(runtime: runtime, world: owners)
        reporter.storyEvents = storyEvents
        reporter.defersPlayerCrimeGold = true
        if let witnesses {
            reporter.witnesses = witnesses
        }
        reporter.onPlayerBounty = { [weak self] faction, gold in
            self?.showBountyNotice(gold: gold, added: true, faction: faction)
        }
        reporter.onCrimeCharged = { [weak self] event, outcome, witnesses in
            self?.track(event, outcome: outcome, witnesses: witnesses)
        }
        reporter.onCrimeRecorded = { [weak self] event, outcome in
            self?.recorded(event, outcome: outcome)
        }
        reporter.onPrisonerPickpocket = { [weak self] in
            self?.escapeByPickpocket() ?? false
        }
        reporter.onPickpocketLetGo = { [weak self] target in
            self?.pendingCommands.append(.sayTopic("PICN", by: target))
        }
        self.reporter = reporter
    }

    /// Returns and empties what crime asked of the app. A command raised outside
    /// the guard step, such as by a hit report, also leaves with the next one.
    public func takeCommands() -> [CrimeCommand] {
        defer { pendingCommands = [] }
        return pendingCommands
    }

    // MARK: - Reading

    func crimeGold(of faction: ReferenceKey) -> Int32 {
        reporter?.runtime.crimeGold(of: faction) ?? 0
    }

    public func isOwnerOrFriend(_ key: ReferenceKey, ofInterior cell: FormID) -> Bool {
        guard let owner = owners.cellOwner(at: .interior(cell)) else { return false }
        return owners.mayEnter(key, ownedBy: owner)
    }

    public func isPublicOrOwned(cellOf key: ReferenceKey) -> Bool {
        let cell = owners.crimeCell(of: key)
        return world.isPublicArea(cell) || owners.cellOwner(at: cell) != nil
    }

    public func ownedCell(of key: ReferenceKey) -> CellSceneLocation? {
        guard
            let cell = owners.crimeCell(of: key), let owner = owners.cellOwner(at: cell),
            owners.crimeActor(key).mayUse(owner)
        else { return nil }
        return cell
    }

    public func owns(_ actor: ReferenceKey, _ reference: ReferenceKey) -> Bool {
        guard
            let owner = owners.ownOwner(of: reference).flatMap({ owners.crimeOwner(of: $0) })
        else { return false }
        return owners.crimeActor(actor).mayUse(owner)
    }

    public func ownershipVerdict(on reference: ReferenceKey) -> OwnershipVerdict {
        reporter?.verdict(on: reference) ?? .unowned
    }

    public func theftBounty(of item: FormID, from reference: ReferenceKey) -> Int32 {
        reporter?.theftBounty(of: item, count: 1, from: reference) ?? 0
    }

    func factionName(_ faction: ReferenceKey) -> String {
        TrespassAndNames(owner: self).factionName(faction)
    }

    // MARK: - Hooks

    /// The player's first blow against an actor that was not already hostile.
    /// Self-defense is no crime (<https://en.uesp.net/wiki/Skyrim:Crime>).
    public func reportAssault(
        on target: ReferenceKey,
        wasHostile: Bool,
        aggressor: ReferenceKey = .player
    ) {
        struckWithoutKiller.remove(target)
        guard aggressor == .player else {
            reportActorAssault(on: target, by: aggressor)
            return
        }
        if assaultedActors.contains(target) {
            assaultBlows[target]?.blows += 1
            return
        }
        guard target != .player, !wasHostile, let reporter else { return }
        assaultedActors.insert(target)
        sayVictimLine(target)
        let outcome = reporter.reportAssault(on: target)
        assaultBlows[target] = AssaultBlows(outcome: outcome)
        TrespassAndNames(owner: self).note(outcome, as: "Assault")
    }

    public func noteStrikeWithoutKiller(on victim: ReferenceKey) {
        struckWithoutKiller.insert(victim)
    }

    /// A death is murder when the player struck the victim first, or a teammate that
    /// struck first killed it: the player answers for both. A one-hit kill is murder
    /// only (docs/skyrim/crime/bounty.md), so its assault is taken back. A commanded actor
    /// has no crime faction, so its death is no murder.
    public func reportMurder(of victim: ReferenceKey, by killer: ReferenceKey? = nil) {
        guard
            victim != .player, killer != nil || !struckWithoutKiller.contains(victim),
            assaultedActors.contains(victim) || isTeammateMurder(of: victim, by: killer),
            murders[victim] == nil, world.commander(of: victim) == nil,
            let reporter
        else { return }
        if let assault = assaultBlows.removeValue(forKey: victim), assault.blows == 1 {
            withdraw(assault.outcome, against: victim)
        }
        let outcome = reporter.reportMurder(of: victim)
        murders[victim] = outcome
        TrespassAndNames(owner: self).note(outcome, as: "Murder")
    }

    private func isTeammateMurder(of victim: ReferenceKey, by killer: ReferenceKey?) -> Bool {
        guard let killer, world.isPlayerTeammate(killer) else { return false }
        return actorFirstStrikes.contains(ActorStrike(aggressor: killer, target: victim))
    }

    /// The `KILL` crime status: murder when the player or a teammate struck first,
    /// reported when the murder cost gold.
    public func killStatus(of victim: ReferenceKey, by killer: ReferenceKey?) -> StoryKillStatus {
        let isPlayerMurder = killer == .player && assaultedActors.contains(victim)
        guard
            world.commander(of: victim) == nil,
            isPlayerMurder || isTeammateMurder(of: victim, by: killer)
        else {
            return .notMurder
        }
        return (murders[victim]?.gold ?? 0) > 0 ? .reportedMurder : .murder
    }

    /// Warned to leave a trespassed cell, with the grace period still running.
    public var isPlayerWarnedToLeave: Bool {
        isPlayerTrespassing && trespassWatch.sinceWarning != nil && !trespassWatch.isCharged
    }

    /// Runs every tick with the real seconds since the last. The state is checked every
    /// tick, as the game does, so an owner opening the shop ends it at once. A seen
    /// trespasser is warned and, after the grace period, charged (`TrespassWatch`).
    public func advanceTrespass(by seconds: Double = 0) {
        TrespassAndNames(owner: self).advanceTrespass(by: seconds)
    }

    /// An owned cell the owner has not opened and the player may not be in.
    func isTrespass(at location: CellSceneLocation?) -> Bool {
        guard
            !world.isPublicArea(location), !owners.isCellOpened(at: location),
            let owner = owners.cellOwner(at: location)
        else { return false }
        return !owners.mayEnter(.player, ownedBy: owner)
    }

    public func reportTrespass(in location: CellSceneLocation?) {
        guard
            let reporter, let owner = owners.cellOwner(at: location),
            !owners.mayEnter(.player, ownedBy: owner) else { return }
        TrespassAndNames(owner: self).note(
            reporter.reportTrespass(in: location, owner: owner),
            as: "Trespass"
        )
    }

    /// A seen pick of a lock the player may not open. UESP "Skyrim:Crime" prices it
    /// like trespass, 5 gold.
    @discardableResult
    public func reportLockpicking(of lock: ReferenceKey) -> Int32 {
        guard let reporter else { return 0 }
        let verdict = reporter.verdict(on: lock)
        guard verdict.isTheft, let owner = verdict.owner else { return 0 }
        let outcome = reporter.reportTrespass(
            in: crimeCell(of: lock), owner: owner, picksLock: true
        )
        TrespassAndNames(owner: self).note(outcome, as: "Lockpicking")
        return outcome.gold
    }

    func showBountyNotice(gold: Int32, added: Bool, faction: ReferenceKey) {
        guard gold > 0 else { return }
        let name = reporter?.runtime.factions.faction(key: faction)?.gameName ?? ""
        pendingCommands.append(.showNotice(
            crimeTexts.bountyNotice(gold: gold, added: added, faction: name)
        ))
    }
}

extension CrimeCoordinator {
    public func crimeOwner(of key: ReferenceKey) -> ReferenceOwner? {
        owners.crimeOwner(of: key)
    }

    public func crimeFaction(in cell: CellSceneLocation?) -> ReferenceKey? {
        owners.crimeFaction(in: cell)
    }

    func crimeCell(of key: ReferenceKey) -> CellSceneLocation? {
        owners.crimeCell(of: key)
    }

    public func crimeActor(_ key: ReferenceKey) -> CrimeActor {
        owners.crimeActor(key)
    }
}

extension CrimeCoordinator {
    /// Steps trespass and names factions.
    struct TrespassAndNames {
        let owner: CrimeCoordinator

        func factionName(_ faction: ReferenceKey) -> String {
            CrimeCore.factionName(faction, in: owner.reporter?.runtime.factions)
        }

        func advanceTrespass(by seconds: Double = 0) {
            let crimeTexts = owner.crimeTexts
            let storyEvents = owner.storyEvents
            let world = owner.world
            let location = world.currentCellLocation
            let trespassing = owner.isTrespass(at: location)
            let entered = owner.lastPlayerCell != location
            if entered || (trespassing && !owner.isPlayerTrespassing) {
                owner.lastPlayerCell = location
                owner.trespassWatch.enterNewCell()
                owner.ownerWarnings = [:]
                if trespassing {
                    storyEvents?.reportStoryEvent(.trespass(
                        witness: nil,
                        location: nil,
                        crimeGold: 0
                    ))
                }
            }
            if trespassing != owner.isPlayerTrespassing {
                owner.isPlayerTrespassing = trespassing
            }
            guard owner.isPlayerTrespassing, let reporter = owner.reporter else { return }
            let step = owner.trespassWatch.advance(
                seconds: seconds,
                seen: reporter.witnesses.isWitnessed(.player),
                offLimits: world.isOffLimits(location),
                settings: reporter.runtime.settings
            )
            if let remaining = step.warning {
                owner.lastCrime = .trespassWarning(secondsLeft: Int(remaining.rounded(.up)))
                owner.pendingCommands.append(.showNotice(crimeTexts.trespassWarning))
                if let witness = reporter.witnesses.witnesses(of: .player).first {
                    owner.pendingCommands.append(.sayTopic("TRES", by: witness))
                    countOwnerWarning(by: witness, in: location)
                }
            } else if step.charges {
                owner.reportTrespass(in: location)
            }
        }

        /// A home owner's trespass package counts the lines it spoke.
        private func countOwnerWarning(
            by witness: ReferenceKey, in location: CellSceneLocation?
        ) {
            guard
                let cellOwner = owner.owners.cellOwner(at: location),
                owner.owners.mayEnter(witness, ownedBy: cellOwner)
            else { return }
            owner.ownerWarnings[witness, default: 0] += 1
        }

        func note(_ outcome: CrimeOutcome, as label: String) {
            owner.lastCrime = .recorded(
                outcome,
                label: label,
                faction: outcome.faction.map(owner.factionName)
            )
        }
    }
}
