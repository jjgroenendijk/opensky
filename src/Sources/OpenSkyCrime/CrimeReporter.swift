// The one door every crime hook goes through. `CrimeRuntime` decides what a crime
// costs; this decides what the crime was, using `CrimeWorld` for cells, owners and
// values. A hook reports in one call and tests use a fake world. A class, because
// several hooks share one reporter and its witness source. See docs/skyrim/crime/bounty.md.

import Foundation
public import OpenSkyConditions
public import OpenSkyCrimeInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyInventoryInterface

/// Turns things that happened into ledger entries.
@MainActor
public final class CrimeReporter: CrimeReporting {
    /// The ledger and the pricing behind it. A `var` because the witness source
    /// is attached after construction, exactly as `HostilityDerivation.crime`
    /// is.
    public var runtime: CrimeRuntime
    /// The session the facts come from. Weak because the controller that owns
    /// this owns the session too.
    public weak var world: (any CrimeWorld)?
    /// Takes `ADCR` and `ASSU`.
    public weak var storyEvents: (any StoryEventReporting)?
    /// The crime faction and the gold, each time a crime by the player costs gold.
    public var onPlayerBounty: ((ReferenceKey, Int32) -> Void)?
    /// Each crime that cost gold, with who saw it, so the report can wait for a guard.
    public var onCrimeCharged: ((CrimeEvent, CrimeOutcome, [ReferenceKey]) -> Void)?
    /// Each crime recorded, seen or not, for the journal's crime stats.
    public var onCrimeRecorded: ((CrimeEvent, CrimeOutcome) -> Void)?
    /// A seen crime by the player stays open for a window and sends `ADCR` when it
    /// becomes final, so the reporter leaves that event to whoever tracks the window.
    public var defersPlayerCrimeGold = false
    /// Turns a jailed player's failed pickpocket into an escape. False: it is a crime.
    var onPrisonerPickpocket: (() -> Bool)?
    /// The target of a failed pickpocket that lets it go.
    var onPickpocketLetGo: ((ReferenceKey) -> Void)?

    public init(runtime: CrimeRuntime, world: (any CrimeWorld)? = nil) {
        self.runtime = runtime
        self.world = world
    }

    /// Where "did anybody see?" is answered, forwarded so a session can attach
    /// the perception pass without reaching through to the runtime.
    public var witnesses: any CrimeWitnessSource {
        get { runtime.witnesses }
        set { runtime.witnesses = newValue }
    }

    // MARK: - Asking before acting

    /// What `actor` may do with `reference` right now.
    ///
    /// The question a take asks before it takes, and the one an inspector shows
    /// under the crosshair. A session with no world answers `.unowned`, which
    /// is the pre-crime behaviour rather than a new wrong answer.
    public func verdict(
        on reference: ReferenceKey,
        item: FormID?,
        by actor: ReferenceKey
    ) -> OwnershipVerdict {
        guard let world else { return .unowned }
        return allowing(
            item.map(world.crimeItemValue(of:)),
            world.crimeActor(actor).verdict(on: world.crimeOwner(of: reference)),
            by: actor, in: world
        )
    }

    public func copyVerdict(
        ownedBy owner: ItemOwner, value: Int32, by actor: ReferenceKey
    ) -> OwnershipVerdict {
        guard let world, actor != .player || !owner.isPlayer else { return .unowned }
        let verdict = allowing(
            Int64(value), world.crimeActor(actor).verdict(on: world.crimeOwner(of: owner)),
            by: actor, in: world
        )
        // Friendship with a person covers only a worthless copy.
        if
            actor == .player, value == 0, case let .forbidden(person) = verdict,
            case .actor = person, world.isPlayerFriend(of: person)
        {
            return .permitted(person)
        }
        return verdict
    }

    public func ownerMark(for owner: ReferenceOwner) -> ItemOwner? {
        world?.ownerMark(for: owner)
    }

    public func isTrespassing(_ actor: ReferenceKey) -> Bool {
        world?.isTrespassing(actor) ?? false
    }

    public func storyActor(of owner: ReferenceOwner) -> ReferenceKey? {
        world?.storyActor(of: owner)
    }

    public func storyActor(sharingBaseOf actor: ReferenceKey) -> ReferenceKey? {
        world?.storyActor(sharingBaseOf: actor)
    }

    public func ownOwner(of reference: ReferenceKey) -> ItemOwner? {
        world?.ownOwner(of: reference)
    }

