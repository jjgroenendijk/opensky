// The ray the crosshair picks along. See docs/skyrim/world/interaction.md, "Picking a target".

public import OpenSkyRenderCore
public import OpenSkyWorldInterface
import simd

nonisolated public enum PlayerViewRay {
    /// The pick ray for `mode`, along the view direction. First person starts at the eye.
    /// Third person starts at the orbit pivot plus the right and up parts of `framing`,
    /// without the zoom, so the reach counts from the player and not from the camera.
    public static func make(
        mode: CameraMovementMode,
        camera: FreeFlyCamera,
        pivot: SIMD3<Float>,
        framing: SIMD3<Float> = ThirdPersonFraming.weaponAway,
        reach: InteractionReach = .normal
    ) -> InteractionRay? {
        let origin: SIMD3<Float>
        switch mode {
        case .fly:
            return nil
        case .walk:
            origin = camera.position
        case .thirdPerson:
            origin = pivot + ThirdPersonCamera.shoulder(
                of: camera, framing: SIMD3(framing.x, 0, framing.z)
            )
        }
        return InteractionRay(
            origin: origin, direction: camera.forward, maximumDistance: reach.cast,
            limit: reach.limit
        )
    }
}
