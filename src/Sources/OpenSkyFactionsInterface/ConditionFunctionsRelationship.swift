// The relationship-record and hostility condition functions, with the indices of
// xEdit wbDefinitionsTES5.pas. See
// docs/skyrim/scripting/condition-functions-world.md#relationships.

import Foundation
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData

nonisolated extension ConditionFunctionsFaction {
    nonisolated enum ConditionFunctionsRelationship {
        /// What `GetShouldAttack` answers for yes.
        static let attackScore: Float = 100

        static func installRelationshipRecords(_ registry: inout ConditionFunctionRegistry) {
            // The player is asked about, so the run-on may be missing.
            registry.register(ConditionFunction(
                index: 132, name: "GetPCInFaction", parameter1: .formID
            ) { call in
                profile(call, of: .player).flatMap { player in
                    faction(call).map { faction in
                        guard let player, let faction else { return 0 }
                        return ConditionFunctions
                            .isTrue(call.context.factions.isMember(player, of: faction))
                    }
                }
            })
            registry.register(ConditionFunction(
                index: 66, name: "GetShouldAttack", parameter1: .formID
            ) { call in
                actorPair(call, index: 66) { seam, actor, other in
                    let helpers = call.context[resolution: FoeHelperResolution.self].helpers
                    guard
                        actor.key != other.key,
                        helpers[other.key]?.contains(actor.key) != true,
                        seam.isHostile(actor.key, toward: other.key) == true
                    else { return 0 }
                    return attackScore
                }
            })
            registry.register(ConditionFunction(
                index: 638, name: "IsInFriendStateWithPlayer"
            ) { call in
                call.referenceKey().flatMap { profile(call, of: $0) }.map { actor in
                    guard let actor else { return 0 }
                    return ConditionFunctions
                        .isTrue(isPlayersFriend(actor, in: call.context.factions))
                }
            })
            registry.register(ConditionFunction(
                index: 652, name: "GetInSharedCrimeFaction", parameter1: .formID
            ) { call in
                actorPair(call, index: 652) { _, actor, other in
                    guard
                        actor.followerBond != .commanded, other.followerBond != .commanded,
                        let mine = actor.crimeFaction, let theirs = other.crimeFaction
                    else { return 0 }
                    return ConditionFunctions.isTrue(
                        mine == theirs || sharedCrimeFactions(of: mine, call).contains(theirs)
                    )
                }
            })
            installRelationshipRecordQueries(&registry)
        }

        private static func isPlayersFriend(
            _ actor: ActorSocialProfile, in seam: FactionConditionResolution
        ) -> Bool {
            guard !actor.hasDealWithPlayer else { return true }
            guard
                actor.isUnique, let player = seam.profile(of: .player),
                let rank = seam.derivation?.signedRank(of: actor, toward: player)
            else { return false }
            return rank >= 1
        }

        /// The factions in the `CRGR` list of `faction`.
        private static func sharedCrimeFactions(
            of faction: ReferenceKey, _ call: ConditionCall
        ) -> Set<ReferenceKey> {
            guard
                let resolved = call.context.factions.facts.store?.faction(key: faction),
                let list = resolved.faction.sharedCrimeFactionList,
                let lists = call.context.data.formLists,
                let listID = lists.resolvedID(list, fromPlugin: resolved.sourcePlugin),
                let entries = lists.flattened(listID)?.entries
            else { return [] }
            return Set(entries.compactMap { $0.map(ReferenceKey.init(resolved:)) })
        }

        private static func installRelationshipRecordQueries(
            _ registry: inout ConditionFunctionRegistry
        ) {
            registry.register(ConditionFunction(
                index: 258, name: "HasAssociationType", parameter1: .formID, parameter2: .formID
            ) { call in
                relationshipRecord(call, index: 258) { record, _ in
                    guard
                        let type = record.associationType?.id, let wanted = call.parameter2,
                        let plugin = call.context.factions.facts.sourcePlugin
                    else { return false }
                    return call.context.factions.derivation?.relationships
                        .resolvedID(wanted.asFormID, fromPlugin: plugin) == type
                }
            })
            registry.register(ConditionFunction(
                index: 259, name: "HasFamilyRelationship", parameter1: .formID
            ) { call in
                relationshipRecord(call, index: 259) { record, _ in
                    record.associationType?.isFamilyAssociation == true
                }
            })
            // The run-on is the parent side of any record. Its association type is not read.
            registry.register(ConditionFunction(
                index: 261, name: "HasParentRelationship", parameter1: .formID
            ) { call in
                relationshipRecord(call, index: 261) { record, base in record.parent == base }
            })
            registry
                .register(ConditionFunction(index: 616, name: "GetLowestRelationshipRank") { call in
                    call.referenceKey().flatMap { profile(call, of: $0) }.map { actor in
                        Float(actor.map { lowestRank(of: $0, in: call.context.factions) } ?? 0)
                    }
                })
        }

        /// The lowest rank of the records that name `actor`. A script's rank counts in place
        /// of the one in the record, and a pair without a record does not count.
        private static func lowestRank(
            of actor: ActorSocialProfile, in seam: FactionConditionResolution
        ) -> Int {
            guard let derivation = seam.derivation, let base = actor.base else { return 0 }
            let ranks = derivation.relationships.relationships(involving: base)
                .compactMap { record in
                    let other = record.parent == base ? record.child : record.parent
                    let scripted = seam.profiles.lazy.filter { $0.base == other }
                        .compactMap { derivation.scriptedRank(of: actor, toward: $0) }.first
                    return scripted.map(Int.init) ?? record.rank?.signedRank
                }
            return ranks.min() ?? 0
        }

        /// Whether a `RELA` record names the two actors and passes `test`, which also gets the
        /// run-on's base.
        private static func relationshipRecord(
            _ call: ConditionCall, index: UInt16,
            test: (ResolvedRelationship, ResolvedFormID) -> Bool
        ) -> Result<Float, ConditionFailure> {
            actorPair(call, index: index) { seam, actor, other in
                guard
                    let base = actor.base, let otherBase = other.base,
                    let record = seam.derivation?.relationships
                        .relationship(between: base, and: otherBase)
                else { return 0 }
                return ConditionFunctions.isTrue(test(record, base))
            }
        }
    }
}
