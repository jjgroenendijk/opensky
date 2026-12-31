// The bones of a pose that no generator set: a clip sets the bones it has tracks for, and a
// mesh sequence sets none. Such a bone takes no share of a blend
// (docs/skyrim/animation/behavior-runtime.md#bones-nobody-sets).

import OpenSkyFormatsAnimation
import simd

nonisolated struct BehaviorUnsetBones: Equatable, Sendable {
    /// True for each unset bone. Empty when every bone is set, which is the usual pose.
    private var marks: [Bool] = []

    static func all(count: Int) -> Self {
        var bones = Self()
        bones.marks = Array(repeating: true, count: count)
        return bones
    }

    /// Every bone of a pose of `count` bones that `samples` leaves out.
    static func missing(from samples: [HKABoneTransformSample], count: Int) -> Self {
        var bones = all(count: count)
        for sample in samples where bones.marks.indices.contains(sample.boneIndex) {
            bones.marks[sample.boneIndex] = false
        }
        return bones.marks.contains(true) ? bones : Self()
    }

    /// The bones that all of `poses` leave unset.
    static func shared(by poses: [Self]) -> Self {
        guard var result = poses.first else { return Self() }
        for pose in poses.dropFirst() {
            result = result.shared(with: pose)
        }
        return result
    }

    var isEveryBone: Bool {
        !marks.isEmpty && marks.allSatisfy(\.self)
    }

    func contains(_ bone: Int) -> Bool {
        marks.indices.contains(bone) && marks[bone]
    }

    func shared(with other: Self) -> Self {
        guard !marks.isEmpty, !other.marks.isEmpty else { return Self() }
        var result = Self()
        result.marks = zip(marks, other.marks).map { $0 && $1 }
        return result.marks.contains(true) ? result : Self()
    }

    mutating func set(_ bone: Int) {
        guard contains(bone) else { return }
        marks[bone] = false
    }
}

nonisolated extension BehaviorPose {
    /// Marks the bones a modifier moved away from `before` as set.
    mutating func setBones(movedFrom before: BehaviorPose) {
        for bone in bones.indices
            where unset.contains(bone) && before.bones.indices.contains(bone)
            && bones[bone] != before.bones[bone]
        {
            unset.set(bone)
        }
    }

    /// Mixes one bone of `other` in. The side that set the bone wins when the other did not.
    mutating func mix(bone: Int, of other: BehaviorPose, weight: Float) {
        guard other.bones.indices.contains(bone), !other.unset.contains(bone) else { return }
        guard !unset.contains(bone) else {
            bones[bone] = other.bones[bone]
            unset.set(bone)
            return
        }
        bones[bone] = BehaviorPoseMath.blend(bones[bone], other.bones[bone], weight: weight)
    }
}

nonisolated extension BehaviorSkeleton {
    /// The pose of a generator that sets no bone, such as a mesh sequence.
    var unsetPose: BehaviorPose {
        var pose = restPose
        pose.unset = .all(count: pose.bones.count)
        return pose
    }
}
