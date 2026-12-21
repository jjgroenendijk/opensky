// The readout text of scene playback. Values in, values out.

import Foundation
public import OpenSkyDialogueInterface
import OpenSkyFormatsESM

public enum SceneCore {
    /// The characters the game assumes for a line with no response text.
    static let assumedCharacters = 20

    /// Seconds the responses take, one text each: characters x `fAIDefaultSpeechMult`,
    /// with no lower or upper limit (docs/skyrim/dialogue/scenes.md#line-length).
    public static func lineDuration(
        texts: [String?], speech: SpeechTimerSettings = .vanilla
    ) -> Float {
        let assumed = speech.readingSeconds(characters: assumedCharacters)
        guard !texts.isEmpty else { return assumed }
        return texts.reduce(0) { total, text in
            total + (text.map { speech.readingSeconds(characters: $0.count) } ?? assumed)
        }
    }

    static func playingRow(
        _ entry: CatalogScene,
        state: SceneRuntimeState
    ) -> ScenePlayingRow {
        ScenePlayingRow(
            editorID: entry.editorID,
            phase: Int(state.phase) + 1,
            phaseCount: entry.scene.phases.count,
            phaseName: entry.scene.phases.indices.contains(Int(state.phase))
                ? entry.scene.phases[Int(state.phase)].name : nil,
            runningActions: state.running.map(\.action)
        )
    }

    static func text(_ event: SceneEvent, catalog: SceneCatalog) -> String {
        let name = catalog.scene(event.scene)?.editorID ?? event.scene.description
        return "\(name): \(text(step: event.step))"
    }

    /// Phases read 1-based, as the Creation Kit numbers them.
    static func text(step: SceneStep) -> String {
        switch step {
        case .began: "began"
        case let .phaseSkipped(phase): "phase \(phase + 1) skipped"
        case let .phaseStarted(phase): "phase \(phase + 1) started"
        case let .phaseCompleted(phase, byConditions):
            "phase \(phase + 1) done by \(byConditions ? "conditions" : "actions")"
        case let .fragment(name): "fragment \(name)"
        case let .fragmentUnrun(name): "fragment \(name) not run"
        case let .ended(reason): "ended (\(text(reason: reason)))"
        default: flowText(step) ?? actionText(step)
        }
    }

    private static func flowText(_ step: SceneStep) -> String? {
        switch step {
        case .repeated: "repeated"
        case let .ending(reason): "ending (\(text(reason: reason)))"
        case .waitingForActors: "waiting for actors in another scene"
        case .paused: "paused by an actor"
        case .resumed: "resumed"
        default: nil
        }
    }

    private static func actionText(_ step: SceneStep) -> String {
        switch step {
        case let .actionStarted(action): "action \(action) started"
        case let .actionCompleted(action): "action \(action) done"
        case let .line(line): text(line: line)
        case let .voiceLoading(action): "action \(action): voice file loading"
        case let .packageStarted(action, actor): "action \(action): \(actor) runs its package"
        case let .packageDone(action): "action \(action): package done"
        case let .noLine(action): "action \(action): no line passed"
        case let .emptyAlias(action): "action \(action): actor alias empty"
        case let .actorUnavailable(action): "action \(action): actor dead or busy"
        case let .unsupportedAction(action, type): "action \(action): type \(type) not run"
        default: waitText(step)
        }
    }

    private static func waitText(_ step: SceneStep) -> String {
        switch step {
        case .waitingForConversation: "waiting for its conversation partners or its turn"
        case .waitingForPartners: "waiting for its partners to meet"
        case let .turningToListener(action): "action \(action): speaker turns to the listener"
        default: ""
        }
    }

    static func text(line: SceneLine) -> String {
        let secondsText = unsafe String(format: "%.1f s", line.seconds)
        return "\(line.speaker) says \(line.info) in topic \(line.topic) for "
            + secondsText
    }

    static func text(reason: SceneEndReason) -> String {
        switch reason {
        case .finished: "finished"
        case .stopped: "stopped"
        case .questStopped: "quest stopped"
        case .interrupted: "interrupted by another scene"
        case .actorBehavior: "ended by an actor"
        }
    }
}
