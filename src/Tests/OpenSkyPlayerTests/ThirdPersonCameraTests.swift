// Third-person camera framing, mode cycling, and collision zoom. Synthetic
// geometry only.

import OpenSkyEngineTesting
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyPhysics
@testable import OpenSkyPlayer
@testable import OpenSkyRenderCore
@testable import OpenSkyRendering
import simd
import Testing

struct ThirdPersonCameraTests {
    // MARK: - Mode cycling

    /// One key press and one popup selection walk the same three modes in the
    /// same order, so neither can reach a mode the other cannot.
    @Test
    func cyclingVisitsEveryModeAndReturnsToFly() {
        var mode = CameraMovementMode.fly
        var visited: [CameraMovementMode] = []
        for _ in 0 ..< CameraMovementMode.allCases.count {
            mode = mode.next
            visited.append(mode)
        }
        #expect(visited == [.walk, .thirdPerson, .fly])
        #expect(Set(visited) == Set(CameraMovementMode.allCases))
    }

    @Test
    func onlyFlyIsNotPlayerControlled() {
        #expect(!CameraMovementMode.fly.isPlayerControlled)
        #expect(CameraMovementMode.walk.isPlayerControlled)
        #expect(CameraMovementMode.thirdPerson.isPlayerControlled)
    }

    // MARK: - Framing