    /// `verdict`, unless a friend's faction lets the player take a thing worth `value`.
    private func allowing(
        _ value: Int64?, _ verdict: OwnershipVerdict,
        by actor: ReferenceKey, in world: any CrimeWorld
    ) -> OwnershipVerdict {
        guard
            actor == .player, let value,
            case let .forbidden(owner) = verdict,
            case let .faction(faction, _) = owner,
            let allowance = world.favourAllowance(in: faction),
            value <= Int64(allowance)
        else { return verdict }
        return .permitted(owner)
    }

    // MARK: - Reporting

    /// Reports the first blow against an actor that was not already hostile
    /// (<https://en.uesp.net/wiki/Skyrim:Crime>). The combat runtime knows both
    /// facts, so this records what it is told.
    @discardableResult
    public func reportAssault(
        on victim: ReferenceKey,
        by actor: ReferenceKey = .player
    ) -> CrimeOutcome {
        record(event(.assault, victim: victim, by: actor))
    }

    /// Reports a non-hostile actor dying.
    @discardableResult
    public func reportMurder(
        of victim: ReferenceKey,
        by actor: ReferenceKey = .player
    ) -> CrimeOutcome {
        record(event(.murder, victim: victim, by: actor))
    }

    /// A failed pickpocket: the target noticed, so it is witnessed, and it costs the
    /// `CRVA` pickpocket price (<https://en.uesp.net/wiki/Skyrim:Pickpocket>). A target
    /// that lets it go, or a jailed player, makes no crime of it.
    @discardableResult
    public func reportPickpocket(
        of victim: ReferenceKey,
        by actor: ReferenceKey = .player
    ) -> CrimeOutcome {
        if actor == .player, onPrisonerPickpocket?() == true {
            return .refused(.countsAsEscape)
        }
        if world?.letsPickpocketGo(victim) == true {
            onPickpocketLetGo?(victim)
            return .refused(.targetLetsGo)
        }
        let base = event(.pickpocket, victim: victim, by: actor)
        return recordAsIs(CrimeEvent(
            kind: .pickpocket, perpetrator: actor, victim: victim,
            crimeFaction: base.crimeFaction, cell: base.cell, witnessed: true
        ))
    }

    /// Reports being somewhere an owner has not let this actor be.
    ///
    /// The cell is named rather than derived from the actor, because the caller
    /// that noticed the trespass is the one that knows which cell it noticed it
    /// in. Picking a lock is priced like it, and asks the player's highest detection.
    @discardableResult
    public func reportTrespass(
        in cell: CellSceneLocation?,
        owner: ReferenceOwner?,
        by actor: ReferenceKey = .player,
        picksLock: Bool = false
    ) -> CrimeOutcome {
        let source: any CrimeWitnessSource = picksLock
            ? stealthTest(owner: owner) : runtime.witnesses
        let outcome = record(CrimeEvent(
            kind: .trespass,
            perpetrator: actor,
            victim: owner.map(\.key),
            crimeFaction: world?.crimeFaction(in: cell),
            cell: cell
        ), seenBy: source)
        if actor == .player, let witness = source.witnesses(of: actor).first {
            storyEvents?.reportStoryEvent(
                .trespass(witness: witness, location: nil, crimeGold: outcome.gold)
            )
        }
        return outcome
    }

    /// `Game.SendWereWolfTransformation`: "Has an actor in high who can detect the
    /// player call a werewolf crime against the player"
    /// (<https://ck.uesp.net/wiki/SendWereWolfTransformation_-_Game>). The first actor
    /// that detects `actor` and does not ignore the change calls it, one kept off the stealth
    /// meter left out, and `CrimeWorld.beastChangeFaction(witness:)` says who charges it.
    /// Nil when nobody does.
    @discardableResult
    public func reportWerewolfTransformation(by actor: ReferenceKey = .player) -> CrimeOutcome? {
        let change = CrimeEvent(kind: .werewolf, perpetrator: actor)
        let source = runtime.witnesses
        let caller = source.witnesses(of: actor).first {
            (actor != .player || !source.isOffStealthMeter($0))
                && world?.ignoresCrime(change, witness: $0) != true
        }
        guard let caller else { return nil }
        let cell = world?.crimeCell(of: caller) ?? world?.crimeCell(of: actor)
        return recordAsIs(CrimeEvent(
            kind: .werewolf, perpetrator: actor,
            crimeFaction: world?.beastChangeFaction(witness: caller), cell: cell, witnessed: true
        ))
    }

    /// Leaving jail early, charged to the hold that jailed the player at its `CRVA`
    /// escape price. The guards know at once, so it needs no witness.
    @discardableResult
    func reportEscape(from faction: ReferenceKey, by actor: ReferenceKey = .player)
        -> CrimeOutcome
    {
        recordAsIs(CrimeEvent(
            kind: .escape, perpetrator: actor, crimeFaction: faction, witnessed: true
        ))
    }

