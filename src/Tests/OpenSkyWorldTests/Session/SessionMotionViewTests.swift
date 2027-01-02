// The seated look, Toggle POV, and eye spring values `SessionMotion` passes through to
// the state readouts. No game assets.

@testable import OpenSkyPlayer
import OpenSkyRenderCore
@testable import OpenSkyWorld
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct SessionMotionViewTests {
    @Test func theSeatedLookReadsThroughTheMotion() {
        let motion = SessionMotion()
        #expect(motion.seatedYawLimit == nil, "no cart seat, no rules")
        motion.seatedYawOffset = 0.5
        motion.isCartView = true
        #expect(motion.seatedLook.yawOffset == 0.5)
        #expect(motion.seatedYawOffset == 0.5)
        #expect(motion.isCartView)
        #expect(motion.seatedLookPitch == 0)
        #expect(!motion.isSeatedPitchBlending)
        motion.seatedLook.zeroPitch()
        #expect(motion.isSeatedPitchBlending)
        motion.seatedLookRules = {
            SeatedLookRules(lookingEnabled: true, sittingAngleLimit: 0, lookDownLimit: 0.7)
        }
        #expect(motion.seatedYawLimit == SeatedLook.defaultYawLimit)
    }

    /// A chair keeps the spring. A vehicle link and a player that packages move fade it.
    @Test func theSpringFadesWhileThePlayerHasNoControl() {
        let motion = SessionMotion()
        motion.playerSeat = matrix_identity_float4x4
        #expect(!motion.isEyeSpringFading)
        motion.isPlayerAIDriven = { true }
        #expect(motion.isEyeSpringFading)
        motion.isPlayerAIDriven = { false }
        #expect(!motion.isEyeSpringFading)
        motion.seatedLookRules = {
            SeatedLookRules(lookingEnabled: true, sittingAngleLimit: 0, lookDownLimit: 0.7)
        }
        #expect(motion.isEyeSpringFading)
        motion.playerSeat = nil
        #expect(!motion.isEyeSpringFading)
    }

    @Test func theViewBlendsBackAfterARide() {
        let motion = SessionMotion()
        #expect(!motion.isRideViewBlending)
        motion.rideView.begin(on: .horse, heading: 0, from: .walk)
        motion.rideView.note(picture: FreeFlyCamera(position: .zero, yaw: 0, pitch: 0))
        motion.rideView.end(in: .thirdPerson)
        #expect(motion.isRideViewBlending)
    }

    /// The framing follows the graph events. In first person the offset stays at its target.
    @Test func theFramingFollowsTheDrawnWeapon() {
        let motion = SessionMotion()
        #expect(motion.thirdPersonViewOffset == .zero)
        motion.setThirdPersonOffset(ThirdPersonFraming.weaponAway)
        #expect(motion.thirdPersonOffset == ThirdPersonFraming.weaponAway)
        motion.advanceFraming(
            events: ["weaponDraw"], rightHandType: 1, isThirdPerson: true, dt: 0.1
        )
        #expect(motion.thirdPersonTargetOffset == ThirdPersonFraming.weaponDrawn)
        #expect(motion.thirdPersonViewOffset.y < 0 && motion.thirdPersonViewOffset.y > -100)
        motion.advanceFraming(
            events: ["ZeroOutCameraPitch"], rightHandType: 0, isThirdPerson: false, dt: 0.1
        )
        #expect(motion.thirdPersonViewOffset == ThirdPersonFraming.weaponDrawn)
        #expect(motion.isSeatedPitchBlending)
        motion.isPlayerBeast = { true }
        motion.advanceFraming(events: [], rightHandType: 0, isThirdPerson: false, dt: 0.1)
        #expect(motion.thirdPersonOffset == ThirdPersonFraming.weaponAway)
        #expect(motion.thirdPersonDistance(pitch: 0) == 155)
        #expect(motion.thirdPersonDistance(pitch: -.pi / 4) == 205, "a look down pulls back")
    }

    @Test func theViewStartsAtZoomZeroAndTheSpringAtRest() {
        let motion = SessionMotion()
        #expect(motion.thirdPersonZoom == 0 && motion.thirdPersonTargetZoom == 0)
        #expect(motion.thirdPersonSavedZoom == 0)
        motion.setThirdPersonZoom(target: 0.25, saved: 0.5)
        #expect(motion.thirdPersonZoom == 0.25 && motion.thirdPersonTargetZoom == 0.25)
        #expect(motion.thirdPersonSavedZoom == 0.5)
        #expect(!motion.isPointOfViewHeld)
        motion.pointOfView.press(in: .thirdPerson)
        #expect(motion.isPointOfViewHeld)
        #expect(motion.eyeSpringOffset == .zero)
    }
}
