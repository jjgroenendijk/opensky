// Crime ledgers per actor for `GetCrimeGold` and its two halves. See
// docs/skyrim/crime/bounty.md and docs/skyrim/scripting/condition-functions.md.

import Foundation
public import OpenSkyConditions
public import OpenSkyFormatsESM
public import OpenSkyGameData

/// Every actor's crime ledger plus the FACT store a faction parameter resolves
/// against.
nonisolated public struct CrimeConditionResolution: Sendable {
    public let facts: ActorConditionFacts<FactionStore, CrimeLedgerState>
    /// What a null `ptFactionNull` parameter means when the subject has no crime
    /// faction: the hold it stands in. The context carries no cell, so the caller
    /// resolves it.
    public let currentCrimeFaction: ReferenceKey?
    /// Who is a victim, a trespasser, alarmed, or arresting. Nil without a crime runtime.
    public var situation: CrimeSituation?
    /// Who owns a reference, for `IsOwner`. Only for main-actor reads.
    public var owners: (@MainActor @Sendable (ReferenceKey) -> ReferenceOwner?)?

    public static let empty = CrimeConditionResolution()

    public init(
        factions: FactionStore? = nil,
        sourcePlugin: String? = nil,
        currentCrimeFaction: ReferenceKey? = nil,
        ledgers: [ReferenceKey: CrimeLedgerState] = [:],
        situation: CrimeSituation? = nil
    ) {
        facts = ActorConditionFacts(store: factions, sourcePlugin: sourcePlugin, facts: ledgers)
        self.currentCrimeFaction = currentCrimeFaction
        self.situation = situation
    }

    func owner(of reference: ReferenceKey) -> ReferenceOwner? {
        guard let owners else { return nil }
        return MainActor.assumeIsolated { owners(reference) }
    }

    /// Nil when no crime data is wired. An actor with no ledger owes nothing:
    /// every actor starts there.
    func crimeGold(of faction: ReferenceKey, on actor: ReferenceKey) -> Int32? {
        guard facts.isAvailable else { return nil }
        return facts.fact(of: actor)?.gold(for: faction) ?? 0
    }

    /// One half of the debt, for `GetCrimeGoldViolent` and `GetCrimeGoldNonviolent`.
    func crimeGold(
        of faction: ReferenceKey,
        violent: Bool,
        on actor: ReferenceKey
    ) -> Int32? {
        guard facts.isAvailable else { return nil }
        return facts.fact(of: actor)?.gold(for: faction, violent: violent) ?? 0
    }
}

nonisolated extension CrimeConditionResolution: ConditionResolution {}

/// The live crime encounter as conditions read it. Every fight here is with the player.
nonisolated public struct CrimeSituation: Equatable, Sendable {
    /// The `GuardFaction` default object, or nil when the load order has none.
    public var guardFaction: ReferenceKey?
    /// Actors the player assaulted or murdered.
    public var victims: Set<ReferenceKey>
    /// Actors standing in a cell whose owner they may not use.
    public var trespassers: Set<ReferenceKey>
    /// Guards that pursue or confront the player.
    public var alarmed: Set<ReferenceKey>
    /// The guard holding the arrest talk with the player.
    public var arrestingGuard: ReferenceKey?
    /// Crime factions whose bounty the player has the gold to pay now.
    public var payableFactions: Set<ReferenceKey>
    /// Days the player served in the last jail sentence.
    public var lastSentenceDays: Int
    /// The counted warnings of each actor that warns now, for `GetTrespassWarningLevel`.
    public var trespassWarnings: [ReferenceKey: Int] = [:]
    /// What `GetTrespassWarningLevel` returns for an actor that does not warn.
    public static let noWarningLevel = -1
    /// Actors that warn a target inside their aggro radius now.
    public var aggroWarners: Set<ReferenceKey> = []

    /// Adds the warnings guards gave and the counts of actors that warn by their aggro
    /// radius to those of home owners. `GetTrespassWarningLevel` reads the largest count.
    public mutating func note(
        guardWarnings: [ReferenceKey: Int], aggroWarnings: [ReferenceKey: Int]
    ) {
        trespassWarnings.merge(guardWarnings, uniquingKeysWith: max)
        for (actor, count) in aggroWarnings {
            aggroWarners.insert(actor)
            trespassWarnings[actor] = max(trespassWarnings[actor] ?? 0, count)
        }
    }

    public init(
        guardFaction: ReferenceKey? = nil,
        victims: Set<ReferenceKey> = [],
        trespassers: Set<ReferenceKey> = [],
        alarmed: Set<ReferenceKey> = [],
        arrestingGuard: ReferenceKey? = nil,
        payableFactions: Set<ReferenceKey> = [],
        lastSentenceDays: Int = 0
    ) {
        self.guardFaction = guardFaction
        self.victims = victims
        self.trespassers = trespassers
        self.alarmed = alarmed
        self.arrestingGuard = arrestingGuard
        self.payableFactions = payableFactions
        self.lastSentenceDays = lastSentenceDays
    }
}

nonisolated extension ConditionContext {
    /// Empty when no crime runtime is wired, so `GetCrimeGold` is a
    /// reason-tagged false rather than an actor who owes nothing.
    public var crime: CrimeConditionResolution {
        _read { yield self[resolution: CrimeConditionResolution.self] }
        set { self[resolution: CrimeConditionResolution.self] = newValue }
    }
}
