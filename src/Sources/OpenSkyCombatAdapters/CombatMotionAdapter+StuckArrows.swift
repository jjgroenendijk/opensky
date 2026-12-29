// The objects that stuck arrows sit in, read from the streamer and the world state.
// See docs/skyrim/combat/projectiles.md#pick-up-bounce-and-stick-in-the-game.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyRendering
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
public import simd

extension CombatMotionAdapter {
    public func arrowHostPart(of host: FormID, near point: SIMD3<Float>) -> Int? {
        game.streamer.collision.movingPart(of: host, near: point)
    }

    public func arrowHostPose(of host: FormID, part: Int?) -> float4x4? {
        let streamer = game.streamer
        guard let entry = streamer.referenceEntry(formID: host), !isDestroyed(entry.key)
        else { return nil }
        let state = game.worldState.resolvedState(for: entry)
        guard state.isVisible else { return nil }
        if let pose = streamer.collision.movingPose(of: host, part: part) {
            return pose
        }
        if let body = streamer.dynamicBodies.body(for: entry.key) {
            var pose = float4x4(body.orientation)
            pose.columns.3 = SIMD4(body.originPosition, 1)
            return pose
        }
        return game.gameSession?.instancePoses.scriptedPoses[host.rawValue]
            ?? MatrixMath.placement(
                position: state.transform.placement.position,
                rotation: state.transform.placement.rotation, scale: 1
            )
    }

    private func isDestroyed(_ key: ReferenceKey) -> Bool {
        game.scripts.bridge?.scriptedState(of: key).flag(ScriptedStateName.destroyed) == true
    }

    public func poseStuckArrows(_ poses: [ReferenceKey: PlacedReference.Placement]) {
        game.gameSession?.instancePoses.carriedArrowPoses = poses
            .reduce(into: [:]) { matrices, entry in
                guard let formID = game.streamer.referenceEntry(key: entry.key)?.formID
                else { return }
                matrices[formID.rawValue] = MatrixMath.placement(
                    position: entry.value.position, rotation: entry.value.rotation, scale: 1
                )
            }
    }

    public func settleStuckArrow(
        _ key: ReferenceKey, at placement: PlacedReference.Placement
    ) {
        guard let cell = game.streamer.cellLocation(of: key) else { return }
        game.worldState.set(ReferenceTransformOverride(placement: placement), for: key, in: cell)
    }
}
