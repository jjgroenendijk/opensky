// Condition functions over the line an actor says, indices from xEdit
// wbDefinitionsTES5.pas: 141 `IsTalking`, 123 `IsGreetingPlayer`, 434
// `GetDialogueEmotion`, and 435 `GetDialogueEmotionValue`.
// See docs/skyrim/scripting/condition-functions-world.md#dialogue-lines.

import Foundation
import OpenSkyConditions
import OpenSkyFormatsESM

nonisolated enum ConditionFunctionsDialogueLine {
    static func installDialogueLine(_ registry: inout ConditionFunctionRegistry) {
        for function in [
            speechRead(141, "IsTalking") { ConditionFunctions.isTrue($0.isTalking) },
            speechRead(123, "IsGreetingPlayer") { ConditionFunctions.isTrue($0.greetsPlayer) },
            speechRead(434, "GetDialogueEmotion") { Float($0.emotion) },
            speechRead(435, "GetDialogueEmotionValue") { Float($0.emotionValue) }
        ] {
            registry.register(function)
        }
    }

    private static func speechRead(
        _ index: UInt16, _ name: String,
        _ read: @escaping @Sendable (ActorSpeechFacts) -> Float
    ) -> ConditionFunction {
        ConditionFunction(index: index, name: name) { call in
            let dialogue = call.context.dialogue
            guard dialogue.isAvailable else { return .failure(.unavailableDialogue) }
            return call.referenceKey().map { read(dialogue.speech[$0] ?? ActorSpeechFacts()) }
        }
    }
}
