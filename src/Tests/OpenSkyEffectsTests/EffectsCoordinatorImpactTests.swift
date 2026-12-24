// An impact through the effects coordinator: its model as a timed effect, its decal
// on a struck actor or the ground under it, and the switches that turn each off.

import Foundation
@testable import OpenSkyAudio
@testable import OpenSkyEffects
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsTesting
import OpenSkyMagicInterface
@testable import OpenSkyRenderCore
@testable import OpenSkyRendering
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
private final class FeetWorld: EffectsWorld {
    var effectCamera: VisualEffectRuntime.CameraPose?

    func effectTransform(of _: ReferenceKey) -> float4x4? {
        var transform = matrix_identity_float4x4
        transform.columns.3 = SIMD4(10, 20, -5, 1)
        return transform
    }

    func membraneTarget(of _: ReferenceKey) -> MembraneTarget? {
        nil
    }

    private(set) var blasts: [SIMD3<Float>] = []

    func detonateEffectExplosion(_: ReferenceKey, at position: SIMD3<Float>) {
        blasts.append(position)
    }

    func beamAim(of _: ReferenceKey) -> SIMD3<Float>? {
        nil
    }
}

@MainActor
struct EffectsCoordinatorImpactTests {
    static let decal = ImpactDecal(
        diffusePath: "Effects\\Blood01.dds", decal: DecalData(width: 10 ... 10, height: 6 ... 6)
    )

    static func impact(model: String?) throws -> Impact {
        var fields = Data()
        if let model {
            fields += ESMFixture.field("MODL", ESMFixture.zstring(model))
        }
        let bytes = ESMFixture.record("IPCT", formID: 0x300, data: fields)
        let children = try ESMGroup.parseChildren(in: bytes, range: 0 ..< bytes.count)
        guard case let .record(record)? = children.first else { throw ESMError.malformed("none") }
        return try Impact(record: record)
    }

    @Test func aLoneDecalShowsNoModel() throws {
        let effects = EffectsCoordinator(world: FeetWorld())
        var decal = Self.decal
        for isAlone in [true, false] {
            decal.isAlone = isAlone
            try effects.showImpact(
                Self.impact(model: "Impacts\\Spark.nif"), decal: decal, at: .zero,
                on: .surface(normal: SIMD3(1, 0, 0))
            )
            #expect(effects.visualEffects.instances.isEmpty == isAlone)
            #expect(effects.decalsChanged)
        }
    }

    @Test func aBlastOnAnActorGoesOffAtItsFeet() {
        let world = FeetWorld()
        world.detonateEffectExplosion(EffectExplosion(
            explosion: .player, actor: .player, caster: .player
        ))
        #expect(world.blasts == [SIMD3(10, 20, -5)])
    }

    @Test func anActorHitMarksTheActorWhileSkinDecalsAreOn() throws {
        let world = FeetWorld()
        let effects = EffectsCoordinator(world: world)
        try effects.showImpact(
            Self.impact(model: nil), decal: Self.decal, at: SIMD3(12, 22, 60), on: .actor(.player)
        )
        #expect(effects.skinDecals.decals.decals.count == 1)
        #expect(Array(effects.skinDecals.owners.values) == [.player])
        #expect(effects.decals.decals.isEmpty)
    }

    @Test func anActorKeepsOnlyItsLimitOfMarks() throws {
        let world = FeetWorld()
        let effects = EffectsCoordinator(world: world)
        effects.skinDecalsPerActor = 2
        #expect(effects.skinDecalsPerActor == 2)
        for height: Float in [40, 50, 60] {
            try effects.showImpact(
                Self.impact(model: nil), decal: Self.decal, at: SIMD3(12, 22, height),
                on: .actor(.player)
            )
        }
        #expect(effects.skinDecals.decals.decals.count == 2)
    }

    @Test func anActorHitShowsTheModelAndMarksTheGroundUnderIt() throws {
        let world = FeetWorld()
        let effects = EffectsCoordinator(world: world)
        effects.skinDecalsEnabled = false
        try effects.showImpact(
            Self.impact(model: "Effects\\ImpactEffects\\Blood.nif"),
            decal: Self.decal, at: SIMD3(12, 22, 60), on: .actor(.player)
        )

        #expect(effects.visualEffects.instances.map(\.cause) == [.impact])
        let decal = try #require(effects.decals.decals.first)
        #expect(decal.look.texture == "textures/effects/blood01.dds")
        #expect(abs(decal.center.z - (-5 + DecalRuntime.surfaceOffset)) < 1e-4)
        #expect(SIMD2(decal.center.x, decal.center.y) == SIMD2(12, 22))
        #expect(effects.impactCount == 1)
        #expect(effects.lastImpact?.decal == Self.decal)
    }

