// Clip synchronization. A synced blender publishes its leader's phase to its siblings
// every update, so walk and run clips stay in step. A synced
// `hkbBlendingTransitionEffect` seeds the incoming clip's phase once. Both write
// `BehaviorGraphInstance.pendingClipPhase` (docs/skyrim/animation/behavior-clips.md).

import Foundation
public import OpenSkyFormatsAnimation
public import simd

nonisolated extension BehaviorGraphInstance.Clips {
    /// The paired clips this graph and its running referenced graphs played, as the track
    /// prefix, `|`, and the clip. A kill move's clip plays in `1hm_behavior.hkx`.
    public var pairedClipNames: [String] {
        let children = graph.referencedGraphs.values.compactMap { $0?.isActive == true ? $0 : nil }
        return Set(graph.nodeMemory.pairedClips.keys)
            .union(children.flatMap(\.clipPlayback.pairedClipNames)).sorted()
    }

    /// The playback phase of the first clip generator below `target` that has
    /// run, as a fraction of its own clip window, or nil when the subtree holds
    /// none. Depth first in declared order, so the answer is the same on every
    /// run over the same graph.
    func clipPhase(under target: HKXPointerTarget?) -> Float? {
        firstClip(under: target) { clipTarget, _ in
            graph.nodeStates[clipTarget].flatMap { $0.hasSeeded ? $0.phase : nil }
        }
    }

    /// Seconds one loop of the first playable clip below `target` lasts at its
    /// authored speed, or nil when no clip there is loaded.
    func clipCycleDuration(under target: HKXPointerTarget?) -> Float? {
        firstClip(under: target) { _, generator in
            guard
                let clip = graph.clip(
                    named: generator.animationName, bindingIndex: generator.animationBindingIndex
                ),
                clip.duration > 0
            else { return nil }
            let cropped = clip.duration - max(generator.cropStartAmountLocalTime, 0)
                - max(generator.cropEndAmountLocalTime, 0)
            let length = generator.enforcedDuration > 0 ? generator.enforcedDuration : cropped
            let turns: Float = generator.countsWayBack ? 2 : 1
            let seconds = turns * length / abs(generator.playbackSpeed)
            return seconds > 0 && seconds.isFinite ? seconds : nil
        }
    }

    /// The sync points of the first loaded clip below `target`.
    func clipSyncPoints(under target: HKXPointerTarget?) -> BehaviorClipSyncPoints? {
        firstClip(under: target) { _, generator in
            guard
                let clip = graph.clip(
                    named: generator.animationName, bindingIndex: generator.animationBindingIndex
                ),
                clip.duration > 0
            else { return nil }
            return syncPoints(of: BehaviorClipPlay(
                generator: generator, clip: clip,
                window: BehaviorClipWindow(clip, generator: generator)
            ))
        }
    }

    /// The place of the first clip below `target` that has run, in its sync points' time.
    func clipLocalTime(under target: HKXPointerTarget?) -> Float? {
        firstClip(under: target) { clipTarget, generator in
            guard let state = graph.nodeStates[clipTarget], state.hasSeeded else { return nil }
            guard
                state.playsBack, generator.countsWayBack,
                let clip = graph.clip(
                    named: generator.animationName, bindingIndex: generator.animationBindingIndex
                )
            else { return state.localTime }
            return 2 * BehaviorClipWindow(clip, generator: generator).length - state.localTime
        }
    }

    /// The clip's events that the graph flags: its authored triggers, then the annotations.
    func syncPoints(of play: BehaviorClipPlay) -> BehaviorClipSyncPoints {
        let window = play.window
        let flagged = graph.events.syncPointIDs
        guard play.generator.playbackSpeed != 0, !flagged.isEmpty else {
            return BehaviorClipSyncPoints(points: [], length: play.syncLength)
        }
        let triggers = play.generator.triggers.flatMap {
            graph.object(at: $0, as: HKBClipTriggerArray.self)
        }?.triggers ?? []
        var points = triggers.map { trigger in
            let time = trigger.time(in: window)
            return (
                id: trigger.event.id,
                time: trigger.acyclic ? time : min(max(time, 0), window.length)
            )
        }
        let annotations = play.generator.skipsAnnotations ? [] : play.clip.annotations
        points += annotations.compactMap { annotation in
            let time = annotation.time - window.start
            guard time >= 0, time <= window.length else { return nil }
            return graph.events.index(of: annotation.text).map { (id: $0, time: time) }
        }
        return BehaviorClipSyncPoints(
            points: points.filter { flagged.contains($0.id) }, length: play.syncLength
        )
    }

    /// The first non-nil answer over the clip generators below `target`.
    private func firstClip<Answer>(
        under target: HKXPointerTarget?,
        _ answer: (HKXPointerTarget, HKBClipGenerator) -> Answer?
    ) -> Answer? {
        guard let target else { return nil }
        var visited: Set<HKXPointerTarget> = []
        var stack: [(target: HKXPointerTarget, depth: Int)] = [(target, 0)]
        while let (current, depth) = stack.popLast() {
            guard
                depth < BehaviorGraphInstance.maximumDepth, visited.insert(current).inserted,
                let node = graph.compiledNode(at: current) else { continue }
            if
                let generator = node.object as? HKBClipGenerator,
                let found = answer(current, generator)
            {
                return found
            }
            for child in node.children.reversed() {
                stack.append((child, depth + 1))
            }
        }
        return nil
    }

    /// `BSSynchronizedClipGenerator`: runs its wrapped clip on this actor's tracks of a
    /// paired clip (`m_SyncAnimPrefix`, BehaviorPairedClip.swift). The world aligns the
    /// actors from the mark this publishes, and holds the clip until all are in place.
    func evaluateSynchronizedClip(
        _ generator: BSSynchronizedClipGenerator,
        depth: Int,
        deltaTime: Float
    ) -> BehaviorPose {
        let outer = graph.nodeMemory.syncTrackPrefix
        let outerHold = graph.nodeMemory.holdsSynchronizedClip
        graph.nodeMemory.syncTrackPrefix = generator.syncAnimPrefix ?? ""
        graph.nodeMemory.holdsSynchronizedClip = graph.holdsSynchronizedClips
        defer {
            graph.nodeMemory.syncTrackPrefix = outer
            graph.nodeMemory.holdsSynchronizedClip = outerHold
        }
        let pose = graph.evaluateGenerator(
            at: generator.clipGenerator, depth: depth, deltaTime: deltaTime
        )
        var mark = BehaviorSynchronizedMark(
            generator,
            clipProgress: generator.clipGenerator.flatMap { graph.nodeStates[$0]?.phase } ?? 0
        )
        mark.isReady = generator.clipGenerator
            .flatMap { graph.nodeMemory.clipHolds[$0] }?.isLoading != true
        mark.start = pairedStart(of: generator)
        if pose.bones.indices.contains(graph.skeleton.rootBoneIndex) {
            mark.root = pose.bones[graph.skeleton.rootBoneIndex]
        }
        graph.synchronizedMarkThisUpdate = graph.synchronizedMarkThisUpdate ?? mark
        return pose
    }

    private func pairedStart(of generator: BSSynchronizedClipGenerator) -> HKABonePose {
        let clip = generator.clipGenerator.flatMap {
            graph.object(at: $0, as: HKBClipGenerator.self)
        }
        let key = Self.pairedKey(generator.syncAnimPrefix ?? "", clip?.animationName)
        return graph.nodeMemory.pairedClips[key]?.start ?? .identity
    }

    private static func pairedKey(_ prefix: String, _ name: String?) -> String {
        prefix + "|" + (name ?? "")
    }

    /// This actor's view of `clip` while a synchronized clip runs: its own tracks,
    /// found by bone name. A clip with no track names is used as it is.
    func pairedView(of clip: any BehaviorClip, named name: String?) -> any BehaviorClip {
        guard
            let prefix = graph.nodeMemory.syncTrackPrefix,
            !graph.skeleton.boneNames.isEmpty,
            clip.trackNames.contains(where: { $0 != nil })
        else { return clip }
        let key = Self.pairedKey(prefix, name)
        if let cached = graph.nodeMemory.pairedClips[key] {
            return cached
        }
        let paired = PairedBehaviorClip(clip, map: PairedTrackMap(
            trackNames: clip.trackNames, prefix: prefix, boneNames: graph.skeleton.boneNames
        ), prefix: prefix)
        graph.nodeMemory.pairedClips[key] = paired
        return paired
    }
}

