// The children of one `hkbBlenderGenerator` update: their weights, authored or
// parametric, and the shared cycle of a synced blender, which plays every child at the
// speed that ends their loops together
// (docs/skyrim/animation/behavior-clips.md#clip-synchronization).

import Foundation
import OpenSkyFormatsAnimation

/// One decoded `hkbBlenderGeneratorChild` with the values bound onto it.
nonisolated struct BehaviorBlenderEntry {
    let child: HKBBlenderGeneratorChild
    let bound: [String: BehaviorVariableValue]
    /// A bone weight array the child binds from a character property.
    var characterWeights: [Float]?
}

nonisolated extension BehaviorGraphInstance.Blenders {
    /// `hkbBlenderGenerator`: mixes child poses by `m_weight` and root travel by
    /// `m_worldFromModelWeight`. A bone whose weights sum to at most
    /// `m_referencePoseWeightThreshold` takes the reference pose for the rest.
    func evaluateBlend(
        _ blender: HKBBlenderFields,
        bound: [String: BehaviorVariableValue],
        depth: Int,
        deltaTime: Float,
        weights: [Float]? = nil
    ) -> BehaviorPose {
        let threshold = bound.float(
            "m_referencePoseWeightThreshold",
            or: blender
                .referencePoseWeightThreshold
        )
        var children = blendChildren(
            blender, bound: bound, depth: depth, deltaTime: deltaTime, weights: weights
        )
        // A last child of weight 0 is not evaluated, and taking it away changes nothing.
        let subtracted = blender.subtractLastChild && children.last?.isLast == true
            ? children.removeLast() : nil
        let masked = children.map(\.masked)
        // A child without a pose, such as a clip that still loads, leaves the kind of the
        // blend to the others.
        let layers = masked.contains { $0.pose.isAdditive }
        let full = masked.filter {
            !$0.pose.isAdditive && !(layers && $0.pose.unset.isEveryBone)
        }
        var blended = full.isEmpty
            ? BehaviorPoseMath.unchanged(boneCount: graph.skeleton.referencePose.count)
            : BehaviorPoseMath.blend(
                masked: full, fallback: graph.skeleton.restPose, referenceThreshold: threshold
            )
        // Each additive child adds on top at its own weight, after the normal children.
        for layer in masked where layer.pose.isAdditive {
            blended = BehaviorPoseMath.adding(
                layer.pose,
                to: blended,
                weight: layer.weight(ofBone:)
            )
        }
        if blender.subtractLastChild {
            return subtracting(subtracted, from: blended)
        }
        blended.rootMotion = BehaviorPoseMath
            .blend(
                children: children.map { ($0.pose, $0.motionWeight) },
                fallback: graph.skeleton.restPose
            )
            .rootMotion
        return blended
    }

    /// The change from the last child to `pose`, as an additive pose without travel.
    private func subtracting(_ last: BehaviorBlendChild?, from pose: BehaviorPose)
        -> BehaviorPose
    {
        guard let last else {
            return BehaviorPoseMath.unchanged(boneCount: pose.bones.count)
        }
        let isSameKind = last.pose.isAdditive == pose.isAdditive
        return BehaviorPoseMath.removing(
            isSameKind ? last.pose : graph.skeleton.absolute(last.pose),
            from: isSameKind ? pose : graph.skeleton.absolute(pose),
            weight: last.masked.weight(ofBone:)
        )
    }

    /// Evaluates every contributing child. A synced blender runs its leader first, so the
    /// others can follow its phase; each result returns to its own index, keeping blend order.
    func blendChildren(
        _ blender: HKBBlenderFields,
        bound: [String: BehaviorVariableValue],
        depth: Int,
        deltaTime: Float,
        weights override: [Float]? = nil
    ) -> [BehaviorBlendChild] {
        let entries = blender.children.map { $0.flatMap(blenderEntry(at:)) }
        let parametric = blender.flags & BehaviorBlenderFlag.parametricBlend != 0
        let weights = override.flatMap { $0.count == entries.count ? $0 : nil }
            ?? childWeights(blender, entries: entries, bound: bound)
        let keepsAll = blender.flags & BehaviorBlenderFlag
            .dontDeactivateChildrenWithZeroWeights != 0
        let active = entries.indices.filter { index in
            entries[index] != nil
                && (weights[index] != 0 || keepsAll || index == blender.indexOfSyncMasterChild)
        }
        let synced = blender.flags & BehaviorBlenderFlag.sync != 0
            || active.contains(blender.indexOfSyncMasterChild)
        var cycle = BehaviorSharedCycle()
        if synced, active.count > 1 {
            cycle = sharedCycle(blender, entries: entries, weights: weights, active: active)
        }
        let outer = graph.pendingClipPhase
        let outerAnchor = graph.pendingSyncAnchor
        let outerMute = graph.nodeMemory.mutesClipAnnotations
        defer {
            graph.pendingClipPhase = outer
            graph.pendingSyncAnchor = outerAnchor
            graph.nodeMemory.mutesClipAnnotations = outerMute
        }
        let sharedSyncIDs = cycle.leader == nil ? [] : sharedSyncPoints(entries, active: active)
        var results = [BehaviorBlendChild?](repeating: nil, count: entries.count)
        for index in cycle.order(active) {
            guard let entry = entries[index] else { continue }
            graph.nodeMemory
                .mutesClipAnnotations = outerMute || (cycle.leader != nil && index != cycle.leader)
            results[index] = blendChild(
                entry,
                weights: (pose: weights[index], motion: parametric ? weights[index] : 1),
                depth: depth,
                deltaTime: deltaTime * cycle.rate(of: index)
            )
            if index == cycle.leader {
                let phase = graph.clipPlayback.clipPhase(under: entry.child.generator)
                graph.pendingClipPhase = phase.map { ($0, false) } ?? outer
                graph.pendingSyncAnchor = leaderAnchor(entry, ids: sharedSyncIDs) ?? outerAnchor
            }
        }
        if let last = results.indices.last {
            results[last]?.isLast = true
        }
        return results.compactMap(\.self)
    }

    /// The sync points all active children share, additive children left out.
    private func sharedSyncPoints(_ entries: [BehaviorBlenderEntry?], active: [Int]) -> [Int] {
        let sets = active.compactMap { index -> BehaviorClipSyncPoints? in
            guard let entry = entries[index] else { return nil }
            return graph.clipPlayback.clipSyncPoints(under: entry.child.generator)
        }
        return BehaviorClipSyncPoints.shared(sets)
    }

    private func leaderAnchor(_ entry: BehaviorBlenderEntry, ids: [Int]) -> BehaviorSyncAnchor? {
        guard
            !ids.isEmpty,
            let points = graph.clipPlayback.clipSyncPoints(under: entry.child.generator),
            let time = graph.clipPlayback.clipLocalTime(under: entry.child.generator)
        else { return nil }
        return points.anchor(at: time, ids: ids)
    }

    private func blenderEntry(at target: HKXPointerTarget) -> BehaviorBlenderEntry? {
        guard
            let node = graph.compiledNode(at: target),
            let child = node.object as? HKBBlenderGeneratorChild
        else { return nil }
        graph.markReached(target)
        var entry = BehaviorBlenderEntry(child: child, bound: graph.boundValues(of: node))
        entry.characterWeights = graph.characterBoneWeights(of: node, path: "boneWeights")
        return entry
    }

    /// Each child's share of the blend. A parametric blender reads `m_weight` as the
    /// child's place along `m_blendParameter` instead.
    private func childWeights(
        _ blender: HKBBlenderFields,
        entries: [BehaviorBlenderEntry?],
        bound: [String: BehaviorVariableValue]
    ) -> [Float] {
        let authored = entries.map { entry in
            entry.map { $0.bound.float("m_weight", or: $0.child.weight) } ?? .nan
        }
        let smooths = blender.flags & BehaviorBlenderFlag.smoothGeneratorWeights != 0
        guard blender.flags & BehaviorBlenderFlag.parametricBlend != 0 else {
            return authored.map { weight in
                let clamped = weight.isNaN ? 0 : min(max(weight, 0), 1)
                return smooths ? BehaviorParametricBlend.smoothed(clamped) : clamped
            }
        }
        let low = bound.float("m_minCyclicBlendParameter", or: blender.minCyclicBlendParameter)
        let high = bound.float("m_maxCyclicBlendParameter", or: blender.maxCyclicBlendParameter)
        let isCyclic = blender.flags & BehaviorBlenderFlag.isParametricBlendCyclic != 0
        let weights = BehaviorParametricBlend.weights(
            positions: authored,
            parameter: bound.float("m_blendParameter", or: blender.blendParameter),
            cyclic: isCyclic && low < high ? low ... high : nil
        )
        return smooths ? weights.map(BehaviorParametricBlend.smoothed) : weights
    }

    /// The leader and the cycle length the active children share: the sync master's
    /// cycle, or else the weighted mean of the children's cycles.
    private func sharedCycle(
        _ blender: HKBBlenderFields,
        entries: [BehaviorBlenderEntry?],
        weights: [Float],
        active: [Int]
    ) -> BehaviorSharedCycle {
        var durations: [Int: Float] = [:]
        for index in active {
            durations[index] = graph.clipPlayback
                .clipCycleDuration(under: entries[index]?.child.generator)
        }
        let master = blender.indexOfSyncMasterChild
        // A clip without an animation has no share in the cycle, so it cannot lead it.
        let playing = active.filter { durations[$0] != nil }
        let heaviest = playing.max { (weights[$0], -$0) < (weights[$1], -$1) }
        let leader = playing.contains(master) ? master : heaviest
        var shared: Float?
        if let leader, playing.contains(master) {
            shared = durations[leader]
        } else {
            let known = active.filter { durations[$0] != nil }
            let total = known.reduce(Float(0)) { $0 + weights[$1] }
            let sum = known.reduce(Float(0)) { $0 + weights[$1] * (durations[$1] ?? 0) }
            shared = total > 0 ? sum / total : nil
        }
        return BehaviorSharedCycle(leader: leader, durations: durations, shared: shared)
    }

    /// A child played as a blend input. The motion weight folds a parametric weight into the
    /// root travel, so only the children around the parameter move the actor.
    private func blendChild(
        _ entry: BehaviorBlenderEntry,
        weights: (pose: Float, motion: Float),
        depth: Int,
        deltaTime: Float
    ) -> BehaviorBlendChild {
        let (weight, motionScale) = (weights.pose, weights.motion)
        let child = entry.child
        return BehaviorBlendChild(
            pose: graph.evaluateGenerator(at: child.generator, depth: depth, deltaTime: deltaTime),
            weight: weight,
            motionWeight: motionScale * entry.bound.float(
                "m_worldFromModelWeight", or: child.worldFromModelWeight
            ),
            boneWeights: entry.characterWeights ?? graph.blenders.boneWeights(at: child.boneWeights)
        )
    }
}

