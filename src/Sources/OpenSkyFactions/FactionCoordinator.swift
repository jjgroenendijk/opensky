// The shell of the faction domain: owns the membership and relationship
// runtimes, seeds an actor from its `SNAM` run, and answers hostility toward
// the player. The rules live in `FactionRuntime` and `HostilityDerivation`.
// See docs/opensky/core/coordinators.md.

public import OpenSkyActorsInterface
public import OpenSkyFactionsInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyWorldState

/// The load order's faction and relationship records.
public struct FactionSessionData {
    public let factions: FactionStore
    public let relationships: RelationshipStore
    public let baselines: ActorFactionBaselineResolver?
    public let pluginName: String?

    public init(
        factions: FactionStore,
        relationships: RelationshipStore,
        baselines: ActorFactionBaselineResolver?,
        pluginName: String?
    ) {
        self.factions = factions
        self.relationships = relationships
        self.baselines = baselines
        self.pluginName = pluginName
    }
}

/// Owns the faction runtimes and reads the world through `FactionWorld`.
/// Without game data every runtime stays nil, and hostility answers from the
/// stored override alone.
@MainActor
public final class FactionCoordinator {
    /// Nil without faction data.
    public private(set) var runtime: FactionRuntime?
    /// Nil without faction data, and then `SetRelationshipRank` refuses.
    public let relationships: RelationshipRuntime?
    /// Kept apart from the derivation's copy, so `Faction.GetReaction` needs
    /// no actor.
    public private(set) var relations: FactionRelationIndex?

    let store: WorldStateStore
    let world: any FactionWorld
    /// Each ordered pair's reaction, kept until one of the game's resets clears it.
    private let pairs: HostilityPairCache
    /// The actor a running Disguise effect acts on.
    private var playerDisguise: ReferenceKey?

    public init(store: WorldStateStore, world: any FactionWorld, data: FactionSessionData?) {
        self.store = store
        self.world = world
        let pairs = HostilityPairCache(
            isHigh: { [weak world] in world?.actorValueHolder(for: $0) != nil },
            detectAgain: { [weak world] in world?.detectAgain($0) }
        )
        self.pairs = pairs
        guard let data else {
            relationships = nil
            return
        }
        let relations = FactionRelationIndex(store: data.factions)
        self.relations = relations
        let baseKeys = FactionBaseKeys(
            baselines: data.baselines, pluginName: data.pluginName,
            relationships: data.relationships,
            placedBase: { [weak world] in world?.placedActorBase(of: $0) }
        )
        relationships = RelationshipRuntime(
            store: store, relationships: data.relationships, baseKeys: baseKeys,
            rankSet: { pairs.reset(of: $0, toward: $1) }
        )
        runtime = FactionRuntime(
            store: store,
            factions: data.factions,
            derivation: HostilityDerivation(
                relations: relations,
                relationships: data.relationships
            ),
            baselines: data.baselines,
            pluginName: data.pluginName,
            baseKeys: baseKeys,
            membershipsChanged: { pairs.reset(actor: $0) }
        )
    }

    /// Applies the reactions scripts set, replacing the earlier set, and clears the kept
    /// reactions `reset` names.
    public func setScriptedReactions(
        _ entries: [FactionReactionOverride], reset: FactionReactionReset
    ) {
        switch reset {
        case .everyActor: pairs.resetAll()
        case .player: pairs.reset(actor: .player)
        case .nothing: break
        }
        relations?.setScriptedReactions(entries)
        runtime?.derivation.relations.setScriptedReactions(entries)
    }

    // MARK: - Seeding

    /// Copies the authored `SNAM` run into the store the first time this
    /// session sees `holder`. Seeding walks the template chain, so it runs
    /// once per actor.
    public func seed(_ holder: ActorValueHolder) {
        guard runtime?.needsSeeding(holder.key) == true else { return }
        runtime?.seed(holder)
    }

    /// The runtime, with `key` seeded first so a read sees its authored run.
    public func seededRuntime(for key: ReferenceKey) -> FactionRuntime? {
        if let holder = world.actorValueHolder(for: key) {
            seed(holder)
        }
        return runtime
    }

    /// Nil without faction data.
    public func memberships(of key: ReferenceKey) -> ActorFactionState? {
        seededRuntime(for: key)?.state(of: key)
    }

    /// Nil without faction data or for an actor that is not resident.
    public func profile(of key: ReferenceKey) -> ActorSocialProfile? {
        world.actorValueHolder(for: key).flatMap(profile(of:))
    }

    private func profile(of holder: ActorValueHolder) -> ActorSocialProfile? {
        seed(holder)
        var profile = runtime?.profile(of: holder)
        profile?.followerBond = followerBond(of: holder.key)
        return profile
    }

