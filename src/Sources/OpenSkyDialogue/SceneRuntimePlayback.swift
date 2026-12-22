// One scene's step through its phases. Start and end phases are 0-based indices
// into the phase list, as the SCEN records store them. The actions are in
// `SceneRuntimePlaybackActions.swift`.

import Foundation
import OpenSkyConditions
import OpenSkyDialogueInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyQuestsInterface
import OpenSkyWorldState

@MainActor
extension SceneRuntime {
    /// Seconds a line lasts when no host says otherwise.
    static let defaultLineDuration = SceneLine.defaultSeconds

    struct Playback {
        let runtime: SceneRuntime
        let entry: CatalogScene
        var state: SceneRuntimeState
        /// Playback writes the store only when this changed, to keep cells from rebuilding.
        private let initial: SceneRuntimeState?
        var events: [SceneEvent] = []
        private var ended = false
        /// Built on the first condition, because most ticks of a waiting scene test none.
        private var builtEvaluator: ConditionEvaluator?

        init(runtime: SceneRuntime, entry: CatalogScene, state: SceneRuntimeState, isNew: Bool) {
            self.runtime = runtime
            initial = isNew ? nil : state
            self.entry = entry
            self.state = state
        }

        var evaluator: ConditionEvaluator {
            mutating get {
                if let builtEvaluator {
                    return builtEvaluator
                }
                var context = runtime.dialogue.context
                context.subject = .player
                context.target = nil
                context.aliasQuest = entry.quest
                context.formIDTranslation = entry.translation
                let evaluator = ConditionEvaluator(context: context, tally: ConditionTally())
                builtEvaluator = evaluator
                return evaluator
            }
            set { builtEvaluator = newValue }
        }

        var scene: Scene {
            entry.scene
        }

        mutating func note(_ step: SceneStep) {
            events.append(SceneEvent(scene: entry.formID, step: step))
        }

        // MARK: - The two passes of one frame

        /// The first pass: the actors' events, the start of a waiting scene, the end of
        /// the start pause, and the final stop.
        mutating func startPass() {
            if state.stage != .waiting, state.stage != .ending {
                applyActorEvents()
            }
            switch state.stage {
            case .waiting:
                let mayBegin = conversationMayBegin()
                // Also a conversation whose turn has not come frees its actors.
                guard state.stage == .waiting, claimActors(), mayBegin else { return }
                hold()
            case .held:
                guard fragmentsReturned(), pairIsReady() else { return }
                state.stage = .conditions
                if state.pauses.isEmpty {
                    state.pausedAt = nil
                }
            case .ending:
                guard fragmentsReturned() else { return }
                finalStop()
            case .conditions, .entering, .entered, .running, .leaving: break
            }
        }

        /// The second pass: at most one step of the phase. A paused scene does none.
        mutating func phasePass() {
            guard !ended, state.pausedAt == nil else { return }
            switch state.stage {
            case .conditions: testPhase()
            case .entering:
                guard fragmentsReturned() else { return }
                state.stage = .entered
            case .entered:
                state.stage = .running
                runActions(isFirst: true)
            case .running: runActions(isFirst: false)
            case .leaving:
                guard fragmentsReturned() else { return }
                state.phase += 1
                state.stage = .conditions
            case .waiting, .held, .ending: break
            }
        }

        private mutating func hold() {
            state.stage = .held
            runFragment(slot: 0x01)
            joinActors()
            beginConversation()
        }

        /// A phase whose start conditions fail is skipped and costs this one frame.
        private mutating func testPhase() {
            let index = state.phase
            guard Int(index) < scene.phases.count else {
                finishPhases()
                return
            }
            guard evaluator.evaluate(scene.phases[Int(index)].startConditions).isTrue else {
                note(.phaseSkipped(index))
                state.phase += 1
                return
            }
            note(.phaseStarted(index))
            state.stage = .entering
            runPhaseFragments(index, flag: 0x01)
        }

        /// After the last phase: the scene plays again from phase 1, or ends.
        private mutating func finishPhases() {
            guard walkAwayDone() else { return }
            guard
                scene.flags.contains(.repeatConditionsWhileTrue),
                evaluator.evaluate(scene.conditions).isTrue
            else {
                end(.finished)
                return
            }
            note(.repeated)
            releaseActions()
            state = SceneRuntimeState(stage: .conditions)
        }

