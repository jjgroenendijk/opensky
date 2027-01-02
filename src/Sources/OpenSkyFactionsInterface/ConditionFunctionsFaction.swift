// The faction and relationship condition functions. `GetFactionRelation` counts
// 0 Neutral, 1 Enemy, 2 Ally, 3 Friend, which is not the `XNAM` order, so the
// mapping is written case by case. Indices, return values, and the functions
// left out are in docs/skyrim/scripting/condition-functions.md.

import Foundation
public import OpenSkyConditions
import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyWorldState

nonisolated public enum ConditionFunctionsFaction {
    /// What a rank reads as for an actor that was never a member.
    static let noMemberRank = -2
    /// The rank of a potential member, and the answer without an actor or a faction.
    static let noRank = -1

    public static func installFaction(_ registry: inout ConditionFunctionRegistry) {
        installMemberships(&registry)
        installRelations(&registry)
        ConditionFunctionsFaction.ConditionFunctionsRelationship
            .installRelationshipRecords(&registry)
    }

    /// The three membership functions, all about a `FACT` and the run-on actor.
    private static func installMemberships(_ registry: inout ConditionFunctionRegistry) {
        registry.register(ConditionFunction(
            index: 71, name: "GetInFaction", parameter1: .formID
        ) { call in
            call.referenceKey().flatMap { membership(of: $0, call) }
        })
        registry.register(ConditionFunction(
            index: 73, name: "GetFactionRank", parameter1: .formID
        ) { call in
            factionQuery(call, missing: Float(noRank)) { seam, actor, faction in
                Float(seam.rank(of: actor, in: faction) ?? noMemberRank)
            }
        })
        // Parameter 2 is the other actor. A potential member on either side gives 0.
        registry.register(ConditionFunction(
            index: 60, name: "GetFactionRankDifference", parameter1: .formID, parameter2: .formID
        ) { call in
            profile(call, named: call.parameter2, index: 60).flatMap { other in
                factionQuery(call) { seam, actor, faction in
                    guard let other else { return 0 }
                    let mine = seam.baseRank(of: actor, in: faction) ?? noMemberRank
                    let theirs = seam.baseRank(of: other, in: faction) ?? noMemberRank
                    return mine == noRank || theirs == noRank ? 0 : Float(mine - theirs)
                }
            }
        })
    }

    /// The pair functions: what one actor makes of another, what the two are to each
    /// other, and whether one wants the other dead.
    private static func installRelations(_ registry: inout ConditionFunctionRegistry) {
        registry.register(ConditionFunction(
            index: 449, name: "GetFactionRelation", parameter1: .formID
        ) { call in
            actorPair(call, index: 449) { seam, actor, other in
                Float(factionRelationValue(of: seam.reaction(of: actor, toward: other)))
            }
        })
        // The game cannot tell a pair without a rank from the rank Acquaintance, which is 0.
        registry.register(ConditionFunction(
            index: 403, name: "GetRelationshipRank", parameter1: .formID
        ) { call in
            actorPair(call, index: 403) { seam, actor, other in
                Float(seam.derivation?.signedRank(of: actor, toward: other) ?? 0)
            }
        })
        // Distance takes no part in the aggro radius here.
        registry.register(ConditionFunction(
            index: 719, name: "IsHostileToActor", parameter1: .formID
        ) { call in
            actorPair(call, index: 719) { seam, actor, other in
                ConditionFunctions.isTrue(
                    actor.combatTargets.contains(other.key)
                        || seam.isHostile(actor.key, toward: other.key) == true
                        || actor.warnsStrangers
                        && seam.reaction(of: actor, toward: other) >= .neutral
                )
            }
        })
    }

    /// The number `GetFactionRelation` answers with, which is not the `XNAM` word
    /// `ActorReaction` stores.
    public static func factionRelationValue(of reaction: ActorReaction) -> Int {
        switch reaction {
        case .neutral: 0
        case .enemy: 1
        case .ally: 2
        case .friend: 3
        }
    }

    /// Whether `actor` is in the faction of parameter 1. 0 without a faction and for a
    /// reference that is no actor.
    static func membership(
        of actor: ReferenceKey, _ call: ConditionCall
    ) -> Result<Float, ConditionFailure> {
        let isActor = call.context.factions.memberships(of: actor) != nil
        return (isActor ? .success(()) : profile(call, of: actor).map { _ in }).flatMap {
            faction(call).map { faction in
                guard isActor, let faction else { return 0 }
                return ConditionFunctions.isTrue(
                    call.context.factions.isMember(actor, of: faction) == true
                )
            }
        }
    }

    /// One faction query about the run-on. `missing` answers without a faction and for a
    /// run-on that is no actor. A `FACT` the load order does not carry is a failure.
    static func factionQuery(
        _ call: ConditionCall, missing: Float = 0,
        read: (FactionConditionResolution, ActorSocialProfile, ReferenceKey) -> Float
    ) -> Result<Float, ConditionFailure> {
        call.referenceKey().flatMap { profile(call, of: $0) }.flatMap { actor in
            faction(call).map { faction in
                guard let actor, let faction else { return missing }
                return read(call.context.factions, actor, faction)
            }
        }
    }

    /// The `FACT` of parameter 1, or nil for a null one.
    static func faction(_ call: ConditionCall) -> Result<ReferenceKey?, ConditionFailure> {
        guard let parameter = call.parameter1, parameter.rawValue != 0 else {
            return .success(nil)
        }
        guard let key = call.context.factions.key(of: parameter.asFormID) else {
            return .failure(.unavailableFactions)
        }
        return .success(key)
    }

    /// One pair query, the run-on toward parameter 1. It is 0 when either is no actor.
    static func actorPair(
        _ call: ConditionCall, index: UInt16,
        read: (FactionConditionResolution, ActorSocialProfile, ActorSocialProfile) -> Float
    ) -> Result<Float, ConditionFailure> {
        let seam = call.context.factions
        return call.referenceKey().flatMap { profile(call, of: $0) }.flatMap { actor in
            profile(call, named: nil, index: index).map { other in
                guard let actor, let other else { return 0 }
                return read(seam, actor, other)
            }
        }
    }

    /// The actor a parameter names: parameter 1 for nil. A missing reference is nil, and
    /// one whose FormID has no key is a failure.
    private static func profile(
        _ call: ConditionCall, named parameter: Condition.Parameter?, index: UInt16
    ) -> Result<ActorSocialProfile?, ConditionFailure> {
        let key = parameter.map { ConditionFunctions.parameterKey(call, $0) }
            ?? ConditionFunctions.referenceParameterKey(call)
        if let key {
            return profile(call, of: key)
        }
        let word = (parameter ?? call.parameter1)?.rawValue ?? 0
        guard word == 0 || call.condition.flags.contains(.useAliases) else {
            return .failure(.unresolvedParameter(index))
        }
        return call.context.factions.isAvailable ? .success(nil) : .failure(.unavailableFactions)
    }

    /// Nil for a reference that is no actor. An actor that is not loaded is a failure.
    static func profile(
        _ call: ConditionCall, of key: ReferenceKey
    ) -> Result<ActorSocialProfile?, ConditionFailure> {
        if let profile = call.context.factions.profile(of: key) {
            return .success(profile)
        }
        guard
            call.context.factions.isAvailable, key != .player,
            let entry = call.context.references[key],
            entry.placedActor == nil
        else { return .failure(.unavailableFactions) }
        return .success(nil)
    }
}