    /// The profile a condition reads, also for an actor outside the loaded cells.
    public func conditionProfile(of holder: ActorValueHolder) -> ActorSocialProfile? {
        let key = holder.key
        var profile = profile(of: holder)
        profile?.leader = leader(of: key)
        profile?.adultCombatTargets = adultCombatTargets(of: key)
        profile?.isAttackedOnSight = isAttackedOnSight(key)
        profile?.combatTargets = world.combatTargets(of: key)
        profile?.warnsStrangers = warnsStrangers(key)
        profile?.hasDealWithPlayer = hasDealWithPlayer(key)
        return profile
    }

    // MARK: - Reading

    /// What `observer` makes of `target`, for `Actor.GetFactionReaction` and
    /// `IsHostileToActor`. Both are seeded first.
    public func socialDecision(
        of observer: ReferenceKey,
        toward target: ReferenceKey
    ) -> (isHostile: Bool, factionReaction: ActorReaction)? {
        pairAnswer(of: observer, toward: target).map {
            (isHostile($0, of: observer, toward: target), $0.factionReaction)
        }
    }

    /// What `observer` makes of `target`: crime, then relationship rank, then factions.
    public func reaction(of observer: ReferenceKey, toward target: ReferenceKey) -> ActorReaction? {
        pairAnswer(of: observer, toward: target)?.derived.reaction
    }

    /// The game keeps each pair's reaction once it is worked out, until a reset clears it
    /// (docs/skyrim/ai/hostility.md). It keeps one only about a High-level actor, and
    /// every loaded actor is High.
    func pairAnswer(
        of observer: ReferenceKey, toward target: ReferenceKey
    ) -> HostilityPairAnswer? {
        pairs.expire(restoreRevision: store.revision(of: []))
        let pair = HostilityPair(observer: observer, target: target)
        // An actor that left has no profile, so it gets no answer, as before it was cached.
        if
            let known = pairs[pair], world.actorValueHolder(for: observer) != nil,
            world.actorValueHolder(for: target) != nil
        {
            return known
        }
        guard
            var mine = profile(of: observer),
            let theirs = profile(of: disguise(of: target) ?? target),
            let derivation = runtime?.derivation
        else { return nil }
        mine.hostilityOverride = nil
        mine.followerBond = nil
        // The actor whose place the player took is the player's ally.
        let derived = mine.key == theirs.key && observer != target
            ? HostilityDecision(hostility: .neutral, reaction: .ally, source: .relationship)
            : derivation.decide(mine, toward: theirs)
        let answer = HostilityPairAnswer(
            derived: derived,
            factionReaction: derivation.factionReaction(of: mine, toward: theirs) ?? .neutral
        )
        pairs[pair] = answer
        return answer
    }

    /// The pair's decision, with the hostility stored on `observer` over the derived one.
    /// That one is about the player, so it does not count for a disguised player.
    func decision(
        _ answer: HostilityPairAnswer, of observer: ReferenceKey, toward target: ReferenceKey
    ) -> HostilityDecision {
        guard disguise(of: target) == nil else { return answer.derived }
        let stored = store.component(ActorCombatState.self, for: observer)?.hostility
        // Only a mark of anger counts for an actor that somebody leads.
        if target == .player, stored != .hostile, let bond = followerBond(of: observer) {
            return answer.derived.ofFollower(
                bond, aggression: profile(of: observer)?.aiData.aggression ?? .unaggressive,
                isPlayersTarget: isPlayersTarget(observer)
            )
        }
        guard let stored else {
            // The mark changes without a reset, so it is no part of the kept answer.
            guard
                answer.derived.reaction == .enemy, isAttackedOnSight(target),
                let aggression = profile(of: observer)?.aiData.aggression
            else { return answer.derived }
            return answer.derived.aboutMarkedTarget(aggression: aggression)
        }
        return HostilityDecision(
            hostility: stored, reaction: answer.derived.reaction, source: .runtimeOverride
        )
    }

    /// The player and every resident actor, seeded. An actor outside the
    /// loaded cells has its profile built when a condition asks.
    public func conditionResolution() -> FactionConditionResolution {
        guard let runtime else { return .empty }
        var profiles: [ReferenceKey: ActorSocialProfile] = [:]
        for key in [ReferenceKey.player] + world.residentActorKeys() {
            profiles[key] = world.actorValueHolder(for: key).flatMap(conditionProfile(of:))
        }
        var resolution = FactionConditionResolution(
            factions: runtime.factions,
            sourcePlugin: runtime.pluginName,
            derivation: runtime.derivation,
            profiles: profiles,
            playerDisguise: disguise(of: .player)
        )
        resolution.playerExpelledFrom = Set(
            (profiles[.player]?.memberships.factions ?? []).filter(expelledPlayer)
        )
        return resolution
    }