    /// The model turns with the decal's direction although the decal is left out.
    @Test func aLeftOutDecalStillShowsTheModel() throws {
        let effects = EffectsCoordinator(world: FeetWorld())
        var decal = Self.decal
        decal.isLeftOut = true
        try effects.showImpact(
            Self.impact(model: "Effects\\Dust.nif"),
            decal: decal,
            at: .zero,
            on: .ground
        )
        #expect(effects.visualEffects.instances.count == 1)
        #expect(effects.decals.decals.isEmpty)
    }

    @Test func aProjectileLeavesNoMarkFarFromTheCamera() {
        let world = FeetWorld()
        let effects = EffectsCoordinator(world: world)
        #expect(
            effects.showsProjectileMark(at: SIMD3(9000, 0, 0), limitDivisor: 1),
            "no camera, no limit"
        )
        world.effectCamera = VisualEffectRuntime.CameraPose(eye: SIMD3(100, 0, 0), target: .zero)
        #expect(effects.showsProjectileMark(at: SIMD3(2148, 0, 0), limitDivisor: 1))
        #expect(effects.showsProjectileMark(at: SIMD3(612, 0, 0), limitDivisor: 4))
        #expect(!effects.showsProjectileMark(at: SIMD3(613, 0, 0), limitDivisor: 4))
        #expect(!effects.showsProjectileMark(at: SIMD3(2149, 0, 0), limitDivisor: 1))
    }

    @Test func sprayedBloodLeavesItsDecalAloneOnTheSurface() {
        let effects = EffectsCoordinator()
        #expect(effects.placeImpactDecal(Self.decal, at: SIMD3(1, 2, 3), normal: SIMD3(0, 0, 1)))
        #expect(effects.decals.decals.count == 1)
        #expect(effects.visualEffects.instances.isEmpty)
        effects.decalsEnabled = false
        #expect(!effects.placeImpactDecal(Self.decal, at: .zero, normal: SIMD3(0, 0, 1)))
    }

    @Test func theSwitchesTurnModelsAndDecalsOff() throws {
        let effects = EffectsCoordinator()
        effects.impactModelsEnabled = false
        effects.decalsEnabled = false
        try effects.showImpact(
            Self.impact(model: "Effects\\Dust.nif"), decal: Self.decal, at: .zero, on: .ground
        )
        #expect(effects.visualEffects.instances.isEmpty)
        #expect(effects.decals.decals.isEmpty)
    }

    @Test func repeatingNeedsAnImpactFirst() throws {
        let world = FeetWorld()
        let effects = EffectsCoordinator(world: world)
        #expect(!effects.repeatLastImpact())
        try effects.showImpact(Self.impact(model: nil), decal: Self.decal, at: .zero, on: .ground)
        #expect(effects.repeatLastImpact())
        #expect(effects.decals.decals.count == 2)
        withExtendedLifetime(world) {}
    }

    @Test func aFlashLightFadesAndGoes() {
        let effects = EffectsCoordinator()
        let light = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x900)
        effects.addFlashLight(FlashLight(light: light, position: SIMD3(1, 2, 3), duration: 2))
        effects.addFlashLight(FlashLight(light: light, position: .zero, duration: 0))
        #expect(effects.flashLights.count == 1)
        effects.ageFlashLights(0.5)
        #expect(effects.flashLights.first?.strength == 0.75)
        effects.ageFlashLights(2)
        #expect(effects.flashLights.isEmpty)
        for _ in 0 ... EffectsCoordinator.flashLightLimit {
            effects.addFlashLight(FlashLight(light: light, position: .zero, duration: 1))
        }
        #expect(effects.flashLights.count == EffectsCoordinator.flashLightLimit)
    }

    @Test func aMuzzleFlashShowsItsLightForItsTime() {
        let effects = EffectsCoordinator()
        let light = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x901)
        let flash = MuzzleFlash(model: nil, light: light, duration: 0.5)
        effects.showMuzzleFlash(flash, at: SIMD3(1, 2, 3), along: SIMD3(0, 1, 0))
        #expect(effects.flashLights == [FlashLight(
            light: light,
            position: SIMD3(1, 2, 3),
            duration: 0.5
        )])
    }
}
