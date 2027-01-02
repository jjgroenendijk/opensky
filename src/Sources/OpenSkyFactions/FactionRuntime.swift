// Faction membership at runtime, and the hostility that follows from it.
// Every mutation writes through `WorldStateStore.set`, so a join reaches the
// journal and the save. Nothing throws: an unknown faction is a refused join.
// An actor's `SNAM` run is seeded lazily on first query, not at cell build, so
// townsfolk who never meet the player add nothing to the save.
// See docs/skyrim/ai/hostility.md.

import Foundation
import OpenSkyActorsInterface
public import OpenSkyFactionsInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyScriptingInterface
public import OpenSkyWorldState

/// Reads and mutates faction memberships on top of a `WorldStateStore`, and
/// answers what one actor makes of another.
@MainActor
public struct FactionRuntime: FactionAccess {
    /// Load-order FACT lookup behind every stored membership.
    public let factions: FactionStore
    /// Record-side resolution of an actor's authored `SNAM` run and `AIDT`.
    /// Nil on a synthetic scene, where nothing can be seeded and every actor's
    /// memberships are whatever a caller wrote by hand.
    public let baselines: ActorFactionBaselineResolver?
    /// The plugin an actor's `SNAM` links and NPC_ bases are relative to, which
    /// is the base plugin the record indexes were built from.
    public let pluginName: String?
    /// Factions, relationships and the crime seam, over the aggression table.
    public var derivation: HostilityDerivation
    /// Actors already seeded this session, so a lazy caller can seed on every
    /// query and pay for it once.
    public private(set) var seededActors: Set<ReferenceKey> = []
    /// The store's restore count when `seededActors` was filled. A new game or a loaded
    /// save drops the seeded memberships, so the actors are seeded again.
    private var seedRestoreCount = 0

    private let worldState: WorldStateStore
    private let baseKeys: FactionBaseKeys?
    /// Hears the actor of each membership write.
    private let membershipsChanged: ((ReferenceKey) -> Void)?
    /// Walking the template chain is costly, and hostility asks every frame.
    /// Keyed by the leveled roll too, as a leveled base's memberships follow its entry.
    private let baselineMemo = BaselineMemo<LeveledActorRollKey, ActorFactionBaseline>()

    public init(
        store: WorldStateStore,
        factions: FactionStore,
        derivation: HostilityDerivation,
        baselines: ActorFactionBaselineResolver? = nil,
        pluginName: String? = nil,
        baseKeys: FactionBaseKeys? = nil,
        membershipsChanged: ((ReferenceKey) -> Void)? = nil
    ) {
        worldState = store
        self.factions = factions
        self.derivation = derivation
        self.baselines = baselines
        self.pluginName = pluginName
        self.baseKeys = baseKeys
        self.membershipsChanged = membershipsChanged
    }

    var store: WorldStateStore {
        worldState
    }

    // MARK: - Reading

    /// `key`'s memberships, empty when nothing has ever written one. An older save holds the
    /// ranks of a Unique actor on the reference.
    public func state(of key: ReferenceKey) -> ActorFactionState {
        worldState.component(ActorFactionState.self, for: recordKey(of: key))
            ?? worldState.component(ActorFactionState.self, for: key) ?? ActorFactionState()
    }

    public func joinedFactions(of key: ReferenceKey) -> [ReferenceKey] {
        state(of: key).joinedFactions
    }

    /// The base record of an actor with a Unique base, else `key`.
    private func recordKey(of key: ReferenceKey) -> ReferenceKey {
        baseKeys?.factionKey(of: key) ?? key
    }

    func isMember(_ key: ReferenceKey, of faction: ReferenceKey) -> Bool {
        state(of: key).isMember(of: faction)
    }

    /// The rank `key` holds, or nil when it is not a member.
    public func rank(of key: ReferenceKey, in faction: ReferenceKey) -> Int8? {
        state(of: key).rank(in: faction)
    }

    /// Every faction `key` belongs to that this load order can still resolve,
    /// in key order. A membership the load order dropped stays in the component
    /// and is simply absent from this listing.
    func resolvedFactions(of key: ReferenceKey) -> [ResolvedFaction] {
        state(of: key).factions.compactMap { factions.faction(key: $0) }
    }

    // MARK: - Writing

