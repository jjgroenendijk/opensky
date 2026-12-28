// The actions of one scene's playback. An action on an empty alias is done at
// once, as the Creation Kit says of dead or disabled actors. A package action is
// done when its package reaches its Done state, and a line when its voice file ends
// (<https://ck.uesp.net/wiki/Category:Scenes>, "Completing a Phase"). A looping line
// repeats after a pause between its minimum and maximum until its end phase ends
// (<https://ck.uesp.net/wiki/Scenes_Tab>).

import Foundation
import OpenSkyDialogueInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyQuestsInterface

@MainActor
extension SceneRuntime.Playback {
    mutating func start(_ index: UInt32, _ action: SceneAction) {
        note(.actionStarted(index))
        switch action.payload {
        case let .timer(seconds):
            // The timer counts the frame it starts in.
            state.run(SceneActionProgress(
                action: index, startedAt: runtime.now - runtime.pendingLines.frameSeconds,
                duration: seconds ?? 0
            ))
        case let .dialogue(dialogue):
            guard let speaker = availableActor(index, action) else { return }
            let topic = entry.translation?(dialogue.topic) ?? dialogue.topic
            say(index, topic: topic, speaker: speaker, dialogue: dialogue)
        case .package:
            guard let actor = availableActor(index, action) else { return }
            guard runtime.host?.sceneActorStatus(actor).contains(.notAnActor) != true else {
                note(.actorUnavailable(index))
                complete(index)
                return
            }
            note(.packageStarted(index, actor: actor))
            run(index, duration: nil)
        case .unknown:
            note(.unsupportedAction(index, type: action.type))
            complete(index)
        }
    }

    /// Nil completes the action at once: an empty alias, a dead actor, or an
    /// optional actor that another scene holds.
    private mutating func availableActor(_ index: UInt32, _ action: SceneAction) -> ReferenceKey? {
        guard let actor = actor(of: action) else {
            note(.emptyAlias(index))
            complete(index)
            return nil
        }
        guard isAvailable(actor, alias: action.aliasID) else {
            note(.actorUnavailable(index))
            complete(index)
            return nil
        }
        return actor
    }

    private func owner(_ index: UInt32) -> ScenePackageOwner {
        ScenePackageOwner(scene: entry.formID, action: index)
    }

    /// The player with action flag 0x20000, else the reference of the `HTID` alias.
    private func lookTarget(of dialogue: SceneDialogue, flags: UInt32) -> ReferenceKey? {
        if flags & SceneAction.headtrackPlayerFlag != 0 {
            return .player
        }
        guard let alias = dialogue.headtrackAliasID, alias >= 0, let quest = entry.quest else {
            return nil
        }
        return runtime.dialogue.aliases.reference(alias: UInt32(alias), in: quest)
    }

    private mutating func say(
        _ index: UInt32, topic id: FormID?, speaker: ReferenceKey, dialogue action: SceneDialogue
    ) {
        let flags = scene.actions[Int(index)].flags ?? 0
        let dialogue = runtime.dialogue
        guard
            let topic = id.flatMap({ dialogue.dialogue.topic($0) }),
            let offer = dialogue.selectTopics([topic], speaker: speaker).offers.first,
            attempt({ try dialogue.pick(offer.info, speaker: speaker) }) != nil
        else {
            note(.noLine(index))
            complete(index)
            return
        }
        var line = SceneLine(speaker: speaker, topic: topic.formID, info: offer.info)
        line.lookAt = lookTarget(of: action, flags: flags)
        line.facesTarget = flags & SceneAction.faceTargetFlag != 0
        line.checksVoiceRange = scene.flags.contains(.interruptible)
        run(index, duration: nil)
        runtime.pendingLines.lines[owner(index)] = line
        startLineClock(index)
        if runtime.pendingLines.lines[owner(index)] != nil {
            note(.voiceLoading(index))
        }
    }

    /// False while a speaker that still talks with the player turns to the player first. The
    /// wait has no limit.
    private mutating func speakerFaces(_ index: UInt32, _ line: SceneLine) -> Bool {
        let lines = runtime.pendingLines
        guard
            line.facesTarget,
            runtime.host?.sceneSpeakerFacesPlayer(line.speaker) == false
        else {
            lines.turningLines.remove(owner(index))
            return true
        }
        if lines.turningLines.insert(owner(index)).inserted {
            note(.turningToPlayer(index))
        }
        return false
    }

