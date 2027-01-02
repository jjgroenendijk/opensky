// Social profiles per actor for the faction and relationship condition
// functions. See docs/skyrim/ai/hostility.md and docs/skyrim/scripting/condition-functions.md.

import Foundation
import OpenSkyActorsInterface
public import OpenSkyConditions
public import OpenSkyFormatsESM
public import OpenSkyGameData
import Synchronization

/// Every actor's social profile plus the FACT store a faction parameter resolves
/// against and the derivation that answers about a pair.
nonisolated public struct FactionConditionResolution: Sendable {
    public private(set) var facts: ActorConditionFacts<FactionStore, ActorSocialProfile>
    /// Behind a reference, because a search copies the resolution for each candidate.
    private final class Judgement: Sendable {
        let derivation: HostilityDerivation?
        /// The loaded actor a Disguise makes others judge the player as.
        let playerDisguise: ReferenceKey?

        init(derivation: HostilityDerivation?, playerDisguise: ReferenceKey?) {
            self.derivation = derivation
            self.playerDisguise = playerDisguise
        }
    }

    /// What conditions asked so far, because a search asks about each actor once per alias.
    private final class Answers: Sendable {
        let memberships = Mutex<[ReferenceKey: ActorFactionState?]>([:])
        let factions = Mutex<[FormID: ReferenceKey?]>([:])
    }

    private let judgement: Judgement
    private var answers = Answers()
    /// The factions that expelled the player.
    public var playerExpelledFrom: Set<ReferenceKey> = []

    public static let empty = FactionConditionResolution()

    public init(
        factions: FactionStore? = nil,
        sourcePlugin: String? = nil,
        derivation: HostilityDerivation? = nil,
        profiles: [ReferenceKey: ActorSocialProfile] = [:],
        playerDisguise: ReferenceKey? = nil
    ) {
        facts = ActorConditionFacts(store: factions, sourcePlugin: sourcePlugin, facts: profiles)
        judgement = Judgement(derivation: derivation, playerDisguise: playerDisguise)
    }

    /// The same derivation the combat loop uses, so a condition and combat
    /// never disagree about hostility.
    public var derivation: HostilityDerivation? {
        judgement.derivation
    }

    private var playerDisguise: ReferenceKey? {
        judgement.playerDisguise
    }

    var isAvailable: Bool {
        facts.isAvailable && judgement.derivation != nil
    }

    func key(of formID: FormID) -> ReferenceKey? {
        if let known = answers.factions.withLock({ $0[formID] }) { return known }
        let key = facts.key(of: formID)
        answers.factions.withLock { $0[formID] = .some(key) }
        return key
    }

    /// The same resolution, with a lookup that goes on in `find`. Only for main-actor reads.
    public func lookingElsewhere(
        _ find: @escaping @MainActor @Sendable (ReferenceKey) -> ActorSocialProfile?
    ) -> Self {
        var copy = self
        copy.facts = facts.lookingElsewhere(find)
        copy.answers = Answers()
        return copy
    }

    /// Nil for an actor that nothing places, or a key that names no actor.
    func profile(of key: ReferenceKey) -> ActorSocialProfile? {
        guard isAvailable else { return nil }
        return facts.fact(of: key)
    }

    /// The memberships of `profile(of:)`, without a copy of the profile.
    func memberships(of key: ReferenceKey) -> ActorFactionState? {
        if let known = answers.memberships.withLock({ $0[key] }) { return known }
        let memberships = profile(of: key)?.memberships
        answers.memberships.withLock { $0[key] = .some(memberships) }
        return memberships
    }

    /// Every actor with a profile.
    var profiles: some Sequence<ActorSocialProfile> {
        facts.allFacts
    }

    /// Others judge a disguised player by the factions of the actor whose place they took.
    /// Nil for what `profile(of:)` is nil for.
    func isMember(_ actor: ReferenceKey, of faction: ReferenceKey) -> Bool? {
        guard let own = memberships(of: actor) else { return nil }
        let judged = actor == .player ? playerDisguise.flatMap(memberships(of:)) ?? own : own
        return judged.countsAsMember(of: faction)
    }

    /// Nil for an actor that was never a member, and for a player the faction expelled.
    func rank(of actor: ActorSocialProfile, in faction: ReferenceKey) -> Int? {
        isExpelled(actor, from: faction) ? nil : actor.memberships.rank(in: faction).map(Int.init)
    }

    /// The same, from the ranks on the base record alone.
    func baseRank(of actor: ActorSocialProfile, in faction: ReferenceKey) -> Int? {
        guard !isExpelled(actor, from: faction) else { return nil }
        return (actor.baseMemberships ?? actor.memberships).rank(in: faction).map(Int.init)
    }

    private func isExpelled(_ actor: ActorSocialProfile, from faction: ReferenceKey) -> Bool {
        actor.key == .player && playerExpelledFrom.contains(faction)
    }

    /// The whole reaction: the marks against the player, then the rank and the factions.
    func reaction(
        of observer: ActorSocialProfile, toward target: ActorSocialProfile
    ) -> ActorReaction {
        guard let derivation else { return .neutral }
        guard target.key == .player
        else { return derivation.reaction(of: observer, toward: target) }
        if let disguise = playerDisguise.flatMap(profile(of:)) {
            return disguise.key == observer.key
                ? .ally : derivation.reaction(of: observer, toward: disguise)
        }
        return observer.hostilityOverride == .hostile
            ? .enemy : derivation.reaction(of: observer, toward: target)
    }

    func isHostile(_ observer: ReferenceKey, toward target: ReferenceKey) -> Bool? {
        guard profile(of: observer) != nil, profile(of: target) != nil else { return nil }
        let judged = FollowerHostility.judge(
            observer, toward: target,
            leader: { profile(of: $0)?.leader },
            fights: { profile(of: $0)?.adultCombatTargets ?? [] }
        )
        return switch judged {
        case let .settled(isHostile): isHostile
        case let .answerAbout(judged): isHostileByReaction(observer, toward: judged)
        }
    }

    private func isHostileByReaction(
        _ observer: ReferenceKey, toward target: ReferenceKey
    ) -> Bool? {
        let disguise = target == .player ? playerDisguise : nil
        guard
            let derivation,
            var mine = profile(of: observer),
            let theirs = profile(of: disguise ?? target)
        else { return nil }
        if disguise != nil {
            guard disguise != observer else { return false }
            mine.hostilityOverride = nil
        }
        return derivation.decide(mine, toward: theirs).isHostile
    }
}

nonisolated extension FactionConditionResolution: ConditionResolution {}

/// For each actor in a fight, the actors that would join its foes, for `GetShouldAttack`.
nonisolated public struct FoeHelperResolution: ConditionResolution {
    public static let empty = FoeHelperResolution()

    let helpers: [ReferenceKey: Set<ReferenceKey>]

    public init(helpers: [ReferenceKey: Set<ReferenceKey>] = [:]) {
        self.helpers = helpers
    }
}

nonisolated extension ConditionContext {
    /// Empty when no faction runtime is wired, so every faction and
    /// relationship function is a reason-tagged false rather than an actor who
    /// belongs to nothing.
    public var factions: FactionConditionResolution {
        _read { yield self[resolution: FactionConditionResolution.self] }
        set { self[resolution: FactionConditionResolution.self] = newValue }
    }
}
