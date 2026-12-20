// A push on the player's controller lasts 0.01 s and is replaced only by a larger one
// (docs/skyrim/physics/character-contacts.md).

@testable import OpenSkyPhysics
@testable import OpenSkyPlayer
import simd
import Testing

struct WalkControllerCharacterPushTests {
    @Test func aPushLastsOneHundredthOfASecondAndOnlyALargerOneReplacesIt() {
        var controller = WalkController(cameraPosition: .zero)
        controller.takeCharacterPush(SIMD2(25, 0))
        controller.takeCharacterPush(SIMD2(0, 10))
        #expect(controller.characterPush == SIMD2(25, 0))
        controller.takeCharacterPush(SIMD2(0, 30))
        #expect(controller.characterPush == SIMD2(0, 30))
        let step = controller.characterPushStep(dt: 1.0 / 60)
        #expect(abs(step.y - 30 * CharacterPush.seconds) < 1e-5)
        #expect(controller.characterPushSeconds == 0)
        #expect(controller.characterPushStep(dt: 1.0 / 60) == .zero)
    }
}
