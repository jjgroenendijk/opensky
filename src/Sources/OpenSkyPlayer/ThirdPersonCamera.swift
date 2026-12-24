// The third-person orbit camera. Skyrim.esm has no `fOverShoulder*` or `fVanityMode*`
// GMST and the shipped INI has no `[Camera]` section, so the framing distance is derived from
// the player capsule and the vertical FOV. The camera is a pure function of its pivot
// and the shared look angles. See docs/skyrim/camera/player-camera.md, "Third-person framing".

import OpenSkyFormatsCore
public import OpenSkyPhysics
public import OpenSkyRenderCore
import OpenSkyRendering
import simd

nonisolated public struct ThirdPersonCamera: Equatable, Sendable {
    /// The vertical field of view the scene pass projects with
    /// (`RendererDraw.swift`, `RendererOffscreen.swift`). Framing distance is
    /// meaningless without it, so it is stated here and asserted against the
    /// renderer by `ThirdPersonCameraTests`.
    public static let fovYRadians = MatrixMath.radians(fromDegrees: 65)

    /// How much of the frame's height the standing body should occupy. Chosen
    /// rather than measured: it is the one number here with no source in the
    /// data, so it is the one place a taste decision is made and it is made
    /// once. Three fifths leaves head- and foot-room without shrinking the
    /// character into the scene.
    public static let framingFillFraction: Float = 0.6

    /// The height of `ResolvedActorVisual.orbitNodeName` in the human skeleton, for a player
    /// with no body yet.
    public static let humanPivotHeight: Float = 121

    /// Distance from the pivot at which a capsule-tall subject fills
    /// `framingFillFraction` of the view height:
    /// `(height / 2 / fill) / tan(fov / 2)`. With the standard capsule (128
    /// units) and a 65-degree vertical fov this resolves to about 167 units.
    public static let orbitDistance =
        (PlayerCapsule.standard.height / 2 / framingFillFraction)
            / tanf(fovYRadians / 2)

    /// How far right of the pivot and how far below it the eye sits, turned with the view.
    public static let shoulderOffset: Float = 30
    public static let shoulderDrop: Float = 10

    /// The radius the zoom sweep collides with: the distance from the eye to a
    /// corner of the near plane at 16:9, so no wall the probe clears can cut the view.
    public static let collisionRadius: Float = {
        let near = Renderer.nearPlane
        let halfHeight = near * tanf(fovYRadians / 2)
        let halfWidth = halfHeight * 16 / 9
        return (near * near + halfHeight * halfHeight + halfWidth * halfWidth).squareRoot()
    }()

    /// How close the eye may be pulled before third person is no longer worth
    /// the name. Wider than the capsule, so a fully collapsed camera still
    /// sits outside its silhouette rather than inside the head.
    public static let minimumDistance: Float = 24

    /// The distance the last resolve settled on, after collision. Kept so the
    /// readout can report a camera that is being squeezed by geometry, and so a
    /// test can assert the pull-in happened.
    public private(set) var resolvedDistance = orbitDistance
    /// True when the last resolve was shortened by world geometry.
    public private(set) var isCollisionLimited = false
    /// The eye of the last resolve, and where it would sit with nothing in the way.
    private var lastEye: ResolvedEye?

    private struct ResolvedEye: Equatable {
        let resolved: SIMD3<Float>
        let wanted: SIMD3<Float>
    }

    public init() {}

    /// Where the camera wanted the eye it resolved to `eye`, or nil when another camera
    /// holds the view.
    public func wantedEye(resolvedTo eye: SIMD3<Float>) -> SIMD3<Float>? {
        lastEye.flatMap { $0.resolved == eye ? $0.wanted : nil }
    }

    /// The point the camera orbits for a player standing at `feetPosition`. The height is
    /// `PlayerBody.pivotHeight`, which the actor's scale does not change.
    public static func pivot(
        feetPosition: SIMD3<Float>, height: Float = humanPivotHeight
    ) -> SIMD3<Float> {
        feetPosition + SIMD3<Float>(0, 0, height)
    }

    /// The part of the offset that the zoom does not change: right and down in the view.
    public static func shoulder(of camera: FreeFlyCamera) -> SIMD3<Float> {
        let up = simd_cross(camera.right, camera.forward)
        return camera.right * shoulderOffset - up * shoulderDrop
    }

    /// Where the eye would sit with nothing in the way: back along the view
    /// direction by `orbitDistance`, then to the shoulder.
    ///
    /// The offset is built from the same `FreeFlyCamera` basis the view matrix
    /// uses, so the resolved eye and the resolved forward vector cannot drift
    /// apart.
    public static func idealOffset(
        yaw: Float, pitch: Float, distance: Float = orbitDistance
    ) -> SIMD3<Float> {
        let camera = FreeFlyCamera(position: .zero, yaw: yaw, pitch: pitch)
        return shoulder(of: camera) - camera.forward * distance
    }

    /// The farthest looking down pulls a rider's camera back, at 90 degrees down.
    public static let lookDownPullBack: Float = 100

    /// A rider's eye offset: the race's mount camera offset in place of the shoulder
    /// offset, so `HorseRace` (0, -300, 0) sits 300 units further back and centred.
    /// Looking below level pulls it back by up to `lookDownPullBack`.
    public static func mountedOffset(yaw: Float, pitch: Float, mount: SIMD3<Float>)
        -> SIMD3<Float>
    {
        let camera = FreeFlyCamera(position: .zero, yaw: yaw, pitch: pitch)
        let down = min(max(-pitch, 0) / (.pi / 2), 1)
        let back = orbitDistance - mount.y + lookDownPullBack * down
        return camera.right * mount.x - camera.forward * back + SIMD3(0, 0, mount.z)
    }

    /// The swept probe this camera pulls in with. Shared with the dialogue camera, so the
    /// two agree about what a wall does to an eye.
    public static let collisionProbe = CameraCollisionProbe(
        radius: collisionRadius,
        minimumDistance: minimumDistance
    )

    /// This frame's eye position, pulled in along the pivot-to-eye line when geometry is
    /// in the way. It uses the controller's `CapsuleWorldCollider`, so camera and player
    /// see the same shapes.
    public mutating func resolve(
        pivot: SIMD3<Float>,
        yaw: Float,
        pitch: Float,
        mountOffset: SIMD3<Float>? = nil,
        distance: Float = orbitDistance,
        collisionQuery: WalkController.CollisionQuery
    ) -> SIMD3<Float> {
        let offset = mountOffset.map { Self.mountedOffset(yaw: yaw, pitch: pitch, mount: $0) }
            ?? Self.idealOffset(yaw: yaw, pitch: pitch, distance: distance)
        let result = Self.collisionProbe.resolve(
            pivot: pivot,
            offset: offset,
            collisionQuery: collisionQuery
        )
        resolvedDistance = result.distance
        isCollisionLimited = result.isCollisionLimited
        lastEye = ResolvedEye(resolved: result.position, wanted: pivot + offset)
        return result.position
    }

    /// Forgets the collision readout, so a teleport does not report the zoom
    /// state of the place the player just left.
    public mutating func reset() {
        resolvedDistance = Self.orbitDistance
        isCollisionLimited = false
        lastEye = nil
    }
}
