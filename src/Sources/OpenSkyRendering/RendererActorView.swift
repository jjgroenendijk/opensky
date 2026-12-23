// What the main camera shows, for game rules that ask whether the player can see an actor.

public import OpenSkyRenderCore
import simd

extension Renderer {
    /// The view volume of the main camera.
    public var viewFrustum: Frustum {
        Frustum(viewProjection: projectionMatrix * frameInput.view.viewMatrix())
    }

    public var viewCamera: FreeFlyCamera {
        frameInput.view
    }

    /// The main camera shows the actor's model.
    public func shows(actor formID: UInt32) -> Bool {
        actorDrawing(in: viewFrustum)(formID) == .inView
    }
}
