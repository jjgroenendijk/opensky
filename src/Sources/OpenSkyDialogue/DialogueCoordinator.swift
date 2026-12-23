// The shell of the dialogue domain: owns the dialogue index, the open
// conversation's selection and follow-up, and the speaker the focus holds. The
// menu model and the movie stay in the app, because they live in
// `OpenSkyMenus`. See docs/opensky/core/coordinators.md and docs/skyrim/dialogue/runtime.md.

import OpenSkyConditions
public import OpenSkyDialogueInterface
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyWorldState
import simd

/// Runs one conversation at a time over `DialogueRuntime`, and reads the world
/// through `DialogueWorld`. Without a dialogue index every call refuses.
@MainActor
public final class DialogueCoordinator {
    public let store: WorldStateStore
    /// Nil without game data.
    public let index: DialogueStore?
    /// Kept for the condition trace. Selecting again for a readout would
    /// evaluate every condition in the game twice a second.
    public private(set) var selection = DialogueSelection.empty
    /// `DialogueRuntime.choose` gives the follow-up topics and the goodbye
    /// flag once. Choosing again after the line would run the scripts again.
    public private(set) var followUp: DialogueChoice?
    private var followInfo: TopicInfo?
    /// The TWAT topic of the response whose choice list shows, said if the player
    /// backs out (<https://ck.uesp.net/wiki/Topic_Info>).
    public private(set) var walkAwayTopic: FormID?
    /// Turned, stopped, and with its package suspended.
    public private(set) var heldSpeaker: ReferenceKey?
    /// The actor the player talks to, which `IsInDialogueWithPlayer` reads.
    public private(set) var conversationSpeaker: ReferenceKey?
    /// The line being said in the menu.
    public private(set) var spokenLine: DialogueSpokenLine?
    /// The last line of each actor, for the dialogue line conditions.
    public private(set) var speech = ActorSpeechMemory()
    /// Kept across readout refreshes, so the user sees what they just did.
    public var lastOutcome: String?
    /// How often NPCs speak outside a conversation.
    public let speechTimers: SpeechTimerSettings
    var speechClock = NPCSpeechClock()
    /// Each combat group's record of its target, and its detection line waits.
    public internal(set) var detectionDialogue = DetectionDialogueState()
    var speechRandom = ConditionRandom()
    /// How long each actor stays in conversation with the player after they talked.
    public internal(set) var dialogueMode = DialogueModeState()
    var dialogueModeClock: Double?
    /// What each speaker's last conversation opened with, for talking to it again.
    public internal(set) var greetingMemory = DialogueGreetingMemory()
    /// The speakers that stand after their conversation closed, until their countdown ends.
    var stays: Set<ReferenceKey> = []
    /// The speaker whose response still sounded when the menu closed.
    var unfinishedSpeaker: ReferenceKey?
    /// Set while the speaker's voice or face holds the countdown of the open conversation.
    public var holdsCountdown = false
    /// The countdown of the open conversation ran out, so its menu closes.
    public internal(set) var countdownRanOut = false
    private let rounds = DialogueRounds()
    private var cachedStrings: LocalizedStrings?
    private var stringsResolved = false

    let world: any DialogueWorld

    public init(
        store: WorldStateStore,
        world: any DialogueWorld,
        index: DialogueStore?,
        speechTimers: SpeechTimerSettings = .vanilla
    ) {
        self.store = store
        self.world = world
        self.index = index
        self.speechTimers = speechTimers
    }

    /// Plugin string tables, loaded on first use.
    public var strings: LocalizedStrings? {
        if !stringsResolved {
            stringsResolved = true
            cachedStrings = world.loadStrings()
        }
        return cachedStrings
    }

    /// Built per call, because every input is a live read. The condition context is
    /// built only when the runtime first reads it.
    public var runtime: DialogueRuntime? {
        guard let index, let quests = world.questStates() else { return nil }
        let speaker = conversationSpeaker
        let talking = dialogueMode.talkingActors
        var runtime = DialogueRuntime(
            store: store,
            dialogue: index,
            questStates: quests,
            aliases: world.questAliases(),
            fragments: world.fragments
        ) { [world] in
            var context = world.conditionContext()
            context.transform(DialogueResolution.self) {
                var resolution = $0.talking(to: speaker)
                resolution.talkingActors = talking
                return resolution
            }
            return context
        }
        runtime.rounds = rounds
        return runtime
    }

    // MARK: - Conversation

