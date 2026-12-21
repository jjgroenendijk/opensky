// The actor behaviour flags of a scene. The game tests them when something happens to an
// actor, so playback compares each held actor with the last frame
// (docs/skyrim/dialogue/scenes.md#actor-behaviour-flags).

import OpenSkyDialogueInterface
import OpenSkyFormatsESM
import OpenSkyWorldState

@MainActor
extension SceneRuntime.Playback {
    /// Tests the actors as the scene takes them.
    mutating func joinActors() {
        guard let host = runtime.host else { return }
        var statuses: [ReferenceKey: SceneActorStatus] = [:]
        for (actor, reference) in runtime.filledActors(of: entry) {
            let status = host.sceneActorStatus(reference)
            statuses[reference] = status
            join(actor, status: status)
        }
        runtime.pendingLines.statuses[entry.formID] = statuses
    }

    /// Finds what began and what ended for each held actor since the last frame. After a
    /// load the first frame only looks.
    mutating func applyActorEvents() {
        guard let host = runtime.host else { return }
        let known = runtime.pendingLines.statuses[entry.formID]
        var statuses: [ReferenceKey: SceneActorStatus] = [:]
        var ended = ScenePauseReasons()
        for (actor, reference) in runtime.filledActors(of: entry) {
            let status = host.sceneActorStatus(reference)
            statuses[reference] = status
            guard let known else { continue }
            guard let before = known[reference] else {
                join(actor, status: status)
                continue
            }
            for rule in SceneBehaviorRule.all {
                switch (before.contains(rule.status), status.contains(rule.status)) {
                case (false, true): happened(rule, to: actor)
                case (true, false): ended.formUnion(rule.reason ?? [])
                default: break
                }
            }
        }
        runtime.pendingLines.statuses[entry.formID] = statuses
        // A reason nobody holds any more ends too, as after a load.
        for rule in SceneBehaviorRule.all {
            guard let reason = rule.reason, state.pauses.contains(reason) else { continue }
            if !statuses.values.contains(where: { $0.contains(rule.status) }) {
                ended.formUnion(reason)
            }
        }
        state.pauses.subtract(ended)
        if !ended.isEmpty || entry.isConversation {
            resume()
        }
    }

    /// An actor that joins is tested for death, and for only one other state. A pause by
    /// death at the start has no effect, because the start itself lifts the pause.
    private mutating func join(_ actor: SceneActor, status: SceneActorStatus) {
        if status.contains(.dead) {
            if actor.behavior.contains(.deathEnd), !actor.behavior.contains(.deathPause) {
                end(.actorBehavior)
            }
            return
        }
        guard let rule = SceneBehaviorRule.joining.first(where: { status.contains($0.status) })
        else { return }
        happened(rule, to: actor)
    }

    /// The pause bit of a pair is tested first, so it wins over the end bit.
    private mutating func happened(_ rule: SceneBehaviorRule, to actor: SceneActor) {
        if rule.pause.map({ actor.behavior.contains($0) }) ?? true {
            state.pauses.formUnion(rule.reason ?? [])
            guard state.pausedAt == nil else { return }
            state.pausedAt = runtime.now
            note(.paused)
        } else if let endFlag = rule.end, actor.behavior.contains(endFlag) {
            end(.actorBehavior)
        }
    }

    /// Lifts the pause when no reason is left, also a pause by death. A timer keeps the time
    /// it counted, a package starts at the top of its list, and a line is left alone.
    private mutating func resume() {
        guard state.pauses.isEmpty, let pausedAt = state.pausedAt, partnersMet() else { return }
        state.pausedAt = nil
        note(.resumed)
        state.walkAwayAt = state.walkAwayAt.map { $0 + runtime.now - pausedAt }
        for progress in state.running {
            switch scene.actions[Int(progress.action)].payload {
            case .package: releaseAction(progress.action)
            case .dialogue: resumeLine(progress, pausedAt: pausedAt)
            case .timer, .unknown: state.run(progress.shifted(by: runtime.now - pausedAt))
            }
        }
    }

    /// The line went on during the pause, but the pause after a looping line did not.
    private mutating func resumeLine(_ progress: SceneActionProgress, pausedAt: Double) {
        let owner = ScenePackageOwner(scene: entry.formID, action: progress.action)
        guard
            let duration = progress.duration,
            let loop = runtime.pendingLines.loopPauses[owner], loop > 0
        else { return }
        let lineEnd = progress.startedAt + Double(duration - loop)
        let held = runtime.now - max(pausedAt, min(lineEnd, runtime.now))
        state.run(progress.shifted(by: held))
    }
}

/// One kind of actor event: the bit that pauses on it, the bit that ends on it, and the
/// mark its pause leaves.
struct SceneBehaviorRule {
    let status: SceneActorStatus
    /// Nil pauses always.
    let pause: SceneActor.Behavior?
    let end: SceneActor.Behavior?
    let reason: ScenePauseReasons?

    static let joining = [
        SceneBehaviorRule(
            status: .inCombat, pause: .combatPause, end: .combatEnd, reason: .combat
        ),
        SceneBehaviorRule(
            status: .inPlayerDialogue, pause: .dialoguePause, end: .dialogueEnd,
            reason: .dialogue
        ),
        SceneBehaviorRule(
            status: .observingCombat, pause: .observeCombatPause, end: .observeCombatEnd,
            reason: .observingCombat
        ),
        SceneBehaviorRule(
            status: .walkingToPartner, pause: nil, end: nil, reason: .walkingToPartner
        )
    ]
    static let all = [
        SceneBehaviorRule(status: .dead, pause: .deathPause, end: .deathEnd, reason: nil)
    ] + joining
}