    // MARK: - Private

    /// `ASSU` for every assault, `ADCR` when the crime cost gold.
    func record(
        _ event: CrimeEvent, seenBy seeing: (any CrimeWitnessSource)? = nil
    ) -> CrimeOutcome {
        let source = FavouredWitnesses(seeing: seeing ?? runtime.witnesses) { [world] in
            world?.ignoresCrime(event, witness: $0) == true
        }
        return recordAsIs(event.witnessed(by: source), seenBy: source)
    }

    private func recordAsIs(
        _ event: CrimeEvent, seenBy source: (any CrimeWitnessSource)? = nil
    ) -> CrimeOutcome {
        let outcome = runtime.report(event)
        onCrimeRecorded?(event, outcome)
        if event.kind == .assault, let victim = event.victim {
            storyEvents?.reportStoryEvent(.assault(
                attacker: event.perpetrator, victim: victim, location: nil
            ))
        }
        if outcome.gold > 0, let faction = outcome.faction {
            if event.perpetrator == .player {
                onPlayerBounty?(faction, outcome.gold)
            }
            let witnesses: [ReferenceKey] = switch event.kind {
            case .pickpocket: pickpocketWitnesses(of: event)
            case .escape: []
            default: (source ?? runtime.witnesses).witnesses(of: event.perpetrator)
            }
            onCrimeCharged?(event, outcome, witnesses)
            if defersPlayerCrimeGold, event.perpetrator == .player, !witnesses.isEmpty {
                return outcome
            }
            storyEvents?.reportStoryEvent(.crimeGold(
                (event.perpetrator, event.victim),
                crimeFaction: faction,
                gold: outcome.gold,
                crime: event.kind.storyCrimeType
            ))
        }
        return outcome
    }

    /// The target first, then the others that detect the thief.
    private func pickpocketWitnesses(of event: CrimeEvent) -> [ReferenceKey] {
        guard let target = event.victim else { return [] }
        return [target] + runtime.witnesses.witnesses(of: event.perpetrator)
            .filter { $0 != target }
    }

    /// An event against one actor, located by where that actor stands. A pickpocket or
    /// an assault is charged to a witness's crime faction, the victim's first for a pickpocket.
    private func event(
        _ kind: CrimeKind,
        victim: ReferenceKey,
        by actor: ReferenceKey
    ) -> CrimeEvent {
        let cell = world?.crimeCell(of: victim) ?? world?.crimeCell(of: actor)
        let witnesses: [ReferenceKey]? = switch kind {
        case .pickpocket: [victim] + runtime.witnesses.witnesses(of: actor)
        case .assault: runtime.witnesses.witnesses(of: actor)
        default: nil
        }
        let witnessFaction = witnesses.flatMap { world?.crimeFaction(ofWitnesses: $0) }
        return CrimeEvent(
            kind: kind,
            perpetrator: actor,
            victim: victim,
            crimeFaction: witnessFaction ?? world?.crimeFaction(in: cell),
            cell: cell
        )
    }
}

extension CrimeReporter {
    @discardableResult
    public func report(_ event: CrimeEvent) -> CrimeOutcome {
        runtime.report(event)
    }

    public func crimeGold(of faction: ReferenceKey) -> Int32 {
        runtime.crimeGold(of: faction)
    }

    public func crimeGold(of faction: ReferenceKey, violent: Bool) -> Int32 {
        runtime.crimeGold(of: faction, violent: violent)
    }

    @discardableResult
    public func modifyCrimeGold(by delta: Int32, violent: Bool, of faction: ReferenceKey) -> Int32 {
        runtime.modifyCrimeGold(by: delta, violent: violent, of: faction)
    }

    @discardableResult
    public func setCrimeGold(_ gold: Int32, violent: Bool, of faction: ReferenceKey) -> Int32 {
        runtime.setCrimeGold(gold, violent: violent, of: faction)
    }
}

extension CrimeKind {
    var storyCrimeType: StoryCrimeType {
        switch self {
        case .theft: .steal
        case .pickpocket: .pickpocket
        case .escape: .escapeJail
        case .assault: .assault
        case .murder: .murder
        case .trespass: .trespass
        case .werewolf: .werewolf
        }
    }
}

extension CrimeReporter {
    public func setReportsPlayerCrimes(_ reports: Bool) {
        runtime.reportsPlayerCrimes = reports
    }
}
