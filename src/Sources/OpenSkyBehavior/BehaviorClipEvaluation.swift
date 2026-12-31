// `hkbClipGenerator` evaluation: local time, playback modes, triggers and root motion.
// Times are inside the crop window; `m_enforcedDuration` and `m_playbackSpeed` scale it.
// Triggers come from `hkbClipTriggerArray` and from the animation's
// `hkaAnnotationTrack`s. Vanilla footsteps (`FootLeft`, `FootRight`) are annotations
// with empty `m_triggers`, so both sources fire through one crossing test.

import Foundation
public import OpenSkyFormatsAnimation
import OpenSkyGameData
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

    private init(length: Float) {
        start = 0
        self.length = length
    }

    /// A clip without an animation runs for this long
    /// (docs/skyrim/animation/clip-loading.md#a-clip-without-an-animation).
    static let empty = BehaviorClipWindow(length: 0.01333)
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
        let hold = hold(for: generator, at: target)
        guard let loaded = hold.clip else {
            return evaluateEmptyClip(
                generator, at: target, bound: bound,
                deltaTime: hold.isLoading && graph.nodeMemory.syncTrackPrefix != nil
                    ? nil : deltaTime
            )
        }
        let clip = pairedView(of: loaded, named: generator.animationName)
        let window = BehaviorClipWindow(clip, generator: generator)
        guard loaded.duration > 0, window.length > 0 else { return graph.skeleton.restPose }

        var state = reachedClipState(at: target)
        let held = graph.nodeMemory.holdsSynchronizedClip
        let wasSeeded = state.hasSeeded && !state.isHeldAtStart
        let play = BehaviorClipPlay(generator: generator, clip: clip, window: window)
        seedIfNeeded(&state, play: play, bound: bound)
        state.isHeldAtStart = held && !wasSeeded
        let advance = held
            ? 0 : step(generator, bound: bound, window: window, deltaTime: deltaTime)
        let afterEnd = play.pieceAfterEnd(
            at: state.localTime, advance: advance, deltaTime: deltaTime
        )
        state.previousLocalTime = state.localTime
        var travel = advanceTime(&state, by: advance, play: play, bound: bound)
        let anchor = graph.pendingSyncAnchor.flatMap {
            graph.clipPlayback.syncPoints(of: play).time(at: $0)
        }
        let jumped = !held && applySyncPhase(
            &state, window: window, justSeeded: !wasSeeded,
            anchored: anchor.map(play.localTime(atSyncTime:))
        )
        if jumped {
            if let anchor, play.generator.countsWayBack {
                state.playsBack = anchor > window.length
            }
            let turns = travel.turns
            travel = .direct(from: state.previousLocalTime, to: state.localTime)
            travel.cyclesBefore = state.cycleCount
            travel.turns = turns
        }
        state.phase = state.localTime / window.length

        let samples = clip.samples(at: window.start + state.localTime)
        let mirror = clipMirror(for: generator)
        var pose = clipPose(clip, samples: samples, mirror: mirror)
        // A clip without a reference frame, or with its flag to ignore motion, animates in
        // place. A jump in time is not walking either.
        let frame = jumped || generator.ignoresMotion ? nil : clip.referenceFrame
        let motion = frame?.motion(
            from: window.start + (afterEnd?.start ?? state.previousLocalTime),
            to: window.start + (afterEnd?.end ?? state.localTime),
            loops: travel.loops,
            window: window.start ... window.start + window.length
        ) ?? .identity
        pose.rootMotion = mirror?.mirroring(motion) ?? motion
        if !state.isHeldAtStart {
            fireTriggers(generator) { trigger in
                travel.passes(trigger.time(in: window), acyclic: trigger.acyclic)
            }
            fireAnnotations(play, travel: travel)
        }
        graph.nodeStates[target] = state
        return pose
    }

    // MARK: - Without an animation

    /// A clip whose file has just arrived activates again and plays whole.
    private func reachedClipState(at target: HKXPointerTarget) -> BehaviorNodeState {
        let state = graph.markReached(target)
        guard state.playsEmptyClip else { return state }
        var fresh = BehaviorNodeState()
        fresh.isActivated = true
        return fresh
    }

    /// The clip `generator` holds from its activation on. One that still loads is asked for
    /// again, for a source that answers anew each time.
    private func hold(
        for generator: HKBClipGenerator, at target: HKXPointerTarget
    ) -> BehaviorClipHold {
        if let hold = graph.nodeMemory.clipHolds[target], !hold.isLoading {
            if hold.isMissing {
                graph.tally.noteUnresolvedClip(generator.animationName)
            }
            return hold
        }
        let hold = graph.clipSource.hold(
            named: generator.animationName, bindingIndex: generator.animationBindingIndex,
            priority: .needed
        )
        graph.nodeMemory.clipHolds[target] = hold
        if hold.isLoading {
            graph.isWaitingForClip = true
        } else if hold.isMissing {
            graph.tally.noteUnresolvedClip(generator.animationName)
        }
        return hold
    }

    /// A clip whose file is missing or still loads: a very short clip that sets no bone. A nil
    /// `deltaTime` is a paired clip, which does not start before its file is there.
    private func evaluateEmptyClip(
        _ generator: HKBClipGenerator, at target: HKXPointerTarget,
        bound: [String: BehaviorVariableValue], deltaTime: Float?
    ) -> BehaviorPose {
        var state = graph.markReached(target)
        guard let deltaTime, !graph.nodeMemory.holdsSynchronizedClip else {
            return graph.skeleton.unsetPose
        }
        let window = BehaviorClipWindow.empty
        state.playsEmptyClip = true
        if !state.hasSeeded {
            state.hasSeeded = true
            let start = bound.float("m_startTime", or: generator.startTime)
            state.localTime = min(max(start.isFinite ? start : 0, 0), window.length)
        }
        let advance = step(generator, bound: bound, window: window, deltaTime: deltaTime)
        if generator.mode == 0 {
            state.localTime = min(max(state.localTime + advance, 0), window.length)
            let isAtEnd = advance < 0 ? state.localTime <= 0 : state.localTime >= window.length
            if isAtEnd, !state.hasEndedEmptyClip {
                state.hasEndedEmptyClip = true
                fireTriggers(generator) { _ in 1 }
            }
        } else {
            // The clip stays at its start; only the clock of its acyclic triggers runs.
            let travel = BehaviorClipTravel.direct(
                from: state.elapsed, to: state.elapsed + advance
            )
            state.elapsed += advance
            fireTriggers(generator) { $0.acyclic ? travel.passes($0.time(in: window)) : 0 }
        }
        state.phase = state.localTime / window.length
        graph.nodeStates[target] = state
        return graph.skeleton.unsetPose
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

    /// Places a freshly activated clip at `m_startTime`. A bound start time wins: the
    /// sword swings author 0.333 but bind `attackIntroLength`, whose starting value is 0.
    private func seedIfNeeded(
        _ state: inout BehaviorNodeState,
        play: BehaviorClipPlay,
        bound: [String: BehaviorVariableValue]
    ) {
        let (window, generator) = (play.window, play.generator)
        guard !state.hasSeeded else { return }
        state.hasSeeded = true
        let start = bound.float("m_startTime", or: generator.startTime)
        state.localTime = min(max(start.isFinite ? start : 0, 0), window.length)
        state.previousLocalTime = state.localTime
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
        let start = state.localTime
        switch generator.mode {
        case 1:
            let raw = state.localTime + advance
            state.localTime = raw.truncatingRemainder(dividingBy: window.length)
            if state.localTime < 0 {
                state.localTime += window.length
            }
            let loops = Int(((raw - state.localTime) / window.length).rounded())
            var travel = loops == 0
                ? BehaviorClipTravel.direct(from: start, to: state.localTime)
                : .looped(loops, from: start, to: state.localTime, length: window.length)
            travel.cyclesBefore = state.cycleCount
            state.cycleCount += abs(loops)
            return travel
        case 2:
            let fraction = bound.float(
                "m_userControlledTimeFraction", or: generator.userControlledTimeFraction
            )
            state.localTime = min(max(fraction, 0), 1) * window.length
            return .direct(from: start, to: state.localTime)
        case 3:
            let step = BehaviorPingPongStep(
                from: state.localTime, playsBack: state.playsBack, advance: advance,
                length: window.length
            )
            state.localTime = step.time
            state.playsBack = step.playsBack
            state.cycleCount += step.turns
            return BehaviorClipTravel(legs: step.legs, turns: true)
        default:
            state.localTime = min(max(state.localTime + advance, 0), window.length)
            return .direct(
                from: start, to: state.localTime, endsClip: state.localTime >= window.length
            )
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

    // MARK: - Triggers

    /// Raises every trigger as often as the update passed it.
    private func fireTriggers(
        _ generator: HKBClipGenerator, passes: (HKBClipTrigger) -> Int
    ) {
        guard
            let arrayTarget = generator.triggers,
            let array = graph.object(at: arrayTarget, as: HKBClipTriggerArray.self)
        else {
            return
        }
        graph.markReached(arrayTarget)
        for trigger in array.triggers {
            for _ in 0 ..< passes(trigger) {
                raise(trigger)
            }
        }
    }

    private func raise(_ trigger: HKBClipTrigger) {
        let payload = graph.payload(at: trigger.event.payload)
        guard let prefix = graph.nodeMemory.syncTrackPrefix else {
            raiseUnlessSilent(id: trigger.event.id, payload: payload)
            return
        }
        if let name = graph.events.name(at: trigger.event.id) {
            raiseSynchronized(name, prefix: prefix, payload: payload)
        }
    }

    private func raiseUnlessSilent(id: Int, payload: String? = nil) {
        guard !graph.events.silentIDs.contains(id) else { return }
        graph.events.raise(id: id, payload: payload)
    }

    /// Inside a synchronized clip only this actor's half reaches the graph: an event with
    /// the half's prefix is raised without it, `PairEnd` passes, and any other is dropped.
    /// See docs/skyrim/animation/paired-animations.md#whose-event-is-it.
    private func raiseSynchronized(_ name: String, prefix: String, payload: String?) {
        guard
            let own = SynchronizedClipEvents.ownEvent(
                name, prefix: prefix, declares: { graph.events.declaresExactly($0) }
            ),
            let id = graph.events.index(of: own)
        else { return }
        raiseUnlessSilent(id: id, payload: payload)
    }

    /// The game's match of an annotation against the clip's own graph: the whole text, or
    /// else the part before the first dot with the rest as its payload, which also reaches
    /// the listeners through `unboundEvents` with its whole text. Any other name is dropped,
    /// and kept in `unmatchedAnnotations`.
    private func raiseAnnotation(_ text: String, clipGenerator: String) {
        if let id = graph.events.index(of: text) {
            raiseUnlessSilent(id: id)
            return
        }
        guard let dot = text.firstIndex(of: ".") else {
            noteUnmatched(text, clipGenerator: clipGenerator)
            return
        }
        let head = String(text[..<dot])
        let payload = String(text[text.index(after: dot)...])
        guard let id = graph.events.index(of: head) else {
            noteUnmatched(text, clipGenerator: clipGenerator)
            return
        }
        guard !graph.events.silentIDs.contains(id), !graph.events.isMuted else { return }
        graph.events.raise(id: id, payload: payload)
        graph.unboundEvents.append(text)
    }

    private func noteUnmatched(_ text: String, clipGenerator: String) {
        guard !graph.events.isMuted else { return }
        graph.unmatchedAnnotations.append(BehaviorUnmatchedEvent(
            clipGenerator: clipGenerator, name: text, graph: graph.graphName ?? ""
        ))
    }

    private func clipPose(
        _ clip: any BehaviorClip, samples: [HKABoneTransformSample], mirror: BehaviorMirror?
    ) -> BehaviorPose {
        let base = clip.isAdditive
            ? BehaviorPoseMath.unchanged(boneCount: graph.skeleton.referencePose.count).bones
            : graph.skeleton.referencePose
        let samples = mirror?.mirroring(samples, isAdditive: clip.isAdditive) ?? samples
        var pose = BehaviorPose(
            bones: BehaviorPoseMath.applying(samples, to: base), isAdditive: clip.isAdditive
        )
        pose.unset = .missing(from: samples, count: base.count)
        return pose
    }

    /// Raises each clip annotation the update stepped over, by name, measured from the
    /// window start (`raiseAnnotation`).
    private func fireAnnotations(_ play: BehaviorClipPlay, travel: BehaviorClipTravel) {
        let (clip, window) = (play.clip, play.window)
        let clipGenerator = play.generator.node.name ?? ""
        guard !graph.nodeMemory.mutesClipAnnotations, !play.generator.skipsAnnotations else {
            return
        }
        for annotation in clip.annotations {
            let at = annotation.time - window.start
            for _ in 0 ..< travel.passes(at) {
                if let prefix = graph.nodeMemory.syncTrackPrefix {
                    raiseSynchronized(annotation.text, prefix: prefix, payload: nil)
                } else {
                    raiseAnnotation(annotation.text, clipGenerator: clipGenerator)
                }
            }
        }
    }
}

nonisolated extension HKBClipGenerator {
    /// A ping-pong clip counts as twice as long for synchronization, without flag 0x2.
    var countsWayBack: Bool {
        mode == 3 && flags & 0x2 == 0
    }
}

nonisolated extension HKBClipTrigger {
    /// The trigger's time in `window`. An offset from the end is negative, so it is added:
    /// `MT_JumpLand` has `JumpLandEnd` at -0.8.
    func time(in window: BehaviorClipWindow) -> Float {
        relativeToEndOfClip ? window.length + localTime : localTime
    }
}

/// One clip generator's clip, and the part of it that plays.
nonisolated struct BehaviorClipPlay {
    let generator: HKBClipGenerator
    let clip: any BehaviorClip
    let window: BehaviorClipWindow

    /// The length the sync points count in.
    var syncLength: Float {
        generator.countsWayBack ? 2 * window.length : window.length
    }

    /// Past the window's end, a ping-pong clip is on its way back.
    func localTime(atSyncTime time: Float) -> Float {
        time > window.length && generator.countsWayBack ? syncLength - time : time
    }

    /// The piece whose travel an ended play-once clip repeats, as long as the update and at the
    /// clip's own speed (docs/skyrim/animation/behavior-clips.md#clip-triggers-and-annotations).
    func pieceAfterEnd(at time: Float, advance: Float, deltaTime: Float) -> BehaviorClipLeg? {
        guard generator.mode == 0, generator.continuesMotion, advance != 0 else { return nil }
        let piece = min(max(deltaTime, 0), window.length)
        if advance > 0 {
            guard time >= window.length else { return nil }
            return BehaviorClipLeg(start: window.length - piece, end: window.length)
        }
        return time <= 0 ? BehaviorClipLeg(start: piece, end: 0) : nil
    }
}