    /// The `NPC_` identity a `RELA` record would name for `key`, resolved
    /// through the relationship store's own index.
    public func relationshipBase(of key: ReferenceKey) -> ResolvedFormID? {
        guard
            let runtime,
            let base = key == .player
            ? MenuRecordData.playerBase : world.placedActorBase(of: key),
            let plugin = runtime.pluginName
        else { return nil }
        return runtime.derivation.relationships.resolvedID(base, fromPlugin: plugin)
    }

    /// See docs/skyrim/ui/journal.md#text-replacement.
    public func associationWord(of base: FormID, to other: FormID, female: Bool) -> String? {
        guard
            let runtime, let plugin = runtime.pluginName,
            let actor = runtime.derivation.relationships.resolvedID(base, fromPlugin: plugin),
            let target = runtime.derivation.relationships.resolvedID(other, fromPlugin: plugin)
        else { return nil }
        return runtime.derivation.relationships
            .associationWord(of: actor, to: target, female: female)
    }

    // MARK: - Hostility

    /// Whether `observer` attacks `target` on sight. False when either has no profile.
    public func isHostile(_ observer: ReferenceKey, toward target: ReferenceKey) -> Bool {
        socialDecision(of: observer, toward: target)?.isHostile ?? false
    }

    /// What `key` makes of the player. Nil without a runtime or for the player.
    public func derivedHostilityDecision(of key: ReferenceKey) -> HostilityDecision? {
        guard key != .player, runtime != nil else { return nil }
        return pairAnswer(of: key, toward: .player).map { decision($0, of: key, toward: .player) }
    }

    /// The derived answer, or the stored override alone without a runtime.
    /// The override is the derivation's first term, so it is not read twice.
    public func hostility(of key: ReferenceKey) -> ActorHostility {
        derivedHostilityDecision(of: key)?.hostility
            ?? store.component(ActorCombatState.self, for: key)?.hostility
            ?? .neutral
    }

    @discardableResult
    public func setHostility(_ hostility: ActorHostility, on key: ReferenceKey) -> Bool {
        let changed = store.set(
            ActorCombatState(hostility: hostility), for: key, in: world.cellLocation(of: key)
        )
        // An actor that turns on the player, or stops, is a full reset of the player.
        if changed {
            pairs.reset(actor: .player)
        }
        return changed
    }

    /// `key` is no longer angry with the player for a blow. What its factions make of the
    /// player counts again.
    public func forgetAnger(of key: ReferenceKey) {
        guard
            store.component(ActorCombatState.self, for: key)?.hostility == .hostile,
            store.reset(.combat, for: key)
        else { return }
        pairs.reset(actor: .player)
    }

    /// Others judge the player as `actor` from now on, or as the player again with nil
    /// (docs/skyrim/ai/hostility.md#what-is-stored). Either is a full reset of the player.
    public func disguisePlayer(as actor: ReferenceKey?) {
        playerDisguise = actor
        pairs.reset(actor: .player)
    }

    /// The actor the player is judged as. Nil also when it is gone or is the player.
    private func disguise(of target: ReferenceKey) -> ReferenceKey? {
        guard
            target == .player, let playerDisguise, playerDisguise != .player,
            world.actorValueHolder(for: playerDisguise) != nil
        else { return nil }
        return playerDisguise
    }

    /// Call it after actors left the High level.
    public func dropAbsentObservers() {
        pairs.dropAbsentObservers()
    }

    /// What the derivation reads about the player's bounties.
    /// The crime system sends its snapshot every frame, so only a changed one clears pairs:
    /// a full reset of the player and of each criminal an alarm is about.
    public func setCrimeHostility(_ source: any CrimeHostilitySource) {
        if !source.answersAlike(runtime?.derivation.crime) {
            let old = runtime?.derivation.crime.criminals ?? []
            for criminal in old.union(source.criminals) {
                pairs.reset(actor: criminal)
            }
        }
        runtime?.derivation.crime = source
    }

    // MARK: - Memberships

    /// - Returns: true when the stored memberships changed.
    @discardableResult
    public func join(_ faction: ReferenceKey, actor key: ReferenceKey, rank: Int8 = 0) -> Bool {
        guard let holder = world.actorValueHolder(for: key), runtime != nil else { return false }
        seed(holder)
        return runtime?.join(key, to: faction, rank: rank, in: holder.cell) ?? false
    }

    /// - Returns: true when the actor was a member.
    @discardableResult
    public func leave(_ faction: ReferenceKey, actor key: ReferenceKey) -> Bool {
        guard let holder = world.actorValueHolder(for: key), runtime != nil else { return false }
        seed(holder)
        return runtime?.leave(key, from: faction, in: holder.cell) ?? false
    }
}
