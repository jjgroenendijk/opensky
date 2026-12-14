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

    @Test func theViewStartsAtTheFramingZoomAndTheSpringAtRest() {
        let motion = SessionMotion()
        #expect(abs(motion.pointOfView.distance - ThirdPersonCamera.orbitDistance) < 1e-3)
        #expect(motion.thirdPersonZoom == motion.thirdPersonTargetZoom)
        #expect(!motion.isPointOfViewHeld)
        motion.pointOfView.press(in: .thirdPerson)
        #expect(motion.isPointOfViewHeld)
        #expect(motion.eyeSpringOffset == .zero)
    }
}
