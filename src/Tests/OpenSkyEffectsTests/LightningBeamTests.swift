// A beam projectile's display: its fade, stretch, relaunch count, and how the coordinator
// ages it (docs/skyrim/magic/lightning-beams.md).

import Foundation
@testable import OpenSkyEffects
import OpenSkyFormatsESM
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct LightningBeamTests {
    static func beam(
        length: Float = 1200,
        fullTime: Float = 0.3,
        fade: Float = 0.5
    ) -> LightningBeam {
        LightningBeam(
            model: "magic/lightningbolt02.nif", light: nil, caster: .player, node: nil,
            origin: .zero, direction: SIMD3(0, 1, 0), length: length, fullTime: fullTime,
            fade: fade
        )
    }

    @Test func aHeldBeamStaysFullThenFadesOverTheFade() {
        var beam = Self.beam()
        beam.elapsed = 0.3
        #expect(beam.alpha == 1)
        beam.elapsed = 0.55
        #expect(abs(beam.alpha - 0.5) < 1e-5)
        beam.elapsed = 0.8
        #expect(beam.isGone)
    }

    @Test func aFireAndForgetBeamFadesFromLaunch() {
        var beam = Self.beam(fullTime: 0)
        beam.elapsed = 0.25
        #expect(abs(beam.alpha - 0.5) < 1e-5)
        var instant = Self.beam(fullTime: 0, fade: 0)
        #expect(!instant.isGone)
        instant.elapsed = 0.01
        #expect(instant.isGone)
    }

    @Test func aHeldBeamStaysFullForTwoRelaunchIntervals() {
        #expect(LightningBeam.heldFullTime(relaunch: 0.5) == 1)
    }

    @Test func noBeamOutlivesFiveSeconds() {
        var beam = Self.beam(fullTime: 10)
        beam.elapsed = 5
        #expect(beam.alpha == 1)
        #expect(beam.isGone)
    }

    @Test func aHeldSpellLaunchesOnceThenEachInterval() {
        #expect(LightningBeam.launches(held: 0, relaunch: 0.15) == 1)
        #expect(LightningBeam.launches(held: 0.149, relaunch: 0.15) == 1)
        #expect(LightningBeam.launches(held: 0.31, relaunch: 0.15) == 3)
        #expect(LightningBeam.launches(held: 2, relaunch: 0) == 1)
    }

    private final class AimingWorld: EffectsWorld {
        var aim: SIMD3<Float>? = SIMD3(1, 0, 0)
        var effectCamera: VisualEffectRuntime.CameraPose? {
            nil
        }

        func effectTransform(of _: ReferenceKey) -> float4x4? {
            nil
        }

        func beamAim(of _: ReferenceKey) -> SIMD3<Float>? {
            aim
        }

        func membraneTarget(of _: ReferenceKey) -> MembraneTarget? {
            nil
        }

        func detonateEffectExplosion(_: ReferenceKey, at _: SIMD3<Float>) {}
    }

    /// A caster that no longer aims leaves its beam as it was.
    @Test func aBeamTurnsWithTheAimAndKeepsItsLength() {
        let world = AimingWorld()
        let effects = EffectsCoordinator(world: world)
        effects.showBeam(Self.beam())
        effects.ageBeams(0.1)
        #expect(effects.beams.first?.direction == SIMD3(1, 0, 0))
        world.aim = SIMD3(0, 0, 1)
        effects.ageBeams(0.1)
        #expect(effects.beams.first?.direction == SIMD3(0, 0, 1))
        #expect(effects.beams.first?.length == 1200)
        world.aim = nil
        effects.ageBeams(0.1)
        #expect(effects.beams.first?.direction == SIMD3(0, 0, 1))
    }

    @Test func theCoordinatorAgesAndDropsBeams() {
        let effects = EffectsCoordinator()
        effects.showBeam(Self.beam())
        effects.showBeam(Self.beam(fullTime: 0, fade: 0))
        #expect(effects.beams.map(\.id) == [1, 2])
        effects.ageBeams(0.5)
        #expect(effects.beams.count == 1)
        effects.ageBeams(0.4)
        #expect(effects.beams.isEmpty)
    }
}
