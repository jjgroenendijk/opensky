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
    public static let fovYRadians = FirstPersonCamera.defaultFOVYRadians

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
    /// units) and the default view this resolves to about 226 units.
    public static let orbitDistance =
        (PlayerCapsule.standard.height / 2 / framingFillFraction)
            / tanf(fovYRadians / 2)

    /// The radius of the sphere that sweeps from the pivot to the eye.
    public static let collisionRadius: Float = 15

    /// The share of the way back from a wall that the camera gains each second.
    static let returnRate: Float = 3
    /// This near to the place of the last push, squared, the way back ends at once.
    static let returnEndSquared: Float = 4000

    /// The distance the last resolve settled on, after collision. Kept so the
    /// readout can report a camera that is being squeezed by geometry, and so a
    /// test can assert the pull-in happened.
    public private(set) var resolvedDistance = orbitDistance
    /// True when the last resolve was shortened by world geometry.
    public private(set) var isCollisionLimited = false
    /// The eye of the last resolve, and where it would sit with nothing in the way.
    private var lastEye: ResolvedEye?
    /// Where a wall last pushed the eye to, until the camera is back in its place.
    private var pushedEye: SIMD3<Float>?
    private var returnShare: Float = 0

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

    /// The part of the offset that the zoom does not change: `framing` right, forward, and up
    /// in the view.
    public static func shoulder(
        of camera: FreeFlyCamera, framing: SIMD3<Float>
    ) -> SIMD3<Float> {
        let up = simd_cross(camera.right, camera.forward)
        return camera.right * framing.x + camera.forward * framing.y + up * framing.z
    }

    /// Where the eye would sit with nothing in the way: back along the view
    /// direction by `distance`, then to the shoulder.
    ///
    /// The offset is built from the same `FreeFlyCamera` basis the view matrix
    /// uses, so the resolved eye and the resolved forward vector cannot drift
    /// apart.
    public static func idealOffset(
        yaw: Float, pitch: Float, framing: SIMD3<Float> = ThirdPersonFraming.weaponAway,
        distance: Float = orbitDistance
    ) -> SIMD3<Float> {
        let camera = FreeFlyCamera(position: .zero, yaw: yaw, pitch: pitch)
        return shoulder(of: camera, framing: framing) - camera.forward * distance
    }

    /// Runs the way back from a wall by one frame, before the frame's `resolve`.
    public mutating func advance(dt: Float) {
        guard pushedEye != nil else { return }
        returnShare += Self.returnRate * max(dt, 0)
    }

    /// The farthest looking down pulls a rider's camera back, at 90 degrees down.
    public static let lookDownPullBack: Float = 100

    /// The camera's distance on a mount: looking below level pulls it back by up to
    /// `lookDownPullBack`.
    public static func mountDistance(_ distance: Float, pitch: Float) -> Float {
        distance + lookDownPullBack * min(max(-pitch, 0) / (.pi / 2), 1)
    }

    /// The swept probe this camera pulls in with. Shared with the dialogue camera, so the
    /// two agree about what a wall does to an eye.
    public static let collisionProbe = CameraCollisionProbe(
        radius: collisionRadius,
        minimumDistance: 0
    )

    /// This frame's eye position, pulled in along the pivot-to-eye line when geometry is
    /// in the way. It uses the controller's `CapsuleWorldCollider`, so camera and player
    /// see the same shapes.
    public mutating func resolve(
        pivot: SIMD3<Float>,
        yaw: Float,
        pitch: Float,
        framing: SIMD3<Float> = ThirdPersonFraming.weaponAway,
        distance: Float = orbitDistance,
        collisionQuery: WalkController.CollisionQuery
    ) -> SIMD3<Float> {
        let offset = Self.idealOffset(
            yaw: yaw, pitch: pitch, framing: framing, distance: distance
        )
        let result = Self.collisionProbe.resolve(
            pivot: pivot,
            offset: offset,
            collisionQuery: collisionQuery
        )
        isCollisionLimited = result.isCollisionLimited
        let eye = isCollisionLimited ? result.position : returned(to: result.position)
        if isCollisionLimited {
            pushedEye = eye
            returnShare = 0
        }
        resolvedDistance = simd_distance(eye, pivot)
        lastEye = ResolvedEye(resolved: eye, wanted: pivot + offset)
        return eye
    }

    /// The eye on its way from the last push to `wanted`, which no wall hides now.
    private mutating func returned(to wanted: SIMD3<Float>) -> SIMD3<Float> {
        guard let pushed = pushedEye else { return wanted }
        guard
            returnShare < 1, simd_distance_squared(pushed, wanted) > Self.returnEndSquared
        else {
            pushedEye = nil
            return wanted
        }
        return pushed + (wanted - pushed) * returnShare
    }

    /// Forgets the collision readout, so a teleport does not report the zoom
    /// state of the place the player just left.
    public mutating func reset() {
        resolvedDistance = Self.orbitDistance
        isCollisionLimited = false
        lastEye = nil
        pushedEye = nil
    }
}
