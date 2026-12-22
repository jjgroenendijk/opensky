// The actor the camera comes too close to fades out, as in the game, so the view never
// shows the inside of a body (docs/skyrim/camera/actor-camera-fade.md).

import OpenSkyFormatsCore
public import OpenSkyRenderCore
import simd

extension Renderer {
    /// This frame's fade of each actor near the camera, by its reference.
    public var actorCameraFadeOuts: [UInt32: Float] {
        fadeTimers.actorCamera.fadeOuts
    }

    /// How much the view centre counts in a "Use Target" depth of field focus.
    public var depthOfFieldFocus: DepthOfFieldFocus {
        fadeTimers.depthOfFieldFocus
    }

    /// Steps the timers that follow the view: the actor camera fade and the centre weight
    /// of the depth of field focus.
    func advanceViewTimers(seconds: Float) {
        let view = frameInput.view
        fadeTimers.actorCamera.advance(
            scene: frameInput.actorCameraScene, looks: frameInput.actorLooks, seconds: seconds,
            drawing: actorDrawing(in: Frustum(
                viewProjection: projectionMatrix * view.viewMatrix()
            ))
        )
        fadeTimers.depthOfFieldFocus.advance(
            angles: SIMD3(view.pitch, 0, view.yaw), position: view.position,
            interior: activeLighting != nil, seconds: seconds
        )
    }

    /// Which actors `frustum` shows, by the sphere around the posed bones that also culls
    /// them. The player's rigs have no such sphere: the camera always follows them.
    func actorDrawing(in frustum: Frustum) -> (UInt32) -> ActorCameraFade.Drawing {
        let rigs = frameInput.rigs
        let placements = [scene, effects.scene, rigs.body?.render, rigs.arms?.render]
            .compactMap { $0?.referencePlacements }
        let deltas = instanceDeltas
        let spheres = actorPoseBounds
        return { formID in
            guard let built = placements.lazy.compactMap({ $0[formID] }).first else {
                return .noModel
            }
            guard let sphere = spheres[formID] else { return .inView }
            let placement = deltas[formID].map { $0 * built } ?? built
            return frustum.intersects(sphere.transformed(by: placement).box) ? .inView : .outOfView
        }
    }
}
