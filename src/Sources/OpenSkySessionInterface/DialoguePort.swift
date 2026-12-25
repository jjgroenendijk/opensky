public import OpenSkyDialogueInterface
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData

/// What the world adapters use of `DialogueCoordinator`.
public protocol DialoguePort: AnyObject {
    associatedtype DialogueRuntime: DialogueRuntimePort
    func ambientLines(_ frame: AmbientSpeechFrame, seconds: Float) -> [AmbientLine]
    func detectionLines(_ frame: DetectionDialogueFrame) -> [DetectionLine]
    /// The line `speaker` says when it sees a friend die, recorded as said, or nil.
    func friendDeathLine(speaker: ReferenceKey) -> FormID?
    /// Each combat group's record of its target, by target.
    var detectionRecords: [ReferenceKey: DetectionRecord] { get }
    func combatLine(_ line: NPCSpeechLine, speaker: ReferenceKey, now: Double) -> FormID?
    func commentOnPlayer(
        _ line: NPCSpeechLine, speaker: ReferenceKey, now: Double
    ) -> AmbientLine?
    var conversationSpeaker: ReferenceKey? { get }
    func endCommentWait()
    func notePlayerAct(now: Double)
    func standWithPlayer(_ speaker: ReferenceKey) -> [DialogueCommand]
    func endStay(of speaker: ReferenceKey) -> [DialogueCommand]
    func favorLine(_ subtype: FourCC, speaker: ReferenceKey) -> FormID?
    func focus(on speaker: ReferenceKey, playerEye: SIMD3<Float>) -> [DialogueCommand]
    var index: DialogueStore? { get }
    func isSharedReady(_ line: NPCSpeechLine, now: Double) -> Bool
    var lastOutcome: String? { get set }
    func npcLine(_ line: NPCSpeechLine, speaker: ReferenceKey, now: Double) -> FormID?
    func releaseSpeakerFocus() -> [DialogueCommand]
    var runtime: DialogueRuntime? { get }
    /// The last line of each actor, for the dialogue line conditions.
    var speech: ActorSpeechMemory { get }
    func noteSpoken(
        _ responses: [TopicInfo.Response], by speaker: ReferenceKey, greetsPlayer: Bool
    )
    var speechTimers: SpeechTimerSettings { get }
    var spokenLine: DialogueSpokenLine? { get }
    var strings: LocalizedStrings? { get }
    func begin(with speaker: ReferenceKey) -> DialogueRuntime?
    func resumesConversation(with speaker: ReferenceKey) -> Bool
    func choose(_ id: FormID, speaker: ReferenceKey) -> DialogueResult<TopicInfo?>
    /// Ends the open conversation and returns the speaker's last words.
    func closeConversation(_ close: ConversationClose) -> DialogueFarewell?
    /// The voice of `speaker` ended outside the menu and nothing follows it.
    func lineEnded(by speaker: ReferenceKey) -> [DialogueCommand]
    /// Set while the speaker's voice or face holds the countdown of the open conversation.
    var holdsCountdown: Bool { get set }
    /// The countdown of the open conversation ran out, so its menu closes.
    var countdownRanOut: Bool { get }
    var dialogueMode: DialogueModeState { get }
    /// The speakers that stand with the player after a talk or for a comment.
    var stays: Set<ReferenceKey> { get }
    func advanceDialogueMode(now: Double) -> [DialogueCommand]
    /// Runs the end script of the response whose last part ended, once. True while it is not over.
    func waitsForEndScript() -> Bool
    /// The voice of the response the menu closed in is cut, or was silent.
    func voiceCut(of speaker: ReferenceKey, partsLeft: Int)
    func finishResponse(speaker: ReferenceKey?) -> DialogueResponseEnd
    func forcedGoodbye(for speaker: ReferenceKey) -> FormID?
    /// The response a force greet opens with, stored as the opening of the conversation, or
    /// nil when none passes.
    func forcedGreeting(_ topic: Package.GreetingTopic, speaker: ReferenceKey) -> FormID?
    func recordGreeting(_ info: FormID, speaker: ReferenceKey) -> [DialogueCommand]
    var selection: DialogueSelection { get }
}