    /// The orbit distance is the framing derivation, not a stored constant:
    /// recomputing it from the capsule and the fov has to give the same answer,
    /// which is what makes changing either of those inputs move the camera
    /// instead of silently disagreeing with the documentation.
    @Test
    func orbitDistanceFramesTheCapsuleAtTheStatedFill() {
        let halfHeight = PlayerCapsule.standard.height / 2
        let expected = (halfHeight / ThirdPersonCamera.framingFillFraction)
            / tanf(ThirdPersonCamera.fovYRadians / 2)
        #expect(abs(ThirdPersonCamera.orbitDistance - expected) < 0.001)
        // The subject really does fill the stated fraction at that distance.
        let halfViewHeight = ThirdPersonCamera.orbitDistance
            * tanf(ThirdPersonCamera.fovYRadians / 2)
        #expect(
            abs(halfHeight / halfViewHeight - ThirdPersonCamera.framingFillFraction) < 0.001
        )
    }

    /// The fov the framing is derived from must be the fov the renderer
    /// projects with, or the body is framed for a camera nobody looks through.
    @Test
    func framingFovMatchesTheProjectionFov() {
        #expect(ThirdPersonCamera.fovYRadians == FirstPersonCamera.defaultFOVYRadians)
    }

    private static let pivot = ThirdPersonCamera.pivot(feetPosition: .zero)

    /// A human's `Camera3rd` bone is 121 units up, and a werewolf's is 132.04.
    @Test
    func thePivotIsTheSkeletonsCameraBoneAboveTheFeet() {
        let feet = SIMD3<Float>(100, -50, 20)
        #expect(ThirdPersonCamera.pivot(feetPosition: feet) == SIMD3(100, -50, 141))
        let werewolf = ThirdPersonCamera.pivot(feetPosition: feet, height: 132.04)
        #expect(abs(werewolf.z - 152.04) < 0.001)
    }

    /// Looking east along +X, the eye sits behind the pivot on -X, 30 units
    /// to the camera's right, which in this basis is -Y, and 10 units below it.
    @Test
    func idealOffsetSitsBehindAndOffTheShoulder() {
        let offset = ThirdPersonCamera.idealOffset(yaw: 0, pitch: 0)
        #expect(abs(offset.x + ThirdPersonCamera.orbitDistance) < 0.001)
        #expect(abs(offset.y + 30) < 0.001)
        #expect(abs(offset.z + 10) < 0.001)
    }

    /// Looking up raises the eye and shortens its horizontal reach, because the
    /// orbit is a sphere rather than a ring.
    @Test
    func pitchOrbitsTheEyeVertically() {
        let level = ThirdPersonCamera.idealOffset(yaw: 0, pitch: 0)
        let raised = ThirdPersonCamera.idealOffset(
            yaw: 0, pitch: MatrixMath.radians(fromDegrees: 30)
        )
        #expect(raised.z < level.z)
        #expect(raised.x > level.x)
        // Same orbit radius, whichever way it is aimed.
        #expect(abs(simd_length(raised) - simd_length(level)) < 0.001)
    }

    // MARK: - Collision zoom

    @Test
    func openSpaceLeavesTheCameraAtTheOrbitDistance() {
        var camera = ThirdPersonCamera()
        let eye = camera.resolve(
            pivot: Self.pivot, yaw: 0, pitch: 0, collisionQuery: { _ in [] }
        )
        #expect(abs(simd_length(eye - Self.pivot) - camera.resolvedDistance) < 0.001)
        #expect(
            abs(camera.resolvedDistance - simd_length(
                ThirdPersonCamera.idealOffset(yaw: 0, pitch: 0)
            )) < 0.001
        )
        #expect(!camera.isCollisionLimited)
    }

    /// A wall close behind the player pulls the camera in rather than letting it
    /// pass through: the resolved eye stays on the near side of the wall.
    @Test
    func aWallBehindThePlayerPullsTheCameraIn() {
        var camera = ThirdPersonCamera()
        let wallX: Float = -60
        let wall = DynamicBodyScene.quad(
            SIMD3(wallX, -400, -400), SIMD3(wallX, 400, -400),
            SIMD3(wallX, 400, 400), SIMD3(wallX, -400, 400)
        )
        let eye = camera.resolve(
            pivot: Self.pivot,
            yaw: 0,
            pitch: 0,
            collisionQuery: DynamicBodyScene.candidateQuery([wall])
        )
        #expect(camera.isCollisionLimited)
        #expect(camera.resolvedDistance < ThirdPersonCamera.orbitDistance)
        #expect(eye.x > wallX)
        // The camera still knows where it wanted this eye, and no other one.
        let wanted = camera.wantedEye(resolvedTo: eye)
        #expect(wanted == Self.pivot
            + ThirdPersonCamera.idealOffset(yaw: 0, pitch: 0))
        #expect(camera.wantedEye(resolvedTo: .zero) == nil)
        // Still on the orbit line, just shorter.
        let direction = simd_normalize(ThirdPersonCamera.idealOffset(yaw: 0, pitch: 0))
        #expect(simd_length(eye - (Self.pivot + direction * camera.resolvedDistance)) < 0.001)
    }

    /// A wall at a slant to the orbit line stops the camera on the near side.
    /// A slide along the wall must not carry the eye through it.
    @Test
    func aSlantedWallIsNotPassedBySliding() {
        var camera = ThirdPersonCamera()
        let wall = DynamicBodyScene.quad(
            SIMD3(-460, -400, -400), SIMD3(340, 400, -400),
            SIMD3(340, 400, 400), SIMD3(-460, -400, 400)
        )
        let eye = camera.resolve(
            pivot: Self.pivot,
            yaw: 0,
            pitch: 0,
            collisionQuery: DynamicBodyScene.candidateQuery([wall])
        )
        // The wall is the line x = y - 60; the pivot's side has x - y above -60.
        #expect(eye.x - eye.y > -60)
        #expect(camera.isCollisionLimited)
    }

    /// The probe is wide enough that the near plane never reaches a wall it cleared.
    @Test
    func theProbeCoversTheNearPlane() {
        let near = Renderer.nearPlane
        let halfHeight = near * tanf(ThirdPersonCamera.fovYRadians / 2)
        let corner = SIMD3<Float>(near, halfHeight * 16 / 9, halfHeight)
        #expect(ThirdPersonCamera.collisionRadius >= simd_length(corner) - 0.001)
    }

    /// Once the wall is gone the camera needs a third of a second for the way back.
    @Test
    func theCameraReturnsFromAWallInAThirdOfASecond() {
        var camera = ThirdPersonCamera()
        let wall = DynamicBodyScene.quad(
            SIMD3(-60, -400, -400), SIMD3(-60, 400, -400),
            SIMD3(-60, 400, 400), SIMD3(-60, -400, 400)
        )
        let near = camera.resolve(
            pivot: Self.pivot, yaw: 0, pitch: 0,
            collisionQuery: DynamicBodyScene.candidateQuery([wall])
        )
        let open = Self.pivot + ThirdPersonCamera.idealOffset(yaw: 0, pitch: 0)
        camera.advance(dt: 1 / 6)
        let half = camera.resolve(
            pivot: Self.pivot, yaw: 0, pitch: 0, collisionQuery: { _ in [] }
        )
        #expect(simd_distance(half, (near + open) / 2) < 0.01)
        camera.advance(dt: 0.2)
        let back = camera.resolve(
            pivot: Self.pivot, yaw: 0, pitch: 0, collisionQuery: { _ in [] }
        )
        #expect(simd_distance(back, open) < 0.01)
    }

    /// A short way back is no glide.
    @Test
    func aShortWayBackEndsAtOnce() {
        var camera = ThirdPersonCamera()
        let wall = DynamicBodyScene.quad(
            SIMD3(-60, -400, -400), SIMD3(-60, 400, -400),
            SIMD3(-60, 400, 400), SIMD3(-60, -400, 400)
        )
        _ = camera.resolve(
            pivot: Self.pivot, yaw: 0, pitch: 0, distance: 90,
            collisionQuery: DynamicBodyScene.candidateQuery([wall])
        )
        let back = camera.resolve(
            pivot: Self.pivot, yaw: 0, pitch: 0, distance: 90, collisionQuery: { _ in [] }
        )
        let open = Self.pivot + ThirdPersonCamera.idealOffset(yaw: 0, pitch: 0, distance: 90)
        #expect(simd_distance(back, open) < 0.01)
    }

    /// A teleport must not carry the zoom state of the place the player left.
    @Test
    func resetRestoresTheOrbitDistance() {
        var camera = ThirdPersonCamera()
        let wall = DynamicBodyScene.quad(
            SIMD3(-60, -400, -400), SIMD3(-60, 400, -400),
            SIMD3(-60, 400, 400), SIMD3(-60, -400, 400)
        )
        _ = camera.resolve(
            pivot: Self.pivot, yaw: 0, pitch: 0,
            collisionQuery: DynamicBodyScene.candidateQuery([wall])
        )
        camera.reset()
        #expect(camera.resolvedDistance == ThirdPersonCamera.orbitDistance)
        #expect(!camera.isCollisionLimited)
    }

    // MARK: - Synthetic geometry
}