/// How fast each synced child plays: its own cycle over the shared one, so all loops
/// end together. An unsynced blender plays every child at 1.
nonisolated struct BehaviorSharedCycle {
    var leader: Int?
    var durations: [Int: Float] = [:]
    var shared: Float?

    func rate(of index: Int) -> Float {
        guard let shared, shared > 0, let own = durations[index], own > 0 else { return 1 }
        return own / shared
    }

    /// The leader first, then the rest in declared order.
    func order(_ active: [Int]) -> [Int] {
        guard let leader else { return active }
        return [leader] + active.filter { $0 != leader }
    }
}

nonisolated extension BehaviorGraphInstance.Blenders {
    /// The decoded per-bone mask at `target`, honouring a binding on it, or nil
    /// when the child carries none.
    func boneWeights(at target: HKXPointerTarget?) -> [Float]? {
        guard
            let target,
            let array = graph.object(at: target, as: HKBBoneWeightArray.self),
            !array.boneWeights.isEmpty
        else { return nil }
        graph.markReached(target)
        return array.boneWeights
    }

    /// Blends two poses. When only one is additive, both become full poses first.
    func blendFull(_ lhs: BehaviorPose, _ rhs: BehaviorPose, weight: Float) -> BehaviorPose {
        guard lhs.isAdditive != rhs.isAdditive else {
            return BehaviorPoseMath.blend(lhs, rhs, weight: weight)
        }
        return BehaviorPoseMath.blend(
            graph.skeleton.absolute(lhs),
            graph.skeleton.absolute(rhs),
            weight: weight
        )
    }
}