    /// Starts the line's clock once its length is known, so the next line starts
    /// when this one ends: no overlap and no gap.
    private mutating func startLineClock(_ index: UInt32) {
        guard var line = runtime.pendingLines.lines[owner(index)] else {
            complete(index)
            return
        }
        guard speakerFaces(index, line) else { return }
        let seconds: Float? = if
            let host = runtime.host,
            let info = runtime.dialogue.dialogue.info(line.info)
        {
            line.checksVoiceRange && !host.isInVoiceRange(of: info, speaker: line.speaker)
                ? 0 : host.lineDuration(of: info, speaker: line.speaker)
        } else {
            SceneRuntime.defaultLineDuration
        }
        guard let seconds else { return }
        runtime.pendingLines.lines[owner(index)] = nil
        line.seconds = seconds
        note(.line(line))
        let pause = loopPause(scene.actions[Int(index)])
        runtime.pendingLines.loopPauses[owner(index)] = pause
        run(index, duration: seconds + pause)
    }

    /// The pause a looping dialogue action waits after each line, or 0.
    private func loopPause(_ action: SceneAction) -> Float {
        guard
            Self.isLooping(action),
            case let .dialogue(dialogue) = action.payload else { return 0 }
        let low = max(0, dialogue.loopingMin ?? 0)
        let high = max(low, dialogue.loopingMax ?? low)
        return max(0, runtime.loopPause(low ... high))
    }

    static func isLooping(_ action: SceneAction) -> Bool {
        guard case .dialogue = action.payload else { return false }
        return (action.flags ?? 0) & SceneAction.loopingFlag != 0
    }

    func actor(of action: SceneAction) -> ReferenceKey? {
        guard let alias = action.aliasID, alias >= 0, let quest = entry.quest else {
            return nil
        }
        return runtime.dialogue.aliases.reference(alias: UInt32(alias), in: quest)
    }

    private mutating func run(_ index: UInt32, duration: Float?) {
        state.run(SceneActionProgress(action: index, startedAt: runtime.now, duration: duration))
    }

    mutating func complete(_ index: UInt32) {
        runtime.pendingLines.lines[owner(index)] = nil
        state.complete(index)
        note(.actionCompleted(index))
    }

    /// Hands a package actor back to its schedule and drops a waiting line.
    mutating func releaseAction(_ index: UInt32) {
        runtime.pendingLines.lines[owner(index)] = nil
        let action = scene.actions[Int(index)]
        guard case .package = action.payload, let actor = actor(of: action) else { return }
        runtime.host?.releaseScenePackages(actor: actor, owner: owner(index))
    }

    /// Starts every action whose range covers the phase and that has not started. One whose
    /// actor talks to the player waits for a later frame of the phase.
    /// - Returns: the actions that ended at their start.
    mutating func startActions() -> Set<UInt32> {
        var ended: Set<UInt32> = []
        for (offset, action) in scene.actions.enumerated()
            where (action.startPhase ?? 0) <= state.phase && Self.endPhase(action) >= state.phase
        {
            let index = UInt32(offset)
            guard
                !state.isRunning(index), !state.completed.contains(index),
                !isTalkingToPlayer(action)
            else { continue }
            start(index, action)
            if !state.isRunning(index) {
                ended.insert(index)
            }
        }
        return ended
    }

    /// Stops the actions that run past their last phase, and hands back the actors that
    /// a done package of an earlier phase still held.
    mutating func stopPastActions() {
        for index in state.running.map(\.action) where isPast(index) {
            releaseAction(index)
            state.cut(index)
        }
        for index in state.completed where isPast(index) {
            releaseAction(index)
        }
    }

    private func isPast(_ index: UInt32) -> Bool {
        Self.endPhase(scene.actions[Int(index)]) < state.phase
    }

    /// The player talks to the actor of `action`, so this frame skips it.
    func isTalkingToPlayer(_ action: SceneAction) -> Bool {
        guard let actor = actor(of: action) else { return false }
        return runtime.host?.sceneActorStatus(actor).contains(.inPlayerDialogue) == true
    }

    /// One update of every running action. `earlier` ran before this frame; of the ones
    /// that started in it, only packages and timers get an update.
    mutating func updateActions(_ earlier: [UInt32]) {
        holdLoadedPackages()
        restartReplacedPackages()
        for progress in state.running {
            let index = progress.action
            let action = scene.actions[Int(index)]
            guard !isTalkingToPlayer(action) else {
                holdClock(progress)
                continue
            }
            if earlier.contains(index), endsWithItsActor(progress) {
                complete(index)
            } else if progress.duration == nil {
                checkWaiting(index, isNew: !earlier.contains(index))
            } else if case .timer = action.payload {
                updateTimer(progress)
            } else if earlier.contains(index), progress.isDone(at: runtime.now) {
                complete(index)
                repeatIfLooping(index)
            }
        }
    }