    /// Puts `key` in `faction` at `rank`, or moves it to that rank. An unknown
    /// faction is refused, because a key nothing resolves could never be read back.
    /// - Returns: true when the stored state changed.
    @discardableResult
    public func join(
        _ key: ReferenceKey,
        to faction: ReferenceKey,
        rank: Int8 = 0,
        in cell: CellSceneLocation? = nil
    ) -> Bool {
        guard factions.faction(key: faction) != nil else { return false }
        return write(state(of: key).joining(faction, rank: rank), for: key, in: cell)
    }

    /// Takes `key` out of `faction`.
    ///
    /// A key this load order no longer resolves is still removable, because a
    /// stored key is kept precisely so it survives a plugin coming and going.
    ///
    /// - Returns: true when the actor was a member.
    @discardableResult
    public func leave(
        _ key: ReferenceKey,
        from faction: ReferenceKey,
        in cell: CellSceneLocation? = nil
    ) -> Bool {
        write(state(of: key).leaving(faction), for: key, in: cell)
    }

    /// Seeds one actor from its authored `SNAM` run, in one write.
    ///
    /// Idempotent per session: an actor seeded twice is seeded once, which is
    /// what lets the caller do it lazily the first time anything asks.
    @discardableResult
    public mutating func seed(_ holder: ActorValueHolder) -> FactionSeedReport {
        guard needsSeeding(holder.key) else {
            return FactionSeedReport(added: [], unresolved: 0, wasAlreadySeeded: true)
        }
        if seedRestoreCount != worldState.restoreCount {
            seededActors = []
            seedRestoreCount = worldState.restoreCount
        }
        seededActors.insert(recordKey(of: holder.key))
        guard baselines != nil, let pluginName else { return .none }
        return seed(
            baseline(for: holder).memberships,
            fromPlugin: pluginName,
            to: holder
        )
    }

    /// The same seed for a caller that already resolved the run it wants
    /// applied — the save decoder's counterpart, and what the unit suites use.
    @discardableResult
    public func seed(
        _ memberships: [ActorBase.FactionMembership],
        fromPlugin plugin: String,
        to holder: ActorValueHolder
    ) -> FactionSeedReport {
        var state = state(of: holder.key)
        var added: [ReferenceKey] = []
        var unresolved = 0
        for membership in memberships {
            guard
                let resolved = factions.resolve(membership.faction, fromPlugin: plugin)
            else {
                unresolved += 1
                continue
            }
            let key = ReferenceKey(resolved: resolved.id)
            // An existing membership wins over the authored one: a quest that
            // promoted this actor before anything asked about it must not be
            // undone by the seed that arrives afterwards.
            guard state.rank(in: key) == nil else { continue }
            state = state.joining(key, rank: membership.rank)
            added.append(key)
        }
        write(state, for: holder.key, in: holder.cell)
        return FactionSeedReport(added: added, unresolved: unresolved, wasAlreadySeeded: false)
    }

    // MARK: - Hostility

    /// Everything the derivation needs to know about one actor, assembled from
    /// the component, the records and the session's override.
    public func profile(of holder: ActorValueHolder) -> ActorSocialProfile {
        let baseline = baseline(for: holder)
        let relationshipKey = baseKeys?.relationshipKey(of: holder.key) ?? holder.key
        var profile = ActorSocialProfile(
            key: holder.key,
            base: resolvedBase(of: holder.subject),
            memberships: state(of: holder.key),
            relationshipOverrides: worldState
                .component(ActorRelationshipState.self, for: relationshipKey)
                ?? ActorRelationshipState(),
            aiData: baseline.aiData,
            hostilityOverride: worldState
                .component(ActorCombatState.self, for: holder.key)?
                .hostility,
            crimeFaction: crimeFaction(of: holder)
        )
        profile.relationshipKey = relationshipKey
        profile.isUnique = holder.key == .player || baseline.isUnique
        if !profile.isUnique {
            profile.baseMemberships = ActorFactionState(memberships: authored(baseline.memberships))
        }
        return profile
    }

    /// The factions of the record that this load order carries.
    private func authored(
        _ memberships: [ActorBase.FactionMembership]
    ) -> [ActorFactionMembership] {
        guard let pluginName else { return [] }
        return memberships.compactMap { membership in
            factions.resolve(membership.faction, fromPlugin: pluginName).map {
                ActorFactionMembership(
                    faction: ReferenceKey(resolved: $0.id), rank: membership.rank
                )
            }
        }
    }

