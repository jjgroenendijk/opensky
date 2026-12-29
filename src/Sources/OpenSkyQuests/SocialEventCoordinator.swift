// The shell of the social pass: every frame it asks the world for the loaded
// actors, lets `SocialEventCore` decide what NPCs do with each other, and hands the
// commands to the world. See docs/skyrim/dialogue/random-conversations.md.

public import OpenSkyConditions
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyQuestsInterface

/// What `SocialEventCoordinator` reads from the running session.
@MainActor
public protocol SocialEventWorld: AnyObject {
    /// Nil while no world is loaded. Each of `partners` with no loaded body gets its
    /// package position in `SocialFrame.absentPartners`.
    func socialFrame(partners: [ReferenceKey]) -> SocialFrame?
    /// Whether `observer` has a clear sight line to `other`.
    func socialCanSee(_ observer: SocialActor, _ other: SocialActor) -> Bool
    /// Whether `observer` detects the NPC `other`, by the stored record of the pair.
    func socialDetects(_ observer: SocialActor, _ other: SocialActor) -> Bool
    /// Whether that record is at level 0 or more, which is enough to watch or to find.
    func socialNotices(_ observer: SocialActor, _ other: SocialActor) -> Bool
}

@MainActor
public final class SocialEventCoordinator {
    /// The pass runs every frame, as the game's does.
    public static let frameInterval = 1
    public static let historyLimit = 12

    public let settings: SocialSettings
    public private(set) var recent: [StoryEventData] = []
    public private(set) var sentCounts: [FourCC: Int] = [:]
    public private(set) var state = SocialState()
    private var frames = 0
    let world: any SocialEventWorld
    private var pendingCommands: [SocialEventCommand] = []

    public init(world: any SocialEventWorld, settings: SocialSettings = .documentedDefaults) {
        self.world = world
        self.settings = settings
    }

    /// Called once per frame.
    /// - Returns: the commands found since the last call, also by `runPass()`.
    public func tick() -> [SocialEventCommand] {
        frames += 1
        if frames >= Self.frameInterval {
            frames = 0
            runPass()
        }
        defer { pendingCommands = [] }
        return pendingCommands
    }

    /// One pass now, whatever the frame count. The next `tick()` returns its commands.
    public func runPass() {
        guard let frame = world.socialFrame(partners: sceneMeetingPartners) else { return }
        let world = world
        let commands = SocialEventCore.pass(
            frame, settings: settings, state: &state,
            canSee: { world.socialCanSee($0, $1) }, detects: { world.socialDetects($0, $1) },
            notices: { world.socialNotices($0, $1) }
        )
        let events = commands.compactMap { command -> StoryEventData? in
            guard case let .reportStoryEvent(event) = command else { return nil }
            return event
        }
        for event in events {
            sentCounts[event.event, default: 0] += 1
        }
        recent = Array((recent + events).suffix(Self.historyLimit))
        pendingCommands += commands
    }

    /// A `DialogueActivate` package starts a conversation with `partner`: `ADIA` fires
    /// on the next tick, and a quest has 20 s to answer. False when either is busy.
    @discardableResult
    public func requestConversation(
        speaker: ReferenceKey, partner: ReferenceKey, now: Double
    ) -> Bool {
        guard speaker != partner, !state.isBusy(speaker), !state.isBusy(partner) else {
            return false
        }
        state.conversations.append(SocialConversation(
            speaker: speaker, partner: partner, startedAt: now,
            answerSeconds: SocialLimits.dialogueActivateAnswerSeconds, isPackageRequest: true
        ))
        state.recentPartners[speaker, default: []].insert(partner)
        state.recentPartners[partner, default: []].insert(speaker)
        let event = SocialEventCore.event("ADIA", speaker, partner)
        sentCounts[event.event, default: 0] += 1
        recent = Array((recent + [event]).suffix(Self.historyLimit))
        pendingCommands.append(.reportStoryEvent(event))
        return true
    }

