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

    /// Whether the main camera shows the model of a reference that has its own FormID.
    public func drawing(of reference: UInt32) -> ActorCameraFade.Drawing {
        let frustum = viewFrustum
        guard actorPoseBounds[reference] == nil, scene.referencePlacements[reference] != nil else {
            return actorDrawing(in: frustum)(reference)
        }
        for group in scene.opaque + scene.alphaTested {
            for instance in group.instances where instance.referenceFormID == reference {
                if drawn(instance).isInside(frustum) {
                    return .inView
                }
            }
        }
        return .outOfView
    }

    /// The main camera shows the actor's model.
    public func shows(actor formID: UInt32) -> Bool {
        actorDrawing(in: viewFrustum)(formID) == .inView
    }
}
