// The session gives the view to the mount's camera and takes it back.

import OpenSkyEngineTesting
@testable import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyTagsTesting
@testable import OpenSkyWorld
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
private final class RiddenMount: PlayerMountDriving {
    var mountKind: MountKind? = .horse
    var mountHeading: Float? = 2
    let sittingMaximumLookDown: Float = 0.7
    var viewPivot: SIMD3<Float>?
    var isMountActive: Bool {
        mountKind != nil
    }

    var cameraOffset: SIMD3<Float>? {
        mountKind.map { _ in SIMD3(0, -300, 0) }
    }

    func lookPitchRange(weaponOut _: Bool) -> ClosedRange<Float> {
        -1 ... 0.4
    }

    func advanceMount(
        input _: CameraInput, cameraYaw _: Float, weaponDrawn _: Bool, world _: MountStepWorld
    ) -> (motion: MountMotion, yaw: Float)? {
        mountHeading.map { (.still, $0) }
    }
}

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
@MainActor
struct RideViewSessionTests {
    private let mount = RiddenMount()

    private func ridingSession() throws -> GameSession {
        let session = try SeatedEyeTests.session(bone: SIMD3(0, 0, 120))
        session.freeFlyCamera.yaw = -1
        session.motion.playerMount = mount
        session.movementSteps.beginRideFrame()
        return session
    }

    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func theRideStartsBehindTheHorse() throws {
        let session = try ridingSession()
        #expect(session.movementMode == .thirdPerson)
        #expect(session.freeFlyCamera.yaw == 2)
        #expect(session.motion.thirdPersonViewOffset == SIMD3(0, -300, 0))
        session.setMovementMode(.walk)
        #expect(session.movementMode == .thirdPerson, "a horse has no first person")
    }

    /// The place of the rider's feet moves nothing.
    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func theHorseCameraKeepsItsHeightWhileTheRiderClimbs() throws {
        let session = try ridingSession()
        mount.viewPivot = SIMD3(0, 0, 120.5)
        session.freeFlyCamera.yaw = 0
        session.freeFlyCamera.pitch = 0
        for height: Float in [0, 130] {
            session.movementSteps.placePlayerFeet(at: SIMD3(0, 0, height))
            #expect(simd_distance(session.freeFlyCamera.position, SIMD3(-455, 0, 120.5)) < 1e-2)
        }
    }

    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func theKeyAndTheWheelOnlyZoom() throws {
        let session = try ridingSession()
        var input = CameraInput(dt: 0.1)
        input.pointOfViewPressed = true
        input.zoomSteps = -2
        session.movementSteps.advanceRideZoom(&input)
        input.pointOfViewPressed = false
        input.zoomSteps = 0
        input.pointOfViewReleased = true
        session.movementSteps.advanceRideZoom(&input)
        #expect(session.movementMode == .thirdPerson)
        let zoom = try #require(session.motion.rideView.zoom)
        #expect(abs(zoom.targetZoom - 0.15) < 1e-5)
        #expect(!zoom.isHeld)
        #expect(session.motion.thirdPersonTargetZoom == 0, "the zoom on foot stays")
    }

    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func theOldViewComesBackAfterTheRide() throws {
        let session = try ridingSession()
        session.lastCameraDelta = 0.3
        session.movementSteps.beginRideFrame()
        mount.mountKind = nil
        session.movementSteps.advanceRideBlend()
        #expect(session.motion.isRideViewBlending)
        let own = session.freeFlyCamera.position
        session.movementSteps.showPicture()
        #expect(session.motion.ownCamera?.position == own)
        session.movementSteps.beginRideFrame()
        #expect(session.freeFlyCamera.position == own)
        session.movementSteps.advanceRideBlend()
        #expect(session.movementMode == .walk)
        #expect(!session.motion.isRideViewBlending)
    }

    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func aFallKeepsThirdPerson() throws {
        let session = try ridingSession()
        mount.mountKind = nil
        session.setMovementMode(.thirdPerson)
        session.movementSteps.advanceRideBlend()
        #expect(session.movementMode == .thirdPerson)
        #expect(!session.motion.isRideViewBlending)
    }

    /// A player that gets off and stands sees the character from the side.
    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func aRideEndsWithTheCameraBesideTheView() throws {
        let session = try SeatedEyeTests.session(bone: SIMD3(0, 0, 120))
        session.setMovementMode(.thirdPerson)
        session.motion.playerMount = mount
        session.movementSteps.beginRideFrame()
        session.movementSteps.beginRideFrame()
        mount.mountKind = nil
        session.movementSteps.followRide()
        #expect(session.motion.freeTurn == .afterRide)
        session.freeFlyCamera.yaw = 1
        session.motion.rideView.forget()
        session.movementSteps.showPicture()
        #expect(abs(session.freeFlyCamera.yaw - 0.68) < 1e-5)
        #expect(session.motion.ownCamera?.yaw == 1)
        session.motion.ownCamera?.yaw = 2
        session.movementSteps.takeOwnCamera()
        #expect(session.freeFlyCamera.yaw == 2)
        session.setMovementMode(.walk)
        #expect(session.motion.freeTurn.isZero)
        #expect(session.freeFlyCamera.yaw == 2, "another view turns nobody")
    }

    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func aStandingPlayerLooksAroundAndAStepTakesTheTurn() throws {
        let session = try SeatedEyeTests.session(bone: SIMD3(0, 0, 120))
        session.setMovementMode(.thirdPerson)
        session.freeFlyCamera.yaw = 0
        session.freeFlyCamera.pitch = 0
        var input = CameraInput(dt: 0.02)
        input.lookRight = 100
        let still = session.movementSteps.turnFreely(input)
        #expect(still.lookRight == 0)
        #expect(session.freeFlyCamera.yaw == 0)
        let turned = session.motion.freeTurn.yaw
        #expect(turned < 0)
        input.moveForward = 1
        #expect(session.movementSteps.turnFreely(input).lookRight == 100)
        #expect(session.freeFlyCamera.yaw == turned)
    }
}
