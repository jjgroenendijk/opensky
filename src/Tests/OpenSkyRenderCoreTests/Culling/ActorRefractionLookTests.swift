// An Invisibility effect bends the light behind its actor and keeps the body's drawn alpha at 1
// (docs/skyrim/camera/actor-camera-fade.md#refraction).

import OpenSkyRenderCore
import Testing

struct ActorRefractionLookTests {
    @Test(arguments: [(Float(100), Float(0.01)), (50, 0.255), (250, 0.01)])
    func theStrengthFallsAsTheActorGetsMoreInvisible(invisibility: Float, strength: Float) throws {
        let refraction = try #require(
            ActorCameraFade.Look.refraction(invisibility: invisibility, maximum: 0.5)
        )
        #expect(abs(refraction - strength) < 1e-5)
    }

    @Test func aVisibleActorBendsNothing() {
        #expect(ActorCameraFade.Look.refraction(invisibility: 0, maximum: 0.5) == nil)
    }

    @Test func aRefractedActorIsNotMadeThin() {
        var fade = ActorCameraFade()
        var look = ActorCameraFade.Look()
        look.invisibility = 100
        func run(_ look: ActorCameraFade.Look) {
            for _ in 0 ..< 66 {
                fade.advance(scene: nil, looks: [7: look], seconds: 1.0 / 60) { _ in .inView }
            }
        }
        run(look)
        #expect(fade.fadeOuts[7] == 1)
        look.refraction = 0.01
        run(look)
        #expect(fade.fadeOuts[7] == nil)
    }
}
