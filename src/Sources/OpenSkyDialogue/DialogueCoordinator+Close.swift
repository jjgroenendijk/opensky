// The end of a conversation: the last words, the greeting timer, and the seconds the speaker
// stands before it goes back to its package (docs/skyrim/dialogue/mode.md#when-the-menu-closes).

public import OpenSkyDialogueInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM

extension DialogueCoordinator {
    /// How long the speaker stands after a close that is not a goodbye.
    static let staySeconds: Float = 5
    private static let partingLine: FourCC = "GBYE"

    /// Ends the open conversation and returns the speaker's last words, or nil when it says
    /// none.
    public func closeConversation(_ close: ConversationClose) -> DialogueFarewell? {
        guard let speaker = conversationSpeaker else { return nil }
        let walkAway = close == .leaving ? walkAway(speaker: speaker) : nil
        let parting = close == .leaving && walkAway == nil
            ? sayAlone(
                runtime?.topics(subtype: Self.partingLine, speaker: speaker), speaker: speaker
            )
            : nil
        if close == .goodbye || walkAway != nil {
            speechClock.note(
                .hello, speaker: speaker, now: dialogueModeClock ?? 0,
                wait: speechTimers.wait(after: .hello, unit: 0)
            )
        }
        endConversation()
        if close == .leaving {
            dialogueMode.staysAfterDialogue(speaker, time: Self.staySeconds)
            stays[speaker] = Self.staySeconds
        }
        return walkAway.map { DialogueFarewell(info: $0, cutsVoice: true) }
            ?? parting.map { DialogueFarewell(info: $0, cutsVoice: false) }
    }

    /// Lets go of the held actor. It goes back to its package, unless it still stands.
    public func releaseSpeakerFocus() -> [DialogueCommand] {
        let commands = apply(
            DialogueCore.focus(held: heldSpeaker, speaker: nil), playerEye: .zero
        )
        return commands.filter { command in
            guard case let .resumePackage(actor) = command else { return true }
            return stays[actor] == nil
        }
    }

    /// The speakers whose standing time ended go back to their packages.
    func advanceStays(by seconds: Float) -> [DialogueCommand] {
        var ended: [DialogueCommand] = []
        for speaker in stays.keys.sorted() {
            let left = (stays[speaker] ?? 0) - seconds
            stays[speaker] = left > 0 ? left : nil
            if left <= 0 {
                ended.append(.resumePackage(speaker))
            }
        }
        return ended
    }
}
