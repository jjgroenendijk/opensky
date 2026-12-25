// Where a rider and its mount are while a paired clip takes the rider on or off
// (docs/skyrim/world/riding.md#mounting-and-dismounting).

import OpenSkyBehavior
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkySessionInterface
import OpenSkyWorldState
public import simd

extension VehicleWorldAdapter {
    public func place(ofBone bone: String, on key: ReferenceKey) -> SIMD3<Float>? {
        guard
            let pose = vehiclePose(of: key), let bone = vehicleBone(of: key, named: bone)
        else { return nil }
        let place = MatrixMath.actorPlacement(
            position: pose.position, rotation: pose.rotation, scale: 1
        ) * SIMD4(bone, 1)
        return SIMD3(place.x, place.y, place.z)
    }

    public func vehicleClipPlace(of rider: ReferenceKey, on mount: ReferenceKey) -> float4x4? {
        guard
            let clip = synchronizedMark(of: rider), clip.isReady, clip.movesActor
        else { return nil }
        let leader = synchronizedMark(of: mount)
        return clip.place(on: BehaviorSynchronizedMark.mark(
            lead: matrix_identity_float4x4, leadStart: leader?.start ?? .identity,
            ownStart: clip.start
        ))
    }

    private func synchronizedMark(of actor: ReferenceKey) -> BehaviorSynchronizedMark? {
        actor == .player
            ? game.gameSession?.playerGraph?.synchronizedMark
            : dismounts.synchronizedMark(of: actor)
    }
}
