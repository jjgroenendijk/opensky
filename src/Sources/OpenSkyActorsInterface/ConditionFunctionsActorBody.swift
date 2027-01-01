// Actor-body condition functions, from xEdit wbDefinitionsTES5.pas: 69 GetIsRace,
// 102 IsTorchOut, 103 IsShieldOut, 313 GetPairedAnimation, 365 IsChild, 594
// GetIsFlying, 715 IsUndead. Idle markers and camera paths test them.
// See docs/skyrim/scripting/condition-functions.md.

import Foundation
public import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData

nonisolated public enum ConditionFunctionsActorBody {
    public static func installActorBody(_ registry: inout ConditionFunctionRegistry) {
        // 1 when the actor holds a torch out.
        registry.register(ConditionFunction(index: 102, name: "IsTorchOut") { call in
            Self.leftHand(call) { $0 == .torch }
        })

        // 1 when the actor holds a shield out with its weapon.
        registry.register(ConditionFunction(index: 103, name: "IsShieldOut") { call in
            Self.leftHand(call) { $0 == .shield }
        })

        // 1 when the actor's race has the `DATA` child flag (xEdit 0x04).
        registry.register(ConditionFunction(index: 365, name: "IsChild") { call in
            call.actorState().map { ConditionFunctions.isTrue($0.isChild) }
        })

        registry.register(ConditionFunction(
            index: 69, name: "GetIsRace", parameter1: .formID
        ) { call in
            guard let parameter = call.parameter1 else {
                return .failure(.unresolvedParameter(69))
            }
            return call.actorState().flatMap { state in
                guard let race = state.race else { return .failure(.unavailableActorState) }
                return .success(ConditionFunctions.isTrue(race == parameter.asFormID))
            }
        })

        // 1 while the actor plays a paired animation, such as a kill move.
        registry.register(ConditionFunction(index: 313, name: "GetPairedAnimation") { call in
            call.actorState().map { ConditionFunctions.isTrue($0.isInPairedAnimation) }
        })

        registry.register(ConditionFunction(index: 594, name: "GetIsFlying") { call in
            call.actorState().map { ConditionFunctions.isTrue($0.isFlying) }
        })

        // The race carries `ActorTypeUndead`, as draugr do, or a spell raised the actor.
        registry.register(ConditionFunction(index: 715, name: "IsUndead") { call in
            call.actorState().flatMap { state in
                guard !state.isReanimated else { return .success(1) }
                guard
                    let keywords = state.raceKeywords,
                    let store = call.context.data.keywords,
                    let plugin = call.context.data.sourcePlugin,
                    let undead = store.keyword(editorID: "ActorTypeUndead")?.id
                else { return .failure(.unavailableActorState) }
                return .success(ConditionFunctions.isTrue(keywords.contains {
                    store.resolvedID($0, fromPlugin: plugin) == undead
                }))
            }
        })
    }

    /// An unobserved left hand is `.unavailableActorState`, not 0.
    private static func leftHand(
        _ call: ConditionCall,
        _ test: (ActorLeftHandOut) -> Bool
    ) -> Result<Float, ConditionFailure> {
        call.actorState().flatMap { state in
            guard let hand = state.leftHandOut else { return .failure(.unavailableActorState) }
            return .success(ConditionFunctions.isTrue(test(hand)))
        }
    }
}

nonisolated extension ConditionFunctionsActorBody {
    /// `HasKeyword` on an actor also tests the race it has now and the keywords its template
    /// passes on. Run it after the data family, whose `HasKeyword` answers for any other
    /// reference.
    public static func installActorKeywords(_ registry: inout ConditionFunctionRegistry) {
        guard let base = registry[560] else { return }
        registry.register(ConditionFunction(
            index: base.index, name: base.name, parameter1: base.parameter1
        ) { call in
            guard
                let keyword = keywordParameter(call),
                case let .success(key) = call.referenceKey(),
                let answer = actorHasKeyword(key, keyword: keyword, call: call)
            else { return base.body(&call) }
            return .success(ConditionFunctions.isTrue(answer))
        })
    }

    /// Parameter 1 as a loaded keyword.
    static func keywordParameter(_ call: ConditionCall) -> ResolvedFormID? {
        guard
            let store = call.context.data.keywords,
            let plugin = call.context.data.sourcePlugin,
            let keyword = call.parameter1.flatMap({
                store.resolvedID($0.asFormID, fromPlugin: plugin)
            }),
            store.keyword(keyword) != nil
        else { return nil }
        return keyword
    }

    /// Nil when nothing observes the actor's race.
    static func actorHasKeyword(
        _ key: ReferenceKey, keyword: ResolvedFormID, call: ConditionCall
    ) -> Bool? {
        guard
            let state = call.context.actors.state(for: key),
            let race = state.raceKeywords,
            let store = call.context.data.keywords,
            let plugin = call.context.data.sourcePlugin
        else { return nil }
        return call.context.aliasResolver?.aliasGivesKeyword(keyword, to: key) == true
            || (state.actorKeywords + race).contains {
                store.resolvedID($0, fromPlugin: plugin) == keyword
            }
    }
}
