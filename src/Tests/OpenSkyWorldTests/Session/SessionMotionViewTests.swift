// The seated look, Toggle POV, and eye spring values `SessionMotion` passes through to
// the state readouts. No game assets.

@testable import OpenSkyPlayer
@testable import OpenSkyWorld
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