/// How a `BSSynchronizedClipGenerator` brings its actor to the shared mark: over
/// `m_fGetToMarkTime` seconds, turning too when `m_bReorientSupportChar` is set.
nonisolated public struct BehaviorSynchronizedMark: Equatable, Sendable {
    /// `m_fMarkErrorThreshold`'s default, for a mark built without a generator.
    public static let defaultMarkErrorThreshold: Float = 0.1

    public let getToMarkTime: Float
    public let reorientsSupportCharacter: Bool
    /// How far, per component, an actor may stand from the mark and count as in place.
    public let markErrorThreshold: Float
    /// `m_bLeadCharacter`: the pair aligns to this actor.
    public let leadsPair: Bool
    /// How much of its clip the generator has played, 0 to 1.
    public let clipProgress: Float
    /// `m_bApplyMotionFromRoot`: the clip's root track moves the actor. Without it the track
    /// only moves the drawn body, and the actor stays on its mark.
    public var movesActor = false
    /// False while the clip still loads, so `start` and `root` are not known.
    public var isReady = true
    /// Where the clip starts this actor, from the origin both actors share.
    public var start = HKABonePose.identity
    /// The clip's root track now, from `start`.
    public var root = HKABonePose.identity

    public init(
        getToMarkTime: Float,
        reorientsSupportCharacter: Bool,
        markErrorThreshold: Float = defaultMarkErrorThreshold,
        leadsPair: Bool = false,
        clipProgress: Float = 0
    ) {
        self.getToMarkTime = getToMarkTime
        self.reorientsSupportCharacter = reorientsSupportCharacter
        self.markErrorThreshold = markErrorThreshold
        self.leadsPair = leadsPair
        self.clipProgress = clipProgress
    }

    init(_ generator: BSSynchronizedClipGenerator, clipProgress: Float) {
        self.init(
            getToMarkTime: generator.getToMarkTime,
            reorientsSupportCharacter: generator.reorientSupportChar,
            markErrorThreshold: generator.markErrorThreshold,
            leadsPair: generator.leadCharacter,
            clipProgress: clipProgress
        )
        movesActor = generator.applyMotionFromRoot
    }
}

nonisolated extension BehaviorSynchronizedMark {
    /// True when the pose shows the root track, because the actor itself does not move by it:
    /// the whole clip long, or until the actor reaches its mark
    /// (docs/skyrim/animation/paired-animations.md#synced-movement).
    func drawsRoot(isHeld: Bool) -> Bool {
        isReady && (!movesActor || isHeld)
    }

    /// Where an actor stands on `mark` now: moved by the root track when the clip moves it.
    public func place(on mark: float4x4) -> float4x4 {
        movesActor ? mark * SkeletonPoseMath.localMatrix(root) : mark
    }

    /// The mark of an actor, from where the actor that leads the pair stood at the start:
    /// back over the leader's own start to the shared origin, then over this actor's start.
    public static func mark(
        lead: float4x4, leadStart: HKABonePose, ownStart: HKABonePose
    ) -> float4x4 {
        lead * SkeletonPoseMath.localMatrix(leadStart).inverse
            * SkeletonPoseMath.localMatrix(ownStart)
    }
}