    /// The crime faction `holder` reports crimes to: what a script set, else its `CRIF`
    /// resolved against
    /// the load order. Nil for the player, a generated actor, and an unknown link.
    public func crimeFaction(of holder: ActorValueHolder) -> ReferenceKey? {
        let scripted = worldState.component(ScriptedReferenceState.self, for: holder.key)
        if let faction = scripted?.form(ScriptedStateName.crimeFaction) {
            return faction
        }
        if scripted?.flag(ScriptedStateName.noCrimeFaction) == true {
            return nil
        }
        guard
            let pluginName,
            let link = baseline(for: holder).crimeFaction,
            let resolved = factions.resolve(link, fromPlugin: pluginName)
        else { return nil }
        return ReferenceKey(resolved: resolved.id)
    }

    /// Whether `key` still has to be seeded before its memberships mean
    /// anything.
    ///
    /// Exposed so a per-frame caller can skip the mutating seed entirely — a
    /// `Set` membership test rather than a copy of this whole struct — and only
    /// pay for it the first time it sees an actor.
    public func needsSeeding(_ key: ReferenceKey) -> Bool {
        !seededActors.contains(recordKey(of: key)) || seedRestoreCount != worldState.restoreCount
    }

    /// What `observer` makes of `target` from what is stored right now.
    ///
    /// Seeds nothing, so an actor nobody has seeded yet answers from an empty
    /// membership list. Callers that want the authored run to count seed first,
    /// which `decide(_:toward:)` does for them.
    func decision(
        _ observer: ActorValueHolder,
        toward target: ActorValueHolder
    ) -> HostilityDecision {
        derivation.decide(profile(of: observer), toward: profile(of: target))
    }

    /// The same answer, seeding both actors from their records first so a
    /// never-asked-about actor answers from what it was authored as rather than
    /// from nothing.
    @discardableResult
    mutating func decide(
        _ observer: ActorValueHolder,
        toward target: ActorValueHolder
    ) -> HostilityDecision {
        seed(observer)
        seed(target)
        return decision(observer, toward: target)
    }

    // MARK: - Private

    /// The authored baseline, resolved once per base record and leveled roll. Nil
    /// resolver reads `.none`.
    private func baseline(for holder: ActorValueHolder) -> ActorFactionBaseline {
        guard let baselines, let base = Self.baseRecord(of: holder.subject) else { return .none }
        let roll = baselines.templates.leveling.roll(
            for: holder.key, base: base, cell: holder.cell,
            frozen: worldState.frozenLeveledRoll(of: holder.key)
        )
        return baselineMemo.value(for: LeveledActorRollKey(base: base, roll: roll)) {
            baselines.rolling(roll).baseline(for: base)
        }
    }

    /// The record that authors a subject's factions. The player's is the `Player` actor.
    private static func baseRecord(of subject: ActorValueSubject) -> FormID? {
        switch subject {
        case let .actor(base): base
        case .player: MenuRecordData.playerBase
        case .generated: nil
        }
    }

    /// The NPC_ base identity a RELA record would name, resolved through the
    /// relationship store's own index so it matches the keys that store built
    /// its pair table with.
    private func resolvedBase(of subject: ActorValueSubject) -> ResolvedFormID? {
        guard let base = Self.baseRecord(of: subject), let pluginName else { return nil }
        return derivation.relationships.resolvedID(base, fromPlugin: pluginName)
    }

    /// Stores `state`, dropping the whole component once it is empty so an
    /// actor in no faction stops being dirty for this slot.
    ///
    /// - Returns: true when the stored state changed.
    @discardableResult
    private func write(
        _ state: ActorFactionState,
        for key: ReferenceKey,
        in cell: CellSceneLocation?
    ) -> Bool {
        guard state != self.state(of: key) else { return false }
        let record = recordKey(of: key)
        if record != key {
            worldState.reset(.factions, for: key)
        }
        if state.isEmpty {
            worldState.reset(.factions, for: record)
        } else {
            worldState.set(state, for: record, in: record == key ? cell : nil)
        }
        membershipsChanged?(key)
        return true
    }
}