    /// A done action keeps its package on the actor, so a load gives it back without starting
    /// the action again.
    private mutating func holdLoadedPackages() {
        for index in state.unheld {
            guard
                !isPast(index),
                case let .package(packages) = scene.actions[Int(index)].payload,
                let actor = actor(of: scene.actions[Int(index)]), let host = runtime.host,
                isAvailable(actor, alias: scene.actions[Int(index)].aliasID)
            else {
                state.hold(index)
                continue
            }
            let translated = packages.map { entry.translation?($0) ?? $0 }
            let progress = host.runScenePackages(translated, actor: actor, owner: owner(index))
            if progress != .notSimulated {
                state.hold(index)
            }
        }
    }

    /// A done package action runs again once something replaced its package
    /// (docs/skyrim/dialogue/scene-package-actions.md).
    private mutating func restartReplacedPackages() {
        for index in state.completed {
            let action = scene.actions[Int(index)]
            guard
                case .package = action.payload, let actor = actor(of: action), isAvailable(
                    actor,
                    alias: action.aliasID
                ),
                !isTalkingToPlayer(action),
                runtime.host?.scenePackagesWereReplaced(actor: actor, owner: owner(index)) == true
            else { continue }
            state.reopen(index)
            start(index, action)
        }
    }

    /// A running package is done once its actor is dead or disabled, and a line that is being
    /// said once its actor is dead. A line that has not started has no such test.
    private func endsWithItsActor(_ progress: SceneActionProgress) -> Bool {
        let action = scene.actions[Int(progress.action)]
        let ends: SceneActorStatus
        switch action.payload {
        case .package: ends = [.dead, .disabled]
        case .dialogue where progress.duration != nil: ends = .dead
        case .dialogue, .timer, .unknown: return false
        }
        return actor(of: action).flatMap { runtime.host?.sceneActorStatus($0) }?
            .isDisjoint(with: ends) == false
    }

    /// The clock of a skipped action stands still for the frame. A line goes on, but not the
    /// pause after a looping one.
    private mutating func holdClock(_ progress: SceneActionProgress) {
        var held = runtime.pendingLines.frameSeconds
        if case .dialogue = scene.actions[Int(progress.action)].payload {
            let loop = runtime.pendingLines.loopPauses[owner(progress.action)] ?? 0
            guard let duration = progress.duration, loop > 0 else { return }
            let lineEnd = progress.startedAt + Double(duration - loop)
            held = min(held, max(runtime.now - lineEnd, 0))
        }
        guard progress.duration != nil, held > 0 else { return }
        state.run(progress.shifted(by: held))
    }

    /// A timer whose time is up is done in the next frame.
    private mutating func updateTimer(_ progress: SceneActionProgress) {
        if progress.isUp {
            complete(progress.action)
        } else if progress.isDone(at: runtime.now) {
            var up = progress
            up.isUp = true
            state.run(up)
        }
    }

    /// Says a looping line again while its action's phases last. It never holds its phase.
    private mutating func repeatIfLooping(_ index: UInt32) {
        let action = scene.actions[Int(index)]
        guard
            Self.isLooping(action), state.phase <= Self.endPhase(action),
            case let .dialogue(dialogue) = action.payload,
            let speaker = actor(of: action), isAvailable(speaker, alias: action.aliasID)
        else { return }
        let topic = entry.translation?(dialogue.topic) ?? dialogue.topic
        say(index, topic: topic, speaker: speaker, dialogue: dialogue)
    }

    /// An action with no clock waits on its package or on its voice file.
    private mutating func checkWaiting(_ index: UInt32, isNew: Bool) {
        let action = scene.actions[Int(index)]
        switch action.payload {
        case .package: checkPackage(index, action)
        case .dialogue where !isNew: startLineClock(index)
        default: break
        }
    }

    private mutating func checkPackage(_ index: UInt32, _ action: SceneAction) {
        guard case let .package(packages) = action.payload, let actor = actor(of: action) else {
            complete(index)
            return
        }
        guard let host = runtime.host else { return }
        let translated = packages.map { entry.translation?($0) ?? $0 }
        let progress = host.runScenePackages(translated, actor: actor, owner: owner(index))
        guard progress == .done else { return }
        note(.packageDone(index))
        complete(index)
    }
}