    /// Selects what `speaker` offers. Nil, with the reason in `lastOutcome`,
    /// when no conversation can run.
    public func begin(with speaker: ReferenceKey) -> DialogueRuntime? {
        conversationSpeaker = speaker
        countdownRanOut = false
        guard let runtime else {
            conversationSpeaker = nil
            dialogueMode.dialogueFailed(with: speaker)
            lastOutcome = "no dialogue index loaded"
            return nil
        }
        stays.remove(speaker)
        unfinishedSpeaker = nil
        dialogueMode.dialogueStarted(with: speaker, time: speechTimers.dialogueModeSeconds)
        selection = runtime.topics(for: speaker)
        return runtime
    }

    /// Whether a conversation with `speaker` goes on from the response its last one
    /// opened with, without a greeting. When it does not, this opening is stored.
    public func resumesConversation(with speaker: ReferenceKey) -> Bool {
        guard let runtime else { return false }
        let now = dialogueModeClock ?? 0
        let pick = runtime.greeting(for: speaker)?.info
        if
            let pick,
            greetingMemory.resumes(
                speaker,
                pick: DialogueGreetingMemory.Pick(
                    info: pick,
                    onExclusiveTimer: runtime.usesExclusiveGreetingTimer(pick, speaker: speaker),
                    invisibleContinue: runtime.dialogue.info(pick)?.flags
                        .contains(.invisibleContinue) == true
                ),
                now: now
            )
        {
            return true
        }
        greetingMemory.opened(speaker, with: pick, now: now, timers: speechTimers)
        return false
    }

    /// A greeting is a delivered response, so a say-once greeting spends
    /// itself. Its topic links are dropped: the greeting is said over the
    /// offered topics, not instead of them.
    public func recordGreeting(_ info: FormID, speaker: ReferenceKey) -> [DialogueCommand] {
        guard let runtime else { return [] }
        do {
            _ = try runtime.chooseInMenu(info, speaker: speaker)
            spokenLine = DialogueSpokenLine(
                runtime.dialogue.info(info),
                speaker: speaker,
                greeting: true
            )
            dialogueMode.lineStarted(by: speaker, time: speechTimers.dialogueModeSeconds)
            return [.spokeToPlayer(speaker)]
        } catch {
            lastOutcome = "greeting not recorded: \(String(describing: error))"
            return []
        }
    }

    /// Says one response. Returns its record, or nil with the reason in
    /// `lastOutcome`.
    public func choose(_ id: FormID, speaker: ReferenceKey) -> DialogueResult<TopicInfo?> {
        guard let runtime else {
            lastOutcome = "no dialogue index loaded"
            return DialogueResult(nil)
        }
        guard let info = runtime.dialogue.info(id) else {
            lastOutcome = "no loaded plugin declares INFO \(id)"
            return DialogueResult(nil)
        }
        do {
            let choice = try runtime.chooseInMenu(id, speaker: speaker)
            selection = choice.next
            followUp = choice
            followInfo = info
            walkAwayTopic = info.walkAwayLineTopic
            lastOutcome = DialogueCore.saidText(info: id, choice: choice)
            spokenLine = DialogueSpokenLine(info, speaker: speaker, greeting: false)
            dialogueMode.lineStarted(by: speaker, time: speechTimers.dialogueModeSeconds)
            var commands = [DialogueCommand.spokeToPlayer(speaker)]
            if let challenge = SpeechChallenge.won(by: info) {
                commands.append(.speechChallengeWon(challenge, speaker: speaker))
            }
            return DialogueResult(info, commands: commands)
        } catch {
            lastOutcome = "choose refused: \(String(describing: error))"
            return DialogueResult(nil)
        }
    }

    /// Ends the response being said. Without topic links the speaker offers
    /// what they generally offer, selected again, because a say-once line
    /// just changed it. With nothing left to offer the conversation ends
    /// (<https://ck.uesp.net/wiki/Bethesda_Tutorial_Dialogue>).
    public func finishResponse(speaker: ReferenceKey?) -> DialogueResponseEnd {
        let follow = followUp
        let info = followInfo
        followUp = nil
        followInfo = nil
        spokenLine = nil
        walkAwayTopic = nil
        if follow?.endsConversation == true {
            return .close(.goodbye)
        }
        if
            let info, info.flags.contains(.invisibleContinue),
            let next = follow?.next.offers.first
        {
            return .continueWith(next.info)
        }
        guard let runtime else { return .unchanged }
        if let follow, !follow.next.offers.isEmpty {
            walkAwayTopic = info?.walkAwayLineTopic
            return .topics(Self.hidingWalkAway(follow.next, of: info))
        }
        guard let speaker else { return .unchanged }
        selection = runtime.topics(for: speaker)
        return selection.offers.isEmpty ? .close(.leaving) : .topics(selection)
    }

