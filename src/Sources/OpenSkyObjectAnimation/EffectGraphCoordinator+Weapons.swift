// The behaviour graph of a bow or a crossbow bends its limbs and its string
// (docs/skyrim/animation/weapon-adjust.md#the-bow-string).

import OpenSkyBehavior
import OpenSkyFormatsAnimation
import OpenSkyGameData
import OpenSkyWorldInterface
import simd

extension EffectGraphCoordinator {
    func poseWeapons(_ world: any EffectGraphWorld) {
        for (id, entry) in running {
            guard case let .weapon(actor, _) = id, !entry.bones.isEmpty else { continue }
            world.bendModelBones(
                Self.modelPlaces(of: entry.bones, in: entry.instance.skeleton), of: actor
            )
        }
    }

    /// Where each bone is in the space of the model's root.
    static func modelPlaces(
        of pose: [HKABonePose], in skeleton: BehaviorSkeleton
    ) -> [String: float4x4] {
        var places: [float4x4] = []
        var named: [String: float4x4] = [:]
        for (index, name) in skeleton.boneNames.enumerated() where index < pose.count {
            let local = SkeletonPoseMath.localMatrix(pose[index])
            let parent = index < skeleton.parentIndices.count ? skeleton.parentIndices[index] : -1
            let place = places.indices.contains(parent) ? places[parent] * local : local
            places.append(place)
            named[name] = place
        }
        return named
    }
}
