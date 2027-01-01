// Dialogue condition functions, chosen by demand across the INFO conditions of
// `Skyrim.esm`. Raw stored indices from xEdit dev-4.1.6
// Core/wbDefinitionsTES5.pas: 249 `IsInDialogueWithPlayer`, 426
// `GetIsVoiceType` (ptVoiceType), 566 `GetIsAliasRef` (ptAlias). Return rules
// come from the Creation Kit wiki pages cited at each registration.

import Foundation
public import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData

nonisolated public enum ConditionFunctionsDialogue {
    public static func installDialogue(_ registry: inout ConditionFunctionRegistry) {
        ConditionFunctionsDialogueLine.installDialogueLine(&registry)
        // See docs/skyrim/dialogue/runtime.md#getisvoicetype.
        registry.register(ConditionFunction(
            index: 426,
            name: "GetIsVoiceType",
            parameter1: .formID
        ) { call in
            call.referenceKey().flatMap { key in
                let dialogue = call.context.dialogue
                guard let voice = dialogue.voiceType(of: key) else {
                    return dialogue.isAvailable ? .success(0) : .failure(.unavailableDialogue)
                }
                guard let parameter = call.parameter1?.asFormID, !parameter.isNull else {
                    return .success(0)
                }
                let inList = ConditionFunctionsDialogue.isVoice(
                    voice, inList: parameter, call.context
                )
                return .success(ConditionFunctions.isTrue(inList ?? (voice == parameter)))
            }
        })

        // "Returns true if the reference is the reference filling the specified alias."
        // (<https://ck.uesp.net/wiki/GetIsAliasRef>) The alias number is on
        // `ConditionContext.aliasQuest`. No quest scope or an unfilled alias is a
        // reason-tagged failure, not 0.
        registry.register(ConditionFunction(
            index: 566,
            name: "GetIsAliasRef",
            parameter1: .integer
        ) { call in
            guard
                let parameter = call.parameter1,
                let filled = call.aliasReference(parameter)
            else {
                return .failure(.unresolvedParameter(566))
            }
            return call.referenceKey().map { ConditionFunctions.isTrue($0 == filled) }
        })

        // "Returns true if the actor is currently in dialogue with the player."
        // (<https://ck.uesp.net/wiki/IsInDialogueWithPlayer>) A pure read of
        // `DialogueResolution`; no open conversation answers 0.
        registry.register(ConditionFunction(
            index: 249,
            name: "IsInDialogueWithPlayer"
        ) { call in
            call.referenceKey().map {
                ConditionFunctions.isTrue(call.context.dialogue.isInDialogueWithPlayer($0))
            }
        })
    }
}

nonisolated extension ConditionFunctionsDialogue {
    /// Nil when `list` names no FLST in the context's data seam, so the caller
    /// compares it as a single voice type.
    static func isVoice(
        _ voice: FormID,
        inList list: FormID,
        _ context: ConditionContext
    ) -> Bool? {
        guard
            let lists = context.data.formLists,
            let plugin = context.data.sourcePlugin,
            let listID = lists.resolvedID(list, fromPlugin: plugin),
            lists.formList(listID) != nil,
            let member = lists.resolvedID(voice, fromPlugin: plugin)
        else { return nil }
        return ConditionFunctions.isListed(
            member, in: listID, store: lists, data: context.data
        )
    }
}
