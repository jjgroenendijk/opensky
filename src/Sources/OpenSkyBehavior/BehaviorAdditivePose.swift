// Additive clips (`m_blendHint` 1) store per-bone changes, not poses. Vanilla uses
// them for the body-weight layers, such as `mt_idle_skinny.hkx`
// (docs/skyrim/formats/hka-animation.md).

import Foundation
public import OpenSkyFormatsAnimation
import simd

nonisolated extension BehaviorPoseMath {
    /// A change that moves nothing: the base an additive clip's samples land on.
    public static let unchangedBone = HKABonePose(
        translation: SIMD3<Float>(), rotation: identityRotation, scale: SIMD3<Float>(repeating: 1)
    )

    /// An additive pose with no change on any of `count` bones.
    static func unchanged(boneCount count: Int) -> BehaviorPose {
        BehaviorPose(bones: Array(repeating: unchangedBone, count: count), isAdditive: true)
    }

    /// `change` applied in the parent's frame on top of `base`, then mixed with `base` at
    /// `weight`: the rotation by a sign-aligned normalised lerp, as the game's Havok does.
    public static func adding(_ change: HKABonePose, to base: HKABonePose, weight: Float)
        -> HKABonePose
    {
        let amount = max(weight, 0)
        let full = HKABonePose(
            translation: change.translation + change.rotation.act(base.translation),
            rotation: change.rotation * base.rotation,
            scale: change.scale * base.scale
        )
        let aligned = simd_dot(base.rotation.vector, full.rotation.vector) < 0 ? -amount : amount
        return HKABonePose(
            translation: base.translation + (full.translation - base.translation) * amount,
            rotation: normalized(simd_quatf(
                vector: base.rotation.vector * (1 - amount) + full.rotation.vector * aligned
            )),
            scale: base.scale + (full.scale - base.scale) * amount
        )
    }

    /// The change that turns `other`, mixed into `base` at `weight`, back into `base`:
    /// adding it to the mix gives `base` again. At weight 0 it changes nothing.
    static func removing(_ other: HKABonePose, from base: HKABonePose, weight: Float)
        -> HKABonePose
    {
        let amount = clamped(weight)
        let aligned = simd_dot(base.rotation.vector, other.rotation.vector) < 0 ? -amount : amount
        let mixed = normalized(simd_quatf(
            vector: base.rotation.vector * (1 - amount) + other.rotation.vector * aligned
        ))
        let rotation = normalized(base.rotation * mixed.inverse)
        let mixedScale = mix(base.scale, other.scale, amount)
        return HKABonePose(
            translation: base.translation
                - rotation.act(mix(base.translation, other.translation, amount)),
            rotation: rotation,
            // A zero scale has no change that restores it.
            scale: (base.scale / mixedScale).replacing(
                with: SIMD3(repeating: 1), where: mixedScale .== 0
            )
        )
    }

    /// `other` taken away from `base` bone by bone, each bone at `weight(bone)`. The result
    /// is an additive pose without travel.
    static func removing(
        _ other: BehaviorPose, from base: BehaviorPose, weight: (Int) -> Float
    ) -> BehaviorPose {
        var result = BehaviorPose(
            bones: base.bones.indices.map { bone in
                guard other.bones.indices.contains(bone) else { return unchangedBone }
                return removing(
                    other.bones[bone], from: base.bones[bone], weight: weight(bone)
                )
            },
            isAdditive: true
        )
        result.unset = base.unset.shared(with: other.unset)
        return result
    }

    /// `layer` added to `base` bone by bone, each bone at `weight(bone)`. The result is
    /// additive only when `base` is.
    public static func adding(
        _ layer: BehaviorPose, to base: BehaviorPose, weight: (Int) -> Float
    ) -> BehaviorPose {
        var result = base
        for bone in result.bones.indices where layer.bones.indices.contains(bone) {
            result.bones[bone] = adding(
                layer.bones[bone],
                to: base.bones[bone],
                weight: weight(bone)
            )
        }
        result.unset = base.unset.shared(with: layer.unset)
        return result
    }
}

nonisolated extension BehaviorSkeleton {
    /// `pose` as a full pose: an additive one is added to the reference pose.
    public func absolute(_ pose: BehaviorPose) -> BehaviorPose {
        guard pose.isAdditive else { return pose }
        var result = BehaviorPoseMath.adding(pose, to: restPose) { _ in 1 }
        result.rootMotion = pose.rootMotion
        result.unset = pose.unset
        return result
    }
}
