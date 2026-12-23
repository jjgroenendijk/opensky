// Bethesda's aiming modifiers. `BSLookAtModifier` turns head and eye bones towards
// a target, `BSDirectAtModifier` turns a spine chain so a weapon points at it. Both
// take the target in world space and ease in and out by gains.

import Foundation
import OpenSkyFormatsAnimation
import simd

nonisolated extension BehaviorGraphInstance.BoneModifiers {
    func runAimModifier(
        _ object: any HKBClass, _ step: BehaviorModifierStep, to pose: BehaviorPose
    ) -> BehaviorPose {
        switch object {
        case let modifier as BSLookAtModifier:
            return applyLookAt(modifier, step, to: pose)
        case let modifier as BSDirectAtModifier:
            return applyDirectAt(modifier, step, to: pose)
        default:
            graph.tally.notePassthroughModifier(object.className)
            return pose
        }
    }

    /// The aim target in model space: the camera position when the bound or authored
    /// `prefix` flag is set, else the target location. Both are world space.
    private func aimTarget(
        _ bound: [String: BehaviorVariableValue],
        prefix: String,
        authored: (useCamera: Bool, camera: SIMD3<Float>),
        location: SIMD4<Float>
    ) -> SIMD3<Float> {
        let camera = authored.camera
        let world = bound.bool(prefix, or: authored.useCamera)
            ? SIMD3(
                bound.float("\(prefix)X", or: camera.x),
                bound.float("\(prefix)Y", or: camera.y),
                bound.float("\(prefix)Z", or: camera.z)
            )
            : BehaviorModelPose.vector3(bound.quad("targetLocation", or: location))
        return graph.physics.characterContext.modelPoint(fromWorld: world)
    }

    /// Eases `current` towards `goal`, by `onGain` when rising and `offGain` when falling.
    private static func ease(_ current: Float, to goal: Float, on: Float, off: Float) -> Float {
        let gain = min(max(goal > current ? on : off, 0), 1)
        return current + (goal - current) * gain
    }

    // MARK: - Look at

    /// `BSLookAtModifier`: the enabled bones share the turn from the front of the posed head
    /// to the target, then the eye bones aim at the target itself
    /// (docs/skyrim/animation/head-tracking.md#the-reach-of-the-head).
    private func applyLookAt(
        _ modifier: BSLookAtModifier, _ step: BehaviorModifierStep, to pose: BehaviorPose
    ) -> BehaviorPose {
        let bound = step.bound
        let camera = SIMD3(modifier.lookAtCameraX, modifier.lookAtCameraY, modifier.lookAtCameraZ)
        let target = aimTarget(bound, prefix: "lookAtCamera", authored: (
            modifier.lookAtCamera, camera
        ), location: modifier.targetLocation)
        var model = BehaviorModelPose(pose, skeleton: graph.skeleton)
        var state = graph.markReached(step.target)
        let joints = lookAtJoints(modifier, bound)
        if state.weights.count != joints.count * 3 {
            state.weights = Array(repeating: 0, count: joints.count * 3)
        }
        let used = joints.filter { $0.enabled && model.contains($0.index) }
        let heads = used.filter { !$0.isEye }
        let hasTarget = bound.bool("lookAtTarget", or: modifier.lookAtTarget)
        let wasOutside = state.flags.first == true
        var reach = LookAtReach(
            limitDegrees: bound.float("limitAngleDegrees", or: modifier.limitAngleDegrees),
            thresholdDegrees: bound.float(
                "limitAngleThresholdDegrees", or: modifier.limitAngleThresholdDegrees
            )
        )
        if hasTarget, let head = heads.last ?? used.last {
            reach.aim(model.turn(of: head, to: target), wasOutside: wasOutside)
        }
        let looks = hasTarget && (!reach.isOutside || bound.bool(
            "continueLookOutsideOfLimit", or: modifier.continueLookOutsideOfLimit
        ))
        var result = pose
        func ease(_ joint: LookAtJoint, to goal: SIMD3<Float>) {
            let gain = looks ? joint.onGain : joint.offGain
            let turn = state.ease(joint.slot, to: goal, gain: gain, deltaTime: step.deltaTime)
            let angle = simd_length(turn)
            guard angle > 0 else { return }
            model.rotate(
                joint.index, by: simd_quatf(angle: angle, axis: turn / angle), in: &result
            )
        }
        let shares = reach.shares(over: heads.map(\.limitDegrees))
        for (joint, share) in zip(heads, shares) {
            ease(joint, to: looks ? share : SIMD3())
        }
        for joint in used where joint.isEye {
            let turn = model.turn(of: joint, to: target)
            let angle = simd_length(turn)
            let kept = min(angle, joint.limitDegrees * .pi / 180)
            ease(joint, to: looks && angle > 0 ? turn * (kept / angle) : SIMD3())
        }
        if reach.isOutside, !wasOutside {
            graph.raise(modifier.targetOutOfLimitEvent)
        }
        state.flags = [reach.isOutside]
        graph.nodeStates[step.target] = state
        graph.writeOutputs(["targetOutsideLimits": .bool(reach.isOutside)], of: step.node)
        return result
    }

    /// The head bones then the eye bones, with their bound overrides. Without
    /// `m_useBoneGains` every bone eases at the modifier's own gains.
    private func lookAtJoints(
        _ modifier: BSLookAtModifier, _ bound: [String: BehaviorVariableValue]
    ) -> [LookAtJoint] {
        let useBoneGains = bound.bool("useBoneGains", or: modifier.useBoneGains)
        let onGain = bound.float("onGain", or: modifier.onGain)
        let offGain = bound.float("offGain", or: modifier.offGain)
        let groups = [("bones", modifier.bones, 0), ("eyeBones", modifier.eyeBones, 1)]
        return groups.flatMap { member, bones, isEye in
            bones.enumerated().map { index, bone in
                let path = "\(member):\(index)/"
                return LookAtJoint(
                    slot: isEye * modifier.bones.count + index,
                    isEye: isEye == 1,
                    index: bound.int(path + "index", or: bone.index),
                    forward: BehaviorModelPose.vector3(bound.quad(
                        path + "fwdAxisLS",
                        or: bone.forwardAxisLS
                    )),
                    limitDegrees: bound.float(
                        path + "limitAngleDegrees",
                        or: bone.limitAngleDegrees
                    ),
                    onGain: useBoneGains ? bound.float(path + "onGain", or: bone.onGain) : onGain,
                    offGain: useBoneGains ? bound
                        .float(path + "offGain", or: bone.offGain) : offGain,
                    enabled: bound.bool(path + "enabled", or: bone.enabled)
                )
            }
        }
    }

    // MARK: - Direct at

    /// `BSDirectAtModifier`: the heading and pitch from the source bone to the
    /// target, limited and offset, eased in, and spread evenly over the chain.
    /// Heading turns about the model up axis, pitch about the model right axis.
    private func applyDirectAt(
        _ modifier: BSDirectAtModifier, _ step: BehaviorModifierStep, to pose: BehaviorPose
    ) -> BehaviorPose {
        let bound = step.bound
        let camera = SIMD3(
            modifier.directAtCameraX, modifier.directAtCameraY, modifier.directAtCameraZ
        )
        let target = aimTarget(bound, prefix: "directAtCamera", authored: (
            modifier.directAtCamera, camera
        ), location: modifier.targetLocation)
        var model = BehaviorModelPose(pose, skeleton: graph.skeleton)
        let chain = model.chain(
            from: bound.int("startBoneIndex", or: modifier.startBoneIndex),
            to: bound.int("endBoneIndex", or: modifier.endBoneIndex)
        )
        let source = bound.int("sourceBoneIndex", or: modifier.sourceBoneIndex)
        let origin = model.contains(source)
            ? model.translations[source] : chain.first.map { model.translations[$0] } ?? SIMD3()
        let goal = directAtGoal(modifier, bound, toTarget: target - origin)
        var state = graph.markReached(step.target)
        let current = state.weights.count == 2 ? SIMD2(state.weights[0], state.weights[1]) : SIMD2()
        let onGain = bound.float("onGain", or: modifier.onGain)
        let offGain = bound.float("offGain", or: modifier.offGain)
        let eased = SIMD2(
            Self.ease(current.x, to: goal.x, on: onGain, off: offGain),
            Self.ease(current.y, to: goal.y, on: onGain, off: offGain)
        )
        state.weights = [eased.x, eased.y]
        graph.nodeStates[step.target] = state
        var result = pose
        let share = 1 / Float(max(chain.count, 1)) * .pi / 180
        for bone in chain {
            let heading = simd_quatf(angle: -eased.x * share, axis: SIMD3(0, 0, 1))
            let pitch = simd_quatf(angle: eased.y * share, axis: SIMD3(1, 0, 0))
            model.rotate(bone, by: heading * pitch, in: &result)
        }
        graph.writeOutputs(
            [
                "active": .bool(goal != SIMD2() || simd_length(eased) > 0.01),
                "currentHeadingOffset": .real(eased.x),
                "currentPitchOffset": .real(eased.y)
            ],
            of: step.node
        )
        return result
    }

    /// The heading and pitch the chain eases towards, in degrees; zero when the
    /// modifier is not aiming.
    private func directAtGoal(
        _ modifier: BSDirectAtModifier,
        _ bound: [String: BehaviorVariableValue],
        toTarget: SIMD3<Float>
    ) -> SIMD2<Float> {
        guard
            bound.bool("directAtTarget", or: modifier.directAtTarget),
            simd_length(toTarget) > 0
        else { return SIMD2() }
        let heading = atan2(toTarget.x, toTarget.y) * 180 / .pi
        let pitch = atan2(toTarget.z, simd_length(SIMD2(toTarget.x, toTarget.y))) * 180 / .pi
        let headingLimit = abs(bound.float("limitHeadingDegrees", or: modifier.limitHeadingDegrees))
        let pitchLimit = abs(bound.float("limitPitchDegrees", or: modifier.limitPitchDegrees))
        return SIMD2(
            min(max(heading, -headingLimit), headingLimit)
                + bound.float("offsetHeadingDegrees", or: modifier.offsetHeadingDegrees),
            min(max(pitch, -pitchLimit), pitchLimit)
                + bound.float("offsetPitchDegrees", or: modifier.offsetPitchDegrees)
        )
    }
}

