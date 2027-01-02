// What a ragdoll takes from the animation: the motion of the clip it followed, and the pose
// its motor aims at.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import simd

nonisolated extension RagdollInstance {
    /// Gives each body the speeds its bone had between two animated poses in the world.
    public mutating func carryMotion(
        from older: [float4x4], to newer: [float4x4], seconds: Float
    ) {
        guard seconds > 0, older.count == newer.count else { return }
        for (index, bone) in definition.bones.enumerated() {
            guard
                bodies.indices.contains(index), newer.indices.contains(bone.boneIndex),
                let start = RagdollPose(matrix: older[bone.boneIndex] * bone.bindBoneInverse),
                let end = RagdollPose(matrix: newer[bone.boneIndex] * bone.bindBoneInverse)
            else { continue }
            let center = bodies[index].definition.centerOfMass
            let move = end.position + end.orientation.act(center)
                - start.position - start.orientation.act(center)
            bodies[index].linearVelocity = move / seconds
            bodies[index].angularVelocity = RagdollMotor.angularError(
                from: start.orientation, to: end.orientation
            ) / seconds
        }
    }

    /// Aims the motor at a pose of the whole skeleton.
    mutating func aimMotor(at bones: [float4x4]) {
        let targets = definition.bones.compactMap { bone in
            bones.indices.contains(bone.boneIndex)
                ? RagdollPose(matrix: bones[bone.boneIndex] * bone.bindBoneInverse) : nil
        }
        guard targets.count == bodies.count else { return }
        motorTargets = targets
    }
}

nonisolated extension RagdollWorld {
    /// Sets the motor of one ragdoll without waking it.
    public mutating func drive(
        _ key: ReferenceKey, by motor: RagdollMotor?, toward bones: [float4x4]?
    ) {
        guard let index = ragdolls.firstIndex(where: { $0.key == key }) else { return }
        ragdolls[index].instance.motor = motor
        if let bones {
            ragdolls[index].instance.aimMotor(at: bones)
        }
    }
}
