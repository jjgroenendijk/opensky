// An Invisibility effect bends the light behind its actor and keeps the body's drawn alpha at 1.
// The strength changes only as effects start and end
// (docs/skyrim/camera/actor-camera-fade.md#refraction).

import OpenSkyEngineTesting
import OpenSkyFormatsTesting
import OpenSkyRenderCore
import Testing

struct InvisibilityRefractionTests {
    private static func refraction(
        _ effects: [UInt64: Bool] = [:], value: Float = 0
    ) -> InvisibilityRefraction {
        InvisibilityRefraction(effects: effects, invisibility: value, maximum: 0.5)
    }

    private static func near(_ strength: Float?, _ expected: Float) -> Bool {
        strength.map { abs($0 - expected) < 1e-5 } ?? false
    }

    @Test(arguments: [(Float(100), Float(0.01)), (50, 0.255), (250, 0.01)])
    func theStrengthFallsAsTheActorGetsMoreInvisible(invisibility: Float, strength: Float) {
        #expect(Self.near(Self.refraction([1: true], value: invisibility).strength, strength))
    }

    @Test func aVisibleActorBendsNothing() {
        #expect(Self.refraction().strength == nil)
        #expect(Self.refraction([1: true]).strength == nil, "seen first with a value of 0")
    }

    @Test func aLoadCountsAHeldBackEffectButNotAValueAlone() {
        #expect(Self.near(Self.refraction([1: false], value: 40).strength, 0.304))
        #expect(Self.refraction(value: 40).strength == nil)
    }

    /// Two vanilla effects give 1 each. The end of one divides the value left by 100 twice.
    @Test func onlyAStartOrAnEndChangesTheStrength() {
        var refraction = Self.refraction()
        refraction.follow(effects: [1: true], invisibility: 1, maximum: 0.5)
        #expect(Self.near(refraction.strength, 0.4951))
        refraction.follow(effects: [1: true], invisibility: 80, maximum: 0.5)
        #expect(Self.near(refraction.strength, 0.4951), "a script changed the value")
        refraction.follow(effects: [1: true, 2: true], invisibility: 2, maximum: 0.5)
        #expect(Self.near(refraction.strength, 0.4902))
        refraction.follow(effects: [1: false, 2: true], invisibility: 1, maximum: 0.5)
        #expect(Self.near(refraction.strength, 0.499_951))
        refraction.follow(effects: [:], invisibility: 0, maximum: 0.5)
        #expect(refraction.strength == nil)
    }

    @Test func aStartWithNoValueBendsTheMost() {
        var refraction = Self.refraction()
        refraction.follow(effects: [1: true], invisibility: 0, maximum: 0.5)
        #expect(refraction.strength == 0.5)
    }

    @Test func theMaximumIsASetting() throws {
        let store = try GameSettingFixture.store(["fInvisibilityMaxRefraction": .float(0.8)])
        #expect(InvisibilityRefraction.maximum(store: store) == 0.8)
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
