// `hkbClipGenerator` evaluation: local time, playback modes, triggers and root motion.
// Times are inside the crop window; `m_enforcedDuration` and `m_playbackSpeed` scale it.
// Triggers come from `hkbClipTriggerArray` and from the animation's
// `hkaAnnotationTrack`s. Vanilla footsteps (`FootLeft`, `FootRight`) are annotations
// with empty `m_triggers`, so both sources fire through one crossing test.

import Foundation
public import OpenSkyFormatsAnimation
import simd

/// The playing part of a clip, in animation-local seconds.
nonisolated struct BehaviorClipWindow {
    let start: Float
    let length: Float

    init(_ clip: any BehaviorClip, generator: HKBClipGenerator) {
        let duration = max(clip.duration, 0)
        let cropStart = min(max(generator.cropStartAmountLocalTime, 0), duration)
        let cropEnd = min(max(generator.cropEndAmountLocalTime, 0), duration)
        start = cropStart
        length = max(duration - cropStart - cropEnd, 0)
    }
}

nonisolated extension BehaviorGraphInstance.Clips {
    /// The phase gap, as a fraction of the clip, below which a synced clip keeps its time.
    static let syncPhaseTolerance: Float = 0.002

    /// Advances one clip generator and returns its pose.
    func evaluateClip(
        _ generator: HKBClipGenerator,
        at target: HKXPointerTarget,
        bound: [String: BehaviorVariableValue],
        deltaTime: Float
    ) -> BehaviorPose {
        guard
            let clip = graph.clip(
                named: generator.animationName,
                bindingIndex: generator.animationBindingIndex
            ),
            clip.duration > 0
        else {
            return graph.skeleton.restPose
        }
        let window = BehaviorClipWindow(clip, generator: generator)
        guard window.length > 0 else { return graph.skeleton.restPose }

        var state = graph.markReached(target)
        let held = graph.nodeMemory.holdsSynchronizedClip
        let wasSeeded = state.hasSeeded && !state.isHeldAtStart
        let play = BehaviorClipPlay(generator: generator, clip: clip, window: window)
        seedIfNeeded(&state, play: play, bound: bound)
        state.isHeldAtStart = held && !wasSeeded
        let advance = held
            ? 0 : step(generator, bound: bound, window: window, deltaTime: deltaTime)
        state.previousLocalTime = state.localTime
        var travel = advanceTime(&state, by: advance, play: play, bound: bound)
        let jumped = !held && applySyncPhase(
            &state, window: window, justSeeded: !wasSeeded,
            anchored: graph.pendingSyncAnchor.flatMap {
                graph.clipPlayback.syncPoints(of: clip, window: window).time(at: $0)
            }
        )
        if jumped {
            travel = .direct
        }
        let crossing = BehaviorClipCrossing(
            travel: travel, jumped: jumped, justSeeded: !wasSeeded
        )
        state.phase = state.localTime / window.length

        let samples = clip.samples(at: window.start + state.localTime)
        let mirror = clipMirror(for: generator)
        var pose = clipPose(clip, samples: samples, mirror: mirror)
        let motion = clip.referenceFrame.map { frame in
            jumped ? .identity : frame.motion(
                from: window.start + state.previousLocalTime,
                to: window.start + state.localTime,
                wrapped: crossing.wrapped,
                window: window.start ... window.start + window.length
            )
        } ?? rootMotion(&state, clip: clip, samples: samples, crossing: crossing)
        pose.rootMotion = mirror?.mirroring(motion) ?? motion
        if !state.isHeldAtStart {
            fireTriggers(generator, state: state, window: window, crossing: crossing)
            fireAnnotations(play, state: state, crossing: crossing)
        }
        graph.nodeStates[target] = state
        return pose
    }

    // MARK: - Time

    /// Seconds the clip advances this update, before looping is applied.
    private func step(
        _ generator: HKBClipGenerator,
        bound: [String: BehaviorVariableValue],
        window: BehaviorClipWindow,
        deltaTime: Float
    ) -> Float {
        let speed = Self.playbackSpeed(bound.float("m_playbackSpeed", or: generator.playbackSpeed))
        let enforced = bound.float("m_enforcedDuration", or: generator.enforcedDuration)
        let scale = enforced > 0 ? window.length / enforced : 1
        let advance = deltaTime * speed * scale
        return advance.isFinite ? advance : 0
    }

    /// A speed this close to 0 runs at the smallest speed instead, backwards at 0 itself.
    static func playbackSpeed(_ speed: Float) -> Float {
        guard abs(speed) < 0.001 else { return speed }
        return speed <= 0 ? -0.001 : 0.001
    }

    /// The character's mirror when `generator` plays mirrored, tallied when there is none.
    private func clipMirror(for generator: HKBClipGenerator) -> BehaviorMirror? {
        guard generator.flags & 0x4 != 0 else { return nil }
        if graph.mirror == nil {
            graph.tally.note(.clipMirrored)
        }
        return graph.mirror
    }

    /// Places a freshly activated clip at `m_startTime` and records the root
    /// bone at both window edges, so a wrap can report the travel across the
    /// seam without sampling twice every update. A bound start time wins: the
    /// sword swings author 0.333 but bind `attackIntroLength`, whose starting value is 0.
    private func seedIfNeeded(
        _ state: inout BehaviorNodeState,
        play: BehaviorClipPlay,
        bound: [String: BehaviorVariableValue]
    ) {
        let (clip, window, generator) = (play.clip, play.window, play.generator)
        // Keyed on `hasSeeded` rather than on a sampled root pose, because a
        // clip that animates no root bone would otherwise reseed every update
        // and never advance.
        guard !state.hasSeeded else { return }
        state.hasSeeded = true
        let start = bound.float("m_startTime", or: generator.startTime)
        state.localTime = min(max(start.isFinite ? start : 0, 0), window.length)
        state.previousLocalTime = state.localTime
        state.windowStartRootPose = rootPose(of: clip.samples(at: window.start))
        state.windowEndRootPose = rootPose(
            of: clip.samples(at: window.start + window.length)
        )
        state.previousRootPose = rootPose(
            of: clip.samples(at: window.start + state.localTime)
        )
    }

    /// Applies `advance` under the generator's playback mode, and returns the way the clip
    /// took to its new time.
    private func advanceTime(
        _ state: inout BehaviorNodeState,
        by advance: Float,
        play: BehaviorClipPlay,
        bound: [String: BehaviorVariableValue]
    ) -> BehaviorClipTravel {
        let (window, generator) = (play.window, play.generator)
        switch generator.mode {
        case 1:
            let raw = state.localTime + advance
            state.localTime = raw.truncatingRemainder(dividingBy: window.length)
            if state.localTime < 0 {
                state.localTime += window.length
            }
            let wrapped = raw >= window.length || raw < 0
            if wrapped {
                state.cycleCount += 1
            }
            return wrapped ? .wrapped : .direct
        case 2:
            let fraction = bound.float(
                "m_userControlledTimeFraction", or: generator.userControlledTimeFraction
            )
            state.localTime = min(max(fraction, 0), 1) * window.length
            return .direct
        case 3:
            let step = BehaviorPingPongStep(
                from: state.localTime, playsBack: state.playsBack, advance: advance,
                length: window.length
            )
            state.localTime = step.time
            state.playsBack = step.playsBack
            state.cycleCount += step.turns
            return .turned(step.legs)
        default:
            state.localTime = min(max(state.localTime + advance, 0), window.length)
            return .direct
        }
    }

    // MARK: - Synchronization

    /// Forces the clip onto a published phase and reports whether it moved. A sync
    /// master publishes every update, keeping siblings locked; a transition publishes
    /// once, so the incoming clip then runs on its own.
    private func applySyncPhase(
        _ state: inout BehaviorNodeState,
        window: BehaviorClipWindow,
        justSeeded: Bool,
        anchored: Float? = nil
    ) -> Bool {
        guard
            let pending = graph.pendingClipPhase, pending.value.isFinite,
            !pending.seedOnly || justSeeded else { return false }
        // A follower that holds the shared sync points matches the leader's place between
        // them; one that does not follows the phase.
        let target = anchored ?? min(max(pending.value, 0), 1) * window.length
        // A synced clip that plays at the shared rate is already in step; a jump of
        // a rounding error would drop its root travel for the update.
        let gap = abs(target - state.localTime)
        guard min(gap, window.length - gap) > window.length * Self.syncPhaseTolerance else {
            return false
        }
        state.localTime = target
        return true
    }

    // MARK: - Root motion

    /// This update's root travel, or identity. A clip without `m_extractedMotion`
    /// animates in place, and differencing its root wander moved the capsule; a phase
    /// jump is not walking either. The previous root pose is still tracked.
    private func rootMotion(
        _ state: inout BehaviorNodeState,
        clip: any BehaviorClip,
        samples: [HKABoneTransformSample],
        crossing: BehaviorClipCrossing
    ) -> BehaviorRootMotion {
        let (wrapped, jumped) = (crossing.wrapped, crossing.jumped)
        guard
            let current = rootPose(of: samples),
            let previous = state.previousRootPose
        else {
            state.previousRootPose = rootPose(of: samples) ?? state.previousRootPose
            return .identity
        }
        defer { state.previousRootPose = current }
        guard clip.carriesExtractedMotion else { return .identity }
        // A reference frame that is not the even-sampled kind is approximated
        // from the root bone, and tallied.
        graph.tally.note(.clipExtractedMotionApproximated)
        guard !jumped else { return .identity }
        guard
            wrapped,
            let windowEnd = state.windowEndRootPose,
            let windowStart = state.windowStartRootPose
        else {
            return BehaviorPoseMath.rootMotion(
                from: previous, to: current, isExtracted: true
            )
        }
        return BehaviorPoseMath.concatenating(
            BehaviorPoseMath.rootMotion(from: previous, to: windowEnd, isExtracted: true),
            BehaviorPoseMath.rootMotion(from: windowStart, to: current, isExtracted: true)
        )
    }

    private func rootPose(of samples: [HKABoneTransformSample]) -> HKABonePose? {
        samples.first { $0.boneIndex == graph.skeleton.rootBoneIndex }?.pose
    }

    // MARK: - Triggers

    /// Raises every trigger the update stepped over. The interval is half open
    /// on the left, `(previous, current]`, so a trigger at exactly the window
    /// start fires on the wrap that reaches it rather than twice.
    private func fireTriggers(
        _ generator: HKBClipGenerator,
        state: BehaviorNodeState,
        window: BehaviorClipWindow,
        crossing: BehaviorClipCrossing
    ) {
        guard
            let arrayTarget = generator.triggers,
            let array = graph.object(at: arrayTarget, as: HKBClipTriggerArray.self)
        else {
            return
        }
        graph.markReached(arrayTarget)
        for trigger in array.triggers {
            guard !trigger.acyclic || state.cycleCount == 0 else { continue }
            // `m_relativeToEndOfClip` offsets are negative (`MT_JumpLand`'s
            // `JumpLandEnd` is -0.8), so add them to the window length. Subtracting
            // put the trigger past the end, and the graph never left `JumpLandState`.
            let at = trigger.relativeToEndOfClip
                ? window.length + trigger.localTime
                : trigger.localTime
            // Like an annotation, a trigger at the clip start fires on the seeding update,
            // so the bridge's `SoundPlay` at 0.0 plays.
            guard crossed(at, state: state, window: window, crossing: crossing) else {
                continue
            }
            let payload = graph.payload(at: trigger.event.payload)
            guard let prefix = graph.nodeMemory.syncTrackPrefix else {
                graph.events.raise(id: trigger.event.id, payload: payload)
                continue
            }
            if let name = graph.events.name(at: trigger.event.id) {
                raiseSynchronized(name, prefix: prefix, payload: payload)
            }
        }
    }

    /// Inside a synchronized clip only this actor's half reaches the graph: an event with
    /// the half's prefix is raised without it, `PairEnd` passes, and any other is dropped.
    /// See docs/skyrim/animation/paired-animations.md#whose-event-is-it.
    private func raiseSynchronized(_ name: String, prefix: String, payload: String?) {
        guard
            let own = SynchronizedClipEvents.ownEvent(
                name, prefix: prefix, declares: { graph.events.declaresExactly($0) }
            )
        else { return }
        graph.events.raise(named: own, payload: payload)
    }

    /// The game's match of an annotation against the clip's own graph: the whole text, or
    /// else the part before the first dot with the rest as its payload, which also reaches
    /// the listeners through `unboundEvents` with its whole text. Any other name is dropped,
    /// and kept in `unmatchedAnnotations`.
    private func raiseAnnotation(_ text: String, clipGenerator: String) {
        if graph.events.raise(named: text) {
            return
        }
        guard let dot = text.firstIndex(of: ".") else {
            noteUnmatched(text, clipGenerator: clipGenerator)
            return
        }
        let head = String(text[..<dot])
        let payload = String(text[text.index(after: dot)...])
        if graph.events.raise(named: head, payload: payload) {
            graph.unboundEvents.append(text)
        } else {
            noteUnmatched(text, clipGenerator: clipGenerator)
        }
    }

    private func noteUnmatched(_ text: String, clipGenerator: String) {
        graph.unmatchedAnnotations.append(BehaviorUnmatchedEvent(
            clipGenerator: clipGenerator, name: text, graph: graph.graphName ?? ""
        ))
    }

    /// Raises each clip annotation the update stepped over, by name, measured from the
    /// window start (`raiseAnnotation`). The seeding update is
    /// closed at its start, so `1HM_Equip.hkx`'s `BeginWeaponDraw` at 0.0 fires.
    private func clipPose(
        _ clip: any BehaviorClip, samples: [HKABoneTransformSample], mirror: BehaviorMirror?
    ) -> BehaviorPose {
        let base = clip.isAdditive
            ? BehaviorPoseMath.unchanged(boneCount: graph.skeleton.referencePose.count).bones
            : graph.skeleton.referencePose
        return BehaviorPose(
            bones: BehaviorPoseMath.applying(
                mirror?.mirroring(samples, isAdditive: clip.isAdditive) ?? samples, to: base
            ),
            isAdditive: clip.isAdditive
        )
    }

    private func fireAnnotations(
        _ play: BehaviorClipPlay, state: BehaviorNodeState, crossing: BehaviorClipCrossing
    ) {
        let (clip, window) = (play.clip, play.window)
        let clipGenerator = play.generator.node.name ?? ""
        guard !graph.nodeMemory.mutesClipAnnotations else { return }
        for annotation in clip.annotations {
            let at = annotation.time - window.start
            guard crossed(at, state: state, window: window, crossing: crossing) else {
                continue
            }
            if let prefix = graph.nodeMemory.syncTrackPrefix {
                raiseSynchronized(annotation.text, prefix: prefix, payload: nil)
            } else {
                raiseAnnotation(annotation.text, clipGenerator: clipGenerator)
            }
        }
    }

    /// True when `point` lies in the interval the update covered.
    ///
    /// The update that seeded the clip closes the interval's left edge.
    private func crossed(
        _ point: Float,
        state: BehaviorNodeState,
        window: BehaviorClipWindow,
        crossing: BehaviorClipCrossing
    ) -> Bool {
        guard point.isFinite, point >= 0, point <= window.length else { return false }
        let includingStart = crossing.justSeeded
        if case let .turned(legs) = crossing.travel {
            return legs.enumerated().contains { index, leg in
                leg.crosses(point, includingStart: includingStart && index == 0)
            }
        }
        let afterStart = includingStart
            ? point >= state.previousLocalTime
            : point > state.previousLocalTime
        guard crossing.wrapped else {
            return afterStart && point <= state.localTime
        }
        return afterStart || point <= state.localTime
    }
}

/// One clip generator's clip, and the part of it that plays.
nonisolated struct BehaviorClipPlay {
    let generator: HKBClipGenerator
    let clip: any BehaviorClip
    let window: BehaviorClipWindow
}

/// What one update's step crossed: a window edge, a sync jump, or the seeding.
nonisolated struct BehaviorClipCrossing {
    let travel: BehaviorClipTravel
    let jumped: Bool
    let justSeeded: Bool

    var wrapped: Bool {
        travel == .wrapped
    }
}

/// The way a clip took from its last time to its new one.
nonisolated enum BehaviorClipTravel: Equatable {
    /// Straight on, or a jump to a time set from outside.
    case direct
    /// Past one window edge and in again at the other.
    case wrapped
    /// A ping-pong clip's stretches, with a turn between each two.
    case turned([BehaviorClipLeg])
}
