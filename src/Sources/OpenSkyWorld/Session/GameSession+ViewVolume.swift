// What the main camera can see, for rules that ask only about its view volume.

public import OpenSkyRenderCore
import OpenSkyRendering

extension GameSession {
    /// Whether the main camera's view volume holds `point`. Walls do not count.
    public func viewHolds(_ point: SIMD3<Float>) -> Bool {
        renderer.viewFrustum.intersects(min: point, max: point)
    }

    public func drawing(of reference: UInt32) -> ActorCameraFade.Drawing {
        renderer.drawing(of: reference)
    }
}