    /// The story manager's walk for a social event ended. Only `ADIA` has an answer.
    public func storyEventAnswered(_ event: StoryEventData, startedQuest: Bool) {
        guard event.event == "ADIA", let speaker = event.actor1, let partner = event.actor2
        else { return }
        SocialEventCore.answer(
            pair: (speaker, partner), started: startedQuest, settings: settings,
            state: &state
        )
    }

    /// The body remembers who killed it, and that actor says no line over it.
    public func noteKill(victim: ReferenceKey, killer: ReferenceKey?) {
        state.bodyKillers[victim] = killer
    }

    /// A conversation scene that has not begun asks its two actors to meet. The first walks when
    /// its own `ADIA` started the quest, else the second
    /// (docs/skyrim/dialogue/conversation-scenes.md#who-walks). The scene asks again each tick.
    /// - Returns: true once the pair stands together.
    public func meetForScene(first: ReferenceKey, second: ReferenceKey, now: Double) -> Bool {
        guard first != second, !state.refusedWalks.contains(first) else { return false }
        let pair: Set = [first, second]
        if
            let talk = state.conversations.first(where: { pair == [$0.speaker, $0.partner] }),
            talk.phase != .waitingForAnswer || state.sceneMeetings.contains(talk.speaker)
        {
            state.sceneMeetings.insert(talk.speaker)
            return talk.phase == .talking
        }
        let asked = state.askers.remove(first) != nil
        state.conversations.removeAll { pair == [$0.speaker, $0.partner] }
        guard !state.isBusy(first), !state.isBusy(second) else { return false }
        guard !asked || !state.changingSeats.contains(second) else {
            state.refusedWalks.insert(first)
            return false
        }
        let (walker, waiting) = asked ? (first, second) : (second, first)
        state.conversations.append(SocialConversation(
            speaker: walker, partner: waiting, startedAt: now
        ))
        state.sceneMeetings.insert(walker)
        return false
    }

    /// Nobody walks for the scene of this first actor, so only an end of the scene ends its wait.
    public func isWalkRefused(first: ReferenceKey) -> Bool {
        state.refusedWalks.contains(first)
    }

    /// The conversation scene of the pair ended, also before it began, so both are free.
    public func sceneEnded(first: ReferenceKey, second: ReferenceKey) {
        state.refusedWalks.remove(first)
        for talk in state.conversations where [first, second].contains(talk.speaker)
            && [first, second].contains(talk.partner)
        {
            state.sceneMeetings.remove(talk.speaker)
            pendingCommands += SocialEventCore.leaveConversation(
                talk.speaker, settings: settings, state: &state
            )
        }
    }

    /// Both actors of the meetings scenes asked for, to find those with no loaded body.
    public var sceneMeetingPartners: [ReferenceKey] {
        state.conversations.filter { state.sceneMeetings.contains($0.speaker) }
            .flatMap { [$0.partner, $0.speaker] }
    }

    /// The speakers walking to their partner, whose scenes wait for them.
    public var approachingSpeakers: Set<ReferenceKey> {
        state.approachingSpeakers.subtracting(state.sceneMeetings)
    }

    /// Whether `actor` watches a fight.
    public func isWatchingCombat(_ actor: ReferenceKey) -> Bool {
        state.spectators[actor] != nil
    }

    /// Everybody that watches a fight stops.
    public func endWatches() {
        for (key, watch) in state.spectators.sorted(by: { $0.key < $1.key }) {
            pendingCommands += SocialEventCore.stopWatching(key, watch, state: &state)
        }
    }

    public func headTrackReach(isLargeCreature: Bool) -> Float {
        settings.lookReach(isLargeCreature: isLargeCreature)
    }

    /// Forgets everything for a new game.
    public func reset() {
        restore(SocialState())
    }

    /// Takes the state a save kept.
    public func restore(_ saved: SocialState) {
        state = saved
        recent = []
        frames = 0
    }
}
