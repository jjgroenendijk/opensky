// Actor condition functions over load, fights, and reactions, indices from xEdit
// wbDefinitionsTES5.pas: 734 `IsOverEncumbered`, 645 `GetIsInjured`, 415
// `GetGroupMemberCount`, 697 `IsAttackType`, 305 `GetPlayerAction`,
// 274 `IsSmallBump`, and 642 `GetLastBumpDirection`.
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
        registry.register(ConditionFunction(index: 415, name: "GetGroupMemberCount") { call in
            call.actorState().map { $0.isDead ? 0 : Float($0.groupMemberCount) }
        })
        // The CK wiki: the graph's `Injured`, set below the race's injured health share.
        registry.register(ConditionFunction(index: 645, name: "GetIsInjured") { call in
            call.actorState().map { ConditionFunctions.isTrue($0.isInjured) }
        })
        // A run-on that is no actor answers 0.
        registry.register(ConditionFunction(index: 288, name: "GetFriendHit") { call in
            call.referenceKey().map { Float(call.context.actors.state(for: $0)?.friendlyHits ?? 0) }
        })
        installAttackType(&registry)
        for function in [
            reaction(305, "GetPlayerAction") { Float($0.action?.rawValue ?? 0) },
            reaction(274, "IsSmallBump") { ConditionFunctions.isTrue($0.isSmallBump) },
            reaction(642, "GetLastBumpDirection") { $0.bumpDirection }
        ] {
            registry.register(function)
        }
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
            // The one actor function that answers without an object.
            guard case .success = call.referenceKey() else { return .success(0) }
            return ConditionFunctionsActorAction.action(call) { action in
                let raceAttack = action.attackType.flatMap {
                    store.resolve($0, fromPlugin: FormIDResolver.loadOrderSpaceName)
                }
                return ConditionFunctions.isTrue(raceAttack?.id == keyword.id)
            }
        })
    }

    /// 0 outside the moment in which the actor picks its reaction idle.
    private static func reaction(
        _ index: UInt16, _ name: String,
        read: @escaping @Sendable (ReactionMomentResolution) -> Float
    ) -> ConditionFunction {
        ConditionFunction(index: index, name: name) { call in
            let moment = call.context[resolution: ReactionMomentResolution.self]
            return call.referenceKey().flatMap { key in
                guard key == moment.actor else { return call.actorState().map { _ in 0 } }
                return .success(read(moment))
            }
        }
    }
}
