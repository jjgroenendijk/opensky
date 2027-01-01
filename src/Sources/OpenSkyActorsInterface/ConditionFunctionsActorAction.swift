// Combat-action condition functions, indices from xEdit wbDefinitionsTES5.pas: 0
// GetWantBlocking, 101 IsWeaponMagicOut, 329 IsFleeing, 569 IsBlocking, 574
// GetAttackState, 672 IsAttacking, 673 IsPowerAttacking, 701 IsStaggered, 702
// IsRecoiling, 107 GetKnockedState, 725 GetKnockedStateEnum, 513 IsCombatTarget, 664
// GetReplacedItemType, 707 GetCombatTargetHasKeyword. See
// docs/skyrim/scripting/condition-functions-world.md#combat-actions.

import Foundation
public import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldState

nonisolated public enum ConditionFunctionsActorAction {
    public static func installActorAction(_ registry: inout ConditionFunctionRegistry) {
        let flags: [String: (index: UInt16, read: @Sendable (ActorActionFacts) -> Bool)] = [
            "GetWantBlocking": (0, { $0.wantsBlocking }),
            "IsFleeing": (329, { $0.isFleeing }),
            "IsBlocking": (569, { $0.isBlocking }),
            "IsAttacking": (672, { $0.attackState.isAttacking }),
            "IsPowerAttacking": (673, { $0.isPowerAttacking }),
            "IsStaggered": (701, { $0.isStaggered }),
            "IsRecoiling": (702, { $0.isRecoiling })
        ]
        for (name, (index, read)) in flags.sorted(by: { $0.key < $1.key }) {
            registry.register(ConditionFunction(index: index, name: name) { call in
                Self.action(call) { ConditionFunctions.isTrue(read($0)) }
            })
        }
        registry.register(ConditionFunction(index: 574, name: "GetAttackState") { call in
            Self.action(call) { Float($0.attackState.rawValue) }
        })
        installKnockedState(&registry)
        installReplacedItem(&registry)
        // A weapon or a spell in hand: the draw state covers both.
        registry.register(ConditionFunction(index: 101, name: "IsWeaponMagicOut") { call in
            call.actorState().flatMap { state in
                guard let drawState = state.weaponDrawState else {
                    return .failure(.unavailableActorState)
                }
                return .success(ConditionFunctions.isTrue(drawState.isWeaponInHand))
            }
        })
        installCombatTarget(&registry)
    }

    private static func installReplacedItem(_ registry: inout ConditionFunctionRegistry) {
        registry.register(ConditionFunction(
            index: 664, name: "GetReplacedItemType", parameter1: .integer
        ) { call in
            let source = call.parameter1?.asInt32 ?? 0
            return call.referenceKey().flatMap { key in
                if let entry = call.context.references[key], entry.placedActor == nil {
                    return .success(0)
                }
                return Self.action(call) { Float($0.replacedHands.itemType(source: source)) }
            }
        })
    }

    /// 725 answers -1 for a reference that is no actor. 107 is 1 only while paralysed.
    private static func installKnockedState(_ registry: inout ConditionFunctionRegistry) {
        registry.register(ConditionFunction(index: 725, name: "GetKnockedStateEnum") { call in
            call.referenceKey().flatMap { key in
                if let entry = call.context.references[key], entry.placedActor == nil {
                    return .success(-1)
                }
                return call.actorState().map { Float($0.knockedState) }
            }
        })
        registry.register(ConditionFunction(index: 107, name: "GetKnockedState") { call in
            call.actorState().map { ConditionFunctions.isTrue([3, 4].contains($0.knockedState)) }
        })
    }

    private static func installCombatTarget(_ registry: inout ConditionFunctionRegistry) {
        // The parameter actor is the one the run-on fights.
        registry.register(ConditionFunction(
            index: 513, name: "IsCombatTarget", parameter1: .formID
        ) { call in
            guard let other = ConditionFunctions.referenceParameterKey(call) else {
                return .failure(.unresolvedParameter(513))
            }
            return call.actorState().map { ConditionFunctions.isTrue($0.combatTarget == other) }
        })
        // Any target of the run-on's combat group counts.
        registry.register(ConditionFunction(
            index: 707, name: "GetCombatTargetHasKeyword", parameter1: .formID
        ) { call in
            guard
                let store = call.context.data.keywords,
                let keyword = ConditionFunctionsActorBody.keywordParameter(call)
            else { return .failure(.unavailableData(.keyword)) }
            return call.actorState().map { state in
                ConditionFunctions.isTrue(state.combatTargets.contains { target in
                    ConditionFunctionsActorBody
                        .actorHasKeyword(target, keyword: keyword, call: call)
                        ?? (ConditionFunctions.referenceHasKeyword(
                            target, keyword: keyword, store: store, call: call
                        ) == .success(1))
                })
            }
        })
    }

    /// One read of the run-on actor's action facts; unobserved is `.unavailableActorState`.
    static func action(
        _ call: ConditionCall,
        read: (ActorActionFacts) -> Float
    ) -> Result<Float, ConditionFailure> {
        call.actorState().flatMap { state in
            guard let action = state.action else { return .failure(.unavailableActorState) }
            return .success(read(action))
        }
    }
}
