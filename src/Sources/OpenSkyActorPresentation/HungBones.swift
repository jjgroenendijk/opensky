// Bones of an actor's own meshes that hang from another model, as a horse's harness hangs from
// the shafts of a cart (docs/skyrim/world/cart-tow-rig.md#the-harness-and-the-shafts).

import OpenSkyFormatsCore
import OpenSkyRenderResources
public import simd
import Synchronization

nonisolated final class HungBones: Sendable {
    nonisolated private struct State {
        var names: [String] = []
        /// In the actor's root frame, one for each name.
        var places: [float4x4] = []
        var indices: [ObjectIdentifier: SkeletonBoneIndex] = [:]
    }

    private let state = Mutex(State())

    func hang(_ bones: [String: float4x4]) {
        let names = bones.keys.sorted()
        state.withLock { state in
            if state.names != names {
                state.names = names
                state.indices = [:]
            }
            state.places = names.compactMap { bones[$0] }
        }
    }

    /// A rebuilt body keeps its bones where the old one had them.
    func take(from old: HungBones) {
        let carried = old.state.withLock { $0 }
        state.withLock { $0 = carried }
    }

    func adding(to pose: SkeletonPose) -> SkeletonPose {
        state.withLock { state in
            guard !state.names.isEmpty else { return pose }
            let key = ObjectIdentifier(pose.bones)
            let index = state.indices[key]
                ?? SkeletonBoneIndex(names: pose.bones.names + state.names)
            state.indices[key] = index
            return SkeletonPose(bones: index, matrices: pose.matrices + state.places)
        }
    }
}

nonisolated extension ActorAnimationPlayback {
    /// Puts bones of the actor's meshes at places in its root frame. Nothing moves when one of
    /// them is missing.
    public func hangBones(_ bones: [String: float4x4]) {
        guard bones.keys.allSatisfy(hasSkinBone(named:)) else { return }
        hungBones.hang(bones)
    }
}
