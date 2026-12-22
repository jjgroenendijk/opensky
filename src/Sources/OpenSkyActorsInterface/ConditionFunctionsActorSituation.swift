// Actor condition functions over load, fights, and reactions, indices from xEdit
// wbDefinitionsTES5.pas: 734 `IsOverEncumbered`, 645 `GetIsInjured`, 415
// `GetGroupMemberCount`, 697 `IsAttackType`, 247 `GetIsUsedItemType`, 305
// `GetPlayerAction`, 274 `IsSmallBump`, and 642 `GetLastBumpDirection`.
// See docs/skyrim/scripting/condition-functions-world.md#actor-situation.

import Foundation
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData

nonisolated enum ConditionFunctionsActorSituation {
    static func installActorSituation(_ registry: inout ConditionFunctionRegistry) {
        registry.register(ConditionFunction(index: 734, name: "IsOverEncumbered") { call in
            call.actorState().flatMap { state in
                guard let isOver = state.isOverEncumbered else {
                    return .failure(.unavailableActorState)
                }
                return .success(ConditionFunctions.isTrue(isOver))
            }
        })
        // A combat group is every living actor that fights the same target. An actor with
        // no known target counts the NPCs that fight, as one side against the player.
        registry.register(ConditionFunction(index: 415, name: "GetGroupMemberCount") { call in
            call.referenceKey().flatMap { key in
                call.actorState().map { state in
                    guard !state.isDead, state.combatActivity != .notFighting else { return 0 }
                    let actors = call.context.actors
                    guard let target = state.combatTarget else {
                        return key == .player ? 1 : Float(actors.fightingNonPlayerCount)
                    }
                    return Float(actors.fightingCount(against: target))
                }
            }
        })
        // The CK wiki: the graph's `Injured`, set below the race's injured health share.
        registry.register(ConditionFunction(index: 645, name: "GetIsInjured") { call in
            call.actorState().map { ConditionFunctions.isTrue($0.isInjured) }
        })
        installAttackType(&registry)
        installUsedItemType(&registry)
        // OpenSky has no reaction to a player action and no bump reaction, so these read 0.
        for function in [
            unmodelled(305, "GetPlayerAction"),
            unmodelled(274, "IsSmallBump"),
            unmodelled(642, "GetLastBumpDirection")
        ] {
            registry.register(function)
        }
    }

    /// Run on the used item, which is no actor. Without a used item an actor reads 0.
    private static func installUsedItemType(_ registry: inout ConditionFunctionRegistry) {
        registry.register(ConditionFunction(
            index: 247, name: "GetIsUsedItemType", parameter1: .integer
        ) { call in
            let used = call.context[resolution: UsedItemResolution.self]
            return call.referenceKey().flatMap { key in
                guard key == used.item else { return call.actorState().map { _ in 0 } }
                return .success(ConditionFunctions.isTrue(call.parameter1?.rawValue == used.type))
            }
        })
    }

    /// The keyword parameter against the race attack in progress.
    private static func installAttackType(_ registry: inout ConditionFunctionRegistry) {
        registry.register(ConditionFunction(
            index: 697, name: "IsAttackType", parameter1: .formID
        ) { call in
            guard
                let store = call.context.data.keywords,
                let plugin = call.context.data.sourcePlugin,
                let parameter = call.parameter1,
                let keyword = store.resolve(parameter.asFormID, fromPlugin: plugin)
            else { return .failure(.unavailableData(.keyword)) }
            return ConditionFunctionsActorAction.action(call) { action in
                let raceAttack = action.attackType.flatMap {
                    store.resolve($0, fromPlugin: FormIDResolver.loadOrderSpaceName)
                }
                return ConditionFunctions.isTrue(raceAttack?.id == keyword.id)
            }
        })
    }

    private static func unmodelled(_ index: UInt16, _ name: String) -> ConditionFunction {
        ConditionFunction(index: index, name: name) { call in
            call.actorState().map { _ in 0 }
        }
    }
}
