// Lines an NPC says on its own: the line of a force greet, hellos, combat lines and taunts, idle
// chatter, and comments on the player, each held back by its `SpeechTimerSettings` wait.
// See docs/skyrim/dialogue/speech-timers.md.

import OpenSkyConditions
public import OpenSkyDialogueInterface
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM

extension DialogueCoordinator {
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
        return attempt { try runtime.pick(info, speaker: speaker) } == nil ? nil : info
    }

    func sayAlone(_ selection: DialogueSelection?, speaker: ReferenceKey) -> FormID? {
        guard
            let runtime, let offer = selection?.offers.first,
            attempt({ try runtime.pick(offer.info, speaker: speaker) }) != nil
        else { return nil }
        return offer.info
    }

    /// The first response of a force greet's topic or subtype whose conditions pass. It sets
    /// both greeting timers (docs/skyrim/ai/force-greet-procedure.md#the-line).
    public func forcedGreeting(
        _ topic: Package.GreetingTopic, speaker: ReferenceKey
    ) -> FormID? {
        guard let runtime else { return nil }
        let selection = switch topic {
        case let .topic(id): runtime.topics(linked: [id], speaker: speaker)
        case let .subtype(code): runtime.topics(subtype: code, speaker: speaker)
        }
        guard let info = selection.offers.first?.info else { return nil }
        greetingMemory.opened(
            speaker, with: info, now: dialogueModeClock ?? 0, timers: speechTimers
        )
        return info
    }

    /// Counts the dialogue mode time down to `now`, in scene seconds. The actor in the
    /// open conversation keeps its time while it says a line. The commands send the speakers
    /// whose time ended while they stood back to their packages.
    public func advanceDialogueMode(now: Double) -> [DialogueCommand] {
        let last = dialogueModeClock ?? now
        dialogueModeClock = now
        let ended = dialogueMode.advance(
            by: Float(now - last),
            speaking: holdsCountdown ? conversationSpeaker : spokenLine?.speaker
        )
        if let conversationSpeaker, ended.contains(conversationSpeaker) {
            countdownRanOut = true
        }
        return endStays(of: ended)
    }

    /// The combat line `speaker` says now, recorded as said, or nil when its window has
    /// not passed, the chance roll fails, or no topic of the line's subtype passes.
    public func combatLine(
        _ line: NPCSpeechLine, speaker: ReferenceKey, now: Double
    ) -> FormID? {
        guard Float(speechRandom.percent()) < speechTimers.chance(of: line) * 100 else {
            return nil
        }
        return npcLine(line, speaker: speaker, now: now)
    }

    /// The line of `line`'s subtype `speaker` says now, recorded as said with its own
    /// and its shared wait, or nil when a wait holds it or no topic passes.
    public func npcLine(_ line: NPCSpeechLine, speaker: ReferenceKey, now: Double) -> FormID? {
        guard
            let subtype = line.subtype,
            speechClock.isReady(line, speaker: speaker, now: now),
            let selection = runtime?.topics(subtype: subtype, speaker: speaker),
            let info = sayAlone(selection, speaker: speaker)
        else { return nil }
        if line == .hello {
            dialogueMode.lineStarted(by: speaker, time: speechTimers.dialogueModeSeconds)
        }
        let unit = Float(speechRandom.percent()) / 99
        speechClock.note(
            line, speaker: speaker, now: now,
            wait: speechTimers.wait(after: line, unit: unit),
            sharedWait: speechTimers.sharedWait(after: line, unit: unit)
        )
        return info
    }

    /// The lines NPCs say on their own this pass: one hello, one idle comment, and the
    /// taunts of the fighters. `seconds` is the time since the last pass.
    public func ambientLines(_ frame: AmbientSpeechFrame, seconds: Float) -> [AmbientLine] {
        var lines: [AmbientLine] = []
        if !frame.playerInConversation {
            lines += hello(frame)
            lines += idleChatter(frame)
        }
        let tauntChance = speechTimers.tauntChance(over: seconds) * 100
        for speaker in frame.speakers where speaker.isFighting && speaker.isFree {
            guard
                speechClock.isReady(.combatTaunt, speaker: speaker.key, now: frame.now),
                Float(speechRandom.percent()) < tauntChance,
                let info = npcLine(.combatTaunt, speaker: speaker.key, now: frame.now)
            else { continue }
            lines.append(AmbientLine(info: info, speaker: speaker.key, kind: .combatTaunt))
        }
        return lines
    }

    public var detectionRecords: [ReferenceKey: DetectionRecord] {
        detectionDialogue.records
    }

    /// The detection lines the combat groups say this pass, each recorded as said.
    public func detectionLines(_ frame: DetectionDialogueFrame) -> [DetectionLine] {
        DetectionSpeech(owner: self).detectionLines(frame)
    }

    public func friendDeathLine(speaker: ReferenceKey) -> FormID? {
        sayAlone(
            runtime?.topics(subtype: FriendDeathRule.subtype, speaker: speaker), speaker: speaker
        )
    }

    /// Whether the shared wait of `line` has passed, so a caller can skip building a frame.
    public func isSharedReady(_ line: NPCSpeechLine, now: Double) -> Bool {
        speechClock.isSharedReady(line, now: now)
    }

    /// A load and a new game set the comment wait to 0
    /// (docs/skyrim/dialogue/player-comments.md#the-wait).
    public func endCommentWait() {
        speechClock.endCommentWait()
    }

    /// An act of the player entered the list
    /// (docs/skyrim/dialogue/player-comments.md#the-wait).
    public func notePlayerAct(now: Double) {
        speechClock.noteAct(now: now)
    }

    /// `speaker`, the NPC that was picked, comments on what the player just did. The shared
    /// wait starts also when it finds no line. Without a line for the act it greets.
    public func commentOnPlayer(
        _ line: NPCSpeechLine, speaker: ReferenceKey, now: Double
    ) -> AmbientLine? {
        speechClock.note(
            line, speaker: speaker, now: now, wait: 0,
            sharedWait: speechTimers.wait(after: line, unit: 0)
        )
        guard
            conversationSpeaker == nil, let runtime, let subtype = line.subtype,
            let info = sayAlone(
                runtime.topics(subtype: subtype, speaker: speaker),
                speaker: speaker
            )
            ?? greetingLine(of: speaker, in: runtime)
        else { return nil }
        speechClock.note(
            .hello, speaker: speaker, now: now, wait: speechTimers.wait(after: .hello, unit: 0),
            sharedWait: speechTimers.sharedWait(after: .hello, unit: 0)
        )
        return AmbientLine(info: info, speaker: speaker, kind: line)
    }

    private func greetingLine(of speaker: ReferenceKey, in runtime: DialogueRuntime) -> FormID? {
        guard
            let info = runtime.greetingOutsideMenu(for: speaker)?.info,
            attempt({ try runtime.pick(info, speaker: speaker) }) != nil
        else { return nil }
        return info
    }

    /// The nearest free NPC that sees the player inside the greeting distance says hello.
    private func hello(_ frame: AmbientSpeechFrame) -> [AmbientLine] {
        guard speechClock.isSharedReady(.hello, now: frame.now) else { return [] }
        let candidates = frame.speakers
            .filter { $0.isFree && !$0.isFighting && $0.seesPlayer && $0.allowsHello }
            .filter { $0.distanceToPlayer <= speechTimers.greetingDistance }
            .sorted { $0.distanceToPlayer < $1.distanceToPlayer }
        for speaker in candidates {
            if let info = npcLine(.hello, speaker: speaker.key, now: frame.now) {
                return [AmbientLine(info: info, speaker: speaker.key, kind: .hello)]
            }
        }
        return []
    }

    /// One free NPC near the player says an idle line once the shared wait has passed.
    /// The order is seeded, so the same NPC does not always speak first.
    private func idleChatter(_ frame: AmbientSpeechFrame) -> [AmbientLine] {
        guard speechClock.isSharedReady(.idleChatter, now: frame.now) else { return [] }
        let candidates = frame.speakers
            .filter { $0.isFree && !$0.isFighting && $0.allowsIdleChatter }
            .filter { $0.distanceToPlayer <= AmbientSpeechFrame.idleChatterDistance }
        guard !candidates.isEmpty else { return [] }
        // One speaker a pass: a line search runs every IDLE topic's conditions, so a
        // crowd that searched all at once stalled the frame.
        let speaker = candidates[Int(speechRandom.percent()) % candidates.count]
        guard let info = npcLine(.idleChatter, speaker: speaker.key, now: frame.now) else {
            // A speaker with no line waits as if it spoke, so the search is not run each frame.
            let unit = Float(speechRandom.percent()) / 99
            speechClock.note(
                .idleChatter, speaker: speaker.key, now: frame.now,
                wait: speechTimers.wait(after: .idleChatter, unit: unit)
            )
            return []
        }
        return [AmbientLine(info: info, speaker: speaker.key, kind: .idleChatter)]
    }
}

extension DialogueCoordinator {
    /// The lines actors say when they notice, lose, or search for the player.
    struct DetectionSpeech {
        let owner: DialogueCoordinator
    }
}

extension DialogueCoordinator.DetectionSpeech {
    /// The detection lines the combat groups say this pass, each recorded as said.
    func detectionLines(_ frame: DetectionDialogueFrame) -> [DetectionLine] {
        var lines: [DetectionLine] = []
        var state = owner.detectionDialogue
        let idle = owner.speechTimers.detectionIdleWait
        DetectionDialogueCore.pass(frame, idleWait: idle, state: &state) { request in
            guard
                let selection = owner.runtime?.topics(
                    subtype: request.subtype.code, speaker: request.speaker
                ),
                let info = owner.sayAlone(selection, speaker: request.speaker)
            else { return false }
            lines.append(DetectionLine(info: info, request: request))
            return true
        }
        owner.detectionDialogue = state
        return lines
    }
}
