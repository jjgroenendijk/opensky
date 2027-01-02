// The values a hostility decision is made from and reported as, and the seam crime
// answers through. The derivation itself is in OpenSkyFactions.

import Foundation
public import OpenSkyActorsInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData

/// Everything the derivation needs to know about one actor.
///
/// A flat value rather than a lookup closure so the whole derivation is
/// testable without a world-state store, and so a caller that already has the
/// memberships in hand does not pay for them twice.
nonisolated public struct ActorSocialProfile: Equatable, Sendable {
    public let key: ReferenceKey
    /// The actor's NPC_ base identity, which is what a RELA record names. Nil for a
    /// generated actor no plugin describes.
    public let base: ResolvedFormID?
    public let memberships: ActorFactionState
    /// The key that other actors' scripted ranks name this actor by: its base record.
    public var relationshipKey: ReferenceKey
    /// Relationship ranks a script has set on this actor. Consulted ahead of the
    /// `RELA` records.
    public let relationshipOverrides: ActorRelationshipState
    /// The AI attributes behind the aggression check. `ActorAIData.absent` for
    /// an actor whose record authors no AIDT, which never attacks unprovoked.
    public let aiData: ActorAIData
    /// The session's explicit answer for this actor, when something already
    /// wrote one.
    public var hostilityOverride: ActorHostility?
    /// The crime faction this actor reports crimes to: its authored `CRIF`.
    /// Nil for the player and for an actor that authors none.
    public var crimeFaction: ReferenceKey?
    /// Nil for an actor nobody leads.
    public var followerBond: FollowerBond?
    /// Whom this actor follows: the player for a teammate, else the one that commands it.
    public var leader: ReferenceKey?
    /// The target list of this actor. Empty out of combat, and for a child.
    public var adultCombatTargets: Set<ReferenceKey> = []
    /// The mark of `Actor.SetAttackActorOnSight`: an unaggressive enemy attacks it too.
    public var isAttackedOnSight = false
    /// Only a Unique base lets a relationship rank count toward the player.
    public var isUnique = true
    /// The ranks on the base record. Nil when they are `memberships`, as for a Unique base.
    public var baseMemberships: ActorFactionState?
    /// A bribe or an intimidation by the player that still holds.
    public var hasDealWithPlayer = false
    /// The target list of this actor, a child's included.
    public var combatTargets: Set<ReferenceKey> = []
    /// Its aggro radius is on now.
    public var warnsStrangers = false

    public init(
        key: ReferenceKey,
        base: ResolvedFormID? = nil,
        memberships: ActorFactionState = ActorFactionState(),
        relationshipOverrides: ActorRelationshipState = ActorRelationshipState(),
        aiData: ActorAIData = .absent,
        hostilityOverride: ActorHostility? = nil,
        crimeFaction: ReferenceKey? = nil
    ) {
        self.key = key
        relationshipKey = key
        self.base = base
        self.memberships = memberships
        self.relationshipOverrides = relationshipOverrides
        self.aiData = aiData
        self.hostilityOverride = hostilityOverride
        self.crimeFaction = crimeFaction
    }
}

/// How an actor is led (docs/skyrim/ai/hostility.md#teammates-and-commanded-actors).
nonisolated public enum FollowerBond: Equatable, Sendable {
    /// The player leads it.
    case teammate
    /// The caster of a spell leads it: the player or an NPC.
    case commanded
}

/// Which term of the precedence list produced the answer.
nonisolated public enum HostilitySource: String, Equatable, Sendable, CaseIterable {
    case runtimeOverride
    case crime
    case relationship
    case faction
    case defaultNeutral

    public var displayName: String {
        switch self {
        case .runtimeOverride: "runtime override"
        case .crime: "crime"
        case .relationship: "relationship"
        case .faction: "faction relation"
        case .defaultNeutral: "default"
        }
    }
}

/// One derivation's whole answer. The reaction travels beside the hostility
/// because an unaggressive actor can regard a bandit as an enemy and still not
/// attack it.
nonisolated public struct HostilityDecision: Equatable, Sendable {
    public let hostility: ActorHostility
    public let reaction: ActorReaction
    public let source: HostilitySource

    public var isHostile: Bool {
        hostility == .hostile
    }

    /// The same decision by an observer of `aggression` about a target with the attack on sight
    /// mark (docs/skyrim/crime/reports.md#the-attack-on-sight-mark).
    public func aboutMarkedTarget(aggression: ActorAggression) -> HostilityDecision {
        guard reaction == .enemy, aggression == .unaggressive else { return self }
        return HostilityDecision(hostility: .hostile, reaction: reaction, source: source)
    }

    /// The same decision about the player by an actor that somebody leads and that carries no
    /// mark of anger. Its own Aggression and the reaction do not count: only the player's
    /// target list, and for a teammate a crime when its `aggression` is above 0.
    public func ofFollower(
        _ bond: FollowerBond, aggression: ActorAggression, isPlayersTarget: Bool
    ) -> HostilityDecision {
        let minds = isHostile && bond == .teammate && source == .crime
            && aggression != .unaggressive
        return HostilityDecision(
            hostility: minds || isPlayersTarget ? .hostile : .neutral,
            reaction: reaction, source: source
        )
    }

    public init(hostility: ActorHostility, reaction: ActorReaction, source: HostilitySource) {
        self.hostility = hostility
        self.reaction = reaction
        self.source = source
    }
}

/// Where crime joins the derivation. A protocol rather than a closure, so the
/// bounty runtime can carry its own state.
nonisolated public protocol CrimeHostilitySource: Sendable {
    /// Nil when crime has no opinion, which holds until a bounty, a witnessed
    /// theft, or an assault gives it one.
    func crimeReaction(
        of observer: ActorSocialProfile,
        toward target: ActorSocialProfile
    ) -> ActorReaction?
    /// The actors whose crimes this source answers about.
    var criminals: Set<ReferenceKey> { get }
    /// True when `other` gives every pair the same answer, so a reaction kept from it holds.
    func answersAlike(_ other: (any CrimeHostilitySource)?) -> Bool
}

nonisolated extension CrimeHostilitySource {
    public var criminals: Set<ReferenceKey> {
        [.player]
    }

    /// A source that cannot compare itself never answers alike.
    public func answersAlike(_: (any CrimeHostilitySource)?) -> Bool {
        false
    }
}

nonisolated extension CrimeHostilitySource where Self: Equatable {
    public func answersAlike(_ other: (any CrimeHostilitySource)?) -> Bool {
        (other as? Self) == self
    }
}

/// The crime term before crime exists.
nonisolated public struct NoCrimeHostility: CrimeHostilitySource, Equatable, Sendable {
    public func crimeReaction(
        of observer: ActorSocialProfile,
        toward target: ActorSocialProfile
    ) -> ActorReaction? {
        nil
    }

    public init() {}
}
