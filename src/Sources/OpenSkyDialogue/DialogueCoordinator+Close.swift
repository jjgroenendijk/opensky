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
        unheardResponse = openResponse
        endConversation()
        if close == .leaving {
            dialogueMode.staysAfterDialogue(speaker, time: Self.staySeconds)
            stays.insert(speaker)
            talkStays.insert(speaker)
        }
        return walkAway.map { DialogueFarewell(info: $0, cutsVoice: true) }
            ?? parting.map { DialogueFarewell(info: $0, cutsVoice: false) }
    }

    /// Lets go of the held actor. It goes back to its package, or first stands.
    public func releaseSpeakerFocus() -> [DialogueCommand] {
        let commands = apply(
            DialogueCore.focus(held: heldSpeaker, speaker: nil), playerEye: .zero
        )
        return commands.map { command in
            guard case let .resumePackage(actor) = command, stays.contains(actor) else {
                return command
            }
            return .letStand(actor)
        }
    }

    /// The voice of `speaker` ended outside the menu and nothing follows it, so it stands no
    /// longer. The end of the response the menu closed in sets the countdown again.
    public func lineEnded(by speaker: ReferenceKey) -> [DialogueCommand] {
        runUnheardScript(of: speaker)
        return endStays(of: [speaker])
    }

    /// The speaker stands with the player, as after a comment on his act.
    public func standWithPlayer(_ speaker: ReferenceKey) -> [DialogueCommand] {
        dialogueMode.staysAfterDialogue(speaker, time: Self.staySeconds)
        stays.insert(speaker)
        return [.letStand(speaker)]
    }

    /// The line it stood for is over.
    public func endStay(of speaker: ReferenceKey) -> [DialogueCommand] {
        endStays(of: [speaker])
    }

    /// The speakers in `ended` stand no longer.
    func endStays(of ended: [ReferenceKey]) -> [DialogueCommand] {
        talkStays.subtract(ended)
        return ended.compactMap { stays.remove($0).map(DialogueCommand.endStanding) }
    }
}