/// One bone of a `BSLookAtModifier`, with its bound overrides.
nonisolated private struct LookAtJoint {
    /// Its place among all the bones and eye bones of the modifier.
    let slot: Int
    let isEye: Bool
    let index: Int
    let forward: SIMD3<Float>
    let limitDegrees: Float
    let onGain: Float
    let offGain: Float
    let enabled: Bool
}

/// The cone a look target must stay in. A turn is its axis times its angle in radians.
nonisolated private struct LookAtReach {
    let limitDegrees: Float
    let thresholdDegrees: Float
    private(set) var isOutside = false
    private var turn = SIMD3<Float>()

    init(limitDegrees: Float, thresholdDegrees: Float) {
        self.limitDegrees = limitDegrees
        self.thresholdDegrees = thresholdDegrees
    }

    /// Between the limit and the limit plus the threshold the last state stays.
    mutating func aim(_ turn: SIMD3<Float>, wasOutside: Bool) {
        self.turn = turn
        let edge = wasOutside ? limitDegrees : limitDegrees + thresholdDegrees
        isOutside = simd_length(turn) * 180 / .pi > edge
    }

    /// Each bone takes the angle left over the bones left, at most its own limit.
    func shares(over limits: [Float]) -> [SIMD3<Float>] {
        let angle = simd_length(turn)
        guard angle > 0 else { return limits.map { _ in SIMD3() } }
        let axis = turn / angle
        var left = min(angle, limitDegrees * .pi / 180)
        return limits.enumerated().map { place, limit in
            let share = min(left / Float(limits.count - place), limit * .pi / 180)
            left -= share
            return axis * share
        }
    }
}

nonisolated extension BehaviorModelPose {
    /// The shortest turn of the bone's front onto `target`, as an axis times an angle.
    fileprivate func turn(of joint: LookAtJoint, to target: SIMD3<Float>) -> SIMD3<Float> {
        let turn = Self.rotation(
            from: rotations[joint.index].act(joint.forward),
            to: target - translations[joint.index]
        )
        return turn.angle > 0 ? turn.axis * turn.angle : SIMD3()
    }
}

nonisolated extension BehaviorNodeState {
    /// Moves a bone's turn a share of the way to `goal`; gains count per 1/30 s.
    fileprivate mutating func ease(
        _ slot: Int, to goal: SIMD3<Float>, gain: Float, deltaTime: Float
    ) -> SIMD3<Float> {
        let base = slot * 3
        let old = SIMD3(weights[base], weights[base + 1], weights[base + 2])
        let next = old + (goal - old) * min(max(gain * deltaTime * 30, 0), 1)
        weights.replaceSubrange(base ..< base + 3, with: [next.x, next.y, next.z])
        return next
    }
}