    func endConversation() {
        followUp = nil
        followInfo = nil
        walkAwayTopic = nil
        spokenLine = nil
        if let conversationSpeaker {
            speech.conversationEnded(with: conversationSpeaker)
        }
        conversationSpeaker = nil
        holdsCountdown = false
        countdownRanOut = false
        dialogueMode.dialogueEnded()
    }

    /// Records the walk-away line of the shown choice list as said and returns it, or
    /// nil when the list has none. The caller voices it as the conversation ends.
    public func walkAway(speaker: ReferenceKey) -> FormID? {
        guard let topic = walkAwayTopic else { return nil }
        walkAwayTopic = nil
        return sayAlone(runtime?.topics(linked: [topic], speaker: speaker), speaker: speaker)
    }

    /// Records the speaker's line for one Favors tab event, such as `SHOW` when a
    /// follower enters the favour state (<https://ck.uesp.net/wiki/Favors_Tab>).
    public func favorLine(_ subtype: FourCC, speaker: ReferenceKey) -> FormID? {
        let selection = runtime?.topics(subtype: subtype, speaker: speaker)
        return sayAlone(selection, speaker: speaker)
    }

    /// The blocking greeting that is a Force Goodbye, recorded as said: the speaker
    /// says it and the menu does not open (<https://ck.uesp.net/wiki/Dialogue_Branch>).
    public func forcedGoodbye(for speaker: ReferenceKey) -> FormID? {
        guard let runtime, let info = runtime.forcedGoodbye(for: speaker) else { return nil }
        return attempt { try runtime.choose(info, speaker: speaker) } == nil ? nil : info
    }

    func sayAlone(_ selection: DialogueSelection?, speaker: ReferenceKey) -> FormID? {
        guard
            let runtime, let offer = selection?.offers.first,
            attempt({ try runtime.choose(offer.info, speaker: speaker) }) != nil
        else { return nil }
        return offer.info
    }

    /// Walk Away Invisible in Menu keeps the walk-away topic off the choice list.
    private static func hidingWalkAway(
        _ selection: DialogueSelection, of info: TopicInfo?
    ) -> DialogueSelection {
        guard
            let info, info.flags.contains(.walkAwayInvisibleInMenu),
            let hidden = info.walkAwayTopic
        else { return selection }
        return DialogueSelection(
            offers: selection.offers.filter { $0.topic != hidden },
            rejected: selection.rejected,
            tally: selection.tally
        )
    }

    /// `speaker` starts to say `responses`. `greetsPlayer` is for a line outside the menu
    /// whose target is the player.
    public func noteSpoken(
        _ responses: [TopicInfo.Response], by speaker: ReferenceKey, greetsPlayer: Bool
    ) {
        speech.note(responses, by: speaker, greetsPlayer: greetsPlayer)
    }

    // MARK: - Speaker focus

    /// Holds `speaker` and turns it towards `playerEye`. Call it every frame
    /// while the camera frames somebody.
    public func focus(on speaker: ReferenceKey, playerEye: SIMD3<Float>) -> [DialogueCommand] {
        // Without `0x400` a greeting stops its speaker; with it, the speaker walks on.
        if
            heldSpeaker == nil, let line = spokenLine, line.speaker == speaker,
            line.keepsSpeakerMoving
        {
            return []
        }
        return apply(DialogueCore.focus(held: heldSpeaker, speaker: speaker), playerEye: playerEye)
    }

    func apply(
        _ step: (held: ReferenceKey?, effects: [DialogueFocusEffect]),
        playerEye: SIMD3<Float>
    ) -> [DialogueCommand] {
        heldSpeaker = step.held
        return step.effects.flatMap { effect -> [DialogueCommand] in
            switch effect {
            case let .hold(actor): [.suspendPackage(actor), .stopActor(actor)]
            case let .face(actor): [.faceActor(actor, towards: playerEye)]
            case let .release(actor): [.releaseFacing(actor), .resumePackage(actor)]
            }
        }
    }
}

nonisolated extension TopicInfo {
    /// The topic said when the player backs out of this response, or nil without one.
    fileprivate var walkAwayLineTopic: FormID? {
        flags.contains(.walkAway) && !flags.contains(.goodbye) ? walkAwayTopic : nil
    }
}

nonisolated extension DialogueSpokenLine {
    init(_ info: TopicInfo?, speaker: ReferenceKey, greeting: Bool) {
        self.init(speaker: speaker)
        keepsSpeakerMoving = greeting && info?.flags.contains(.canMoveWhileGreeting) == true
    }
}
