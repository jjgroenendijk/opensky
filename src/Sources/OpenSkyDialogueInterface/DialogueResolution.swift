// What dialogue knows about an actor, for conditions: a snapshot the main actor
// builds, like `QuestResolution`. It holds each actor's voice type (VTCK through
// the template chain) for `GetIsVoiceType`, and who talks to the player for
// `IsInDialogueWithPlayer`. An empty resolution gives reason-tagged false.
// See docs/skyrim/dialogue/runtime.md and docs/skyrim/scripting/condition-functions.md.

import Foundation
public import OpenSkyConditions
public import OpenSkyFormatsESM

/// The line the menu's speaker says to the player now.
nonisolated public struct DialogueSpokenLine: Equatable, Sendable {
    public let speaker: ReferenceKey
    /// A greeting whose `INFO` lets the speaker keep moving (`ENAM` `0x400`).
    public var keepsSpeakerMoving = false

    public init(speaker: ReferenceKey) {
        self.speaker = speaker
    }
}

nonisolated public struct DialogueResolution: Sendable {
    /// VTCK of each actor this session resolved one for. An actor absent from
    /// the table has no *known* voice type, which is not the same as having
    /// none, so the function that reads it reports a coverage gap.
    private let voiceTypes: [ReferenceKey: FormID]
    /// The actor currently in conversation with the player, or nil when the
    /// player is not talking to anybody.
    public let speakerInDialogue: ReferenceKey?
    /// Each actor that has spoken. Any other actor has said nothing.
    public var speech: [ReferenceKey: ActorSpeechFacts] = [:]
    /// The actors whose dialogue mode countdown still runs (docs/skyrim/dialogue/mode.md).
    public var talkingActors: Set<ReferenceKey> = []
    /// False in a context with no dialogue seam, so the line functions fail honestly.
    public let isAvailable: Bool

    public static let empty = DialogueResolution(isAvailable: false)

    public init(
        voiceTypes: [ReferenceKey: FormID] = [:],
        speakerInDialogue: ReferenceKey? = nil,
        isAvailable: Bool = true
    ) {
        self.voiceTypes = voiceTypes
        self.speakerInDialogue = speakerInDialogue
        self.isAvailable = isAvailable
    }

    /// Voice type of one actor, or nil when this session resolved none for it.
    public func voiceType(of key: ReferenceKey) -> FormID? {
        voiceTypes[key]
    }

    /// Whether `key` is the actor the player is talking to right now.
    public func isInDialogueWithPlayer(_ key: ReferenceKey) -> Bool {
        speakerInDialogue == key || talkingActors.contains(key)
    }

    /// This resolution with `speaker` marked as the conversation partner, which
    /// is what opening a conversation produces.
    public func talking(to speaker: ReferenceKey?) -> Self {
        var copy = DialogueResolution(
            voiceTypes: voiceTypes, speakerInDialogue: speaker, isAvailable: isAvailable
        )
        copy.talkingActors = talkingActors
        copy.speech = speech
        return copy
    }
}

nonisolated extension DialogueResolution: ConditionResolution {}

nonisolated extension ConditionContext {
    /// The one seam dialogue facts come through, shaped exactly
    /// like the five above: an actor's voice type and who the player is talking
    /// to. Empty in a context with no world running, which makes every dialogue
    /// function a reason-tagged false rather than a convincing "no voice type".
    public var dialogue: DialogueResolution {
        _read { yield self[resolution: DialogueResolution.self] }
        set {
            self[resolution: DialogueResolution.self] = newValue
        }
    }
}