        /// The action step. An end that comes in this frame is seen in the next one, but
        /// an action that ends at its start is seen at once.
        private mutating func runActions(isFirst: Bool) {
            var seen = Set(state.completed)
            let earlier = state.running.map(\.action)
            if isFirst {
                stopPastActions()
            }
            // In a later frame this starts the actions whose actor talked to the player.
            seen.formUnion(startActions())
            updateActions(earlier)
            guard let byConditions = phaseDone(seen: seen) else { return }
            note(.phaseCompleted(state.phase, byConditions: byConditions))
            state.stage = .leaving
            runPhaseFragments(state.phase, flag: 0x02)
        }

        /// Nil while the current phase waits, else whether its conditions ended it.
        /// A phase with completion conditions ends only on them, whatever its actions do.
        private mutating func phaseDone(seen: Set<UInt32>) -> Bool? {
            let index = state.phase
            let phase = scene.phases[Int(index)]
            guard phase.completionConditions.isEmpty else {
                return evaluator.evaluate(phase.completionConditions).isTrue ? true : nil
            }
            let holding = scene.actions.indices.contains { offset in
                let action = scene.actions[offset]
                let id = UInt32(offset)
                return Self.endPhase(action) == index && !Self.isLooping(action)
                    && (state.isRunning(id) || state.completed.contains(id))
                    && !seen.contains(id) && !isTalkingToPlayer(action)
            }
            return holding ? nil : false
        }

        static func endPhase(_ action: SceneAction) -> UInt32 {
            action.endPhase ?? action.startPhase ?? 0
        }

        /// Sends the end fragment. The final stop comes in the next frame.
        mutating func end(_ reason: SceneEndReason) {
            guard !ended, state.stage != .ending else { return }
            runtime.pendingLines.endReasons[entry.formID] = reason
            note(.ending(reason))
            state.stage = .ending
            runFragment(slot: 0x02)
        }

        /// Ends a scene whose quest no longer runs, in one step.
        mutating func endAtOnce(_ reason: SceneEndReason) {
            if state.stage != .ending {
                runFragment(slot: 0x02)
            }
            runtime.pendingLines.endReasons[entry.formID] = reason
            finalStop()
        }

        /// Releases the actors, then tests the "stop quest on end" flag.
        private mutating func finalStop() {
            let reason = runtime.pendingLines.endReasons[entry.formID] ?? .stopped
            ended = true
            releaseActions()
            endConversation()
            note(.ended(reason))
            if
                reason != .questStopped, scene.flags.contains(.stopQuestOnEnd),
                let quest = entry.quest
            {
                runtime.host?.stopQuest(quest)
            }
        }

        private mutating func releaseActions() {
            for action in Set(state.running.map(\.action) + state.completed).sorted() {
                releaseAction(action)
            }
        }

        /// Writes the state back, or drops it when the scene ended.
        func finish() -> [SceneEvent] {
            if ended {
                runtime.store.reset(.scene, for: entry.key)
                runtime.pendingLines.forget(entry.formID)
            } else if state != initial {
                runtime.store.set(state, for: entry.key)
            }
            return events
        }

        /// A step with a fragment holds the scene until the script returns. A step without
        /// one is answered at once.
        private func fragmentsReturned() -> Bool {
            let lines = runtime.pendingLines
            guard let sent = lines.sentFragments[entry.formID] else { return true }
            let waits = sent.contains {
                runtime.fragments?.isSceneFragmentRunning(
                    key: entry.key, scriptName: $0.scriptName, functionName: $0.functionName
                ) == true
            }
            guard !waits else { return false }
            lines.sentFragments[entry.formID] = nil
            return true
        }

        /// Begin is slot 0x01 and end 0x02 in the VMAD SCEN tail.
        mutating func runFragment(slot: UInt32) {
            guard let section = scene.scriptData.recordFragments else { return }
            for fragment in section.fragments where fragment.slot == slot {
                let function = fragment.functionName
                dispatch(script: fragment.scriptName, section: section, function: function)
            }
        }

        private mutating func runPhaseFragments(_ phase: UInt32, flag: UInt8) {
            guard let section = scene.scriptData.recordFragments else { return }
            for fragment in section.phaseFragments
                where fragment.phaseIndex == phase && fragment.phaseFlag & flag != 0
            {
                let function = fragment.functionName
                dispatch(script: fragment.scriptName, section: section, function: function)
            }
        }

        private mutating func dispatch(
            script: String,
            section: RecordFragmentSection,
            function: String
        ) {
            let name = script.isEmpty ? section.fileName : script
            let ran = runtime.fragments?.runSceneFragment(
                of: scene, key: entry.key, scriptName: name, functionName: function
            ) ?? false
            runtime.pendingLines.sentFragments[entry.formID, default: []].append(
                SceneSentFragment(scriptName: name, functionName: function)
            )
            note(ran ? .fragment(function) : .fragmentUnrun(function))
        }
    }
}
