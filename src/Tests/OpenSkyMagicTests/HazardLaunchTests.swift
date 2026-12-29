// A launched hazard's radius and lifetime, and the spacing and interval rules for a
// new launch. Rules: docs/skyrim/formats/hazards.md.

import Foundation
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
@testable import OpenSkyMagic
import OpenSkyMagicInterface
import OpenSkyPhysics
import Testing

struct HazardLaunchTests {
    private static func spec(inherits: Bool) -> HazardSpec {
        var spec = HazardRuntimeTests.spec(radius: 5 * HazardSpec.unitsPerFoot, lifetime: 30)
        spec.inheritsRadius = inherits
        spec.inheritsDuration = inherits
        return spec
    }

    /// A 10-foot area and a 6 s duration on a 5-foot `HAZD` with both flags: 220 units, 6 s.
    @Test func aLaunchsAreaAndDurationWinWithTheFlags() {
        let launch = HazardLaunch(creator: .player, area: 10, duration: 6)
        let launched = Self.spec(inherits: true).launched(launch)
        #expect(launched.radius == 220)
        #expect(launched.lifetime == 6)
        let plain = Self.spec(inherits: false).launched(launch)
        #expect(plain.radius == 110)
        #expect(plain.lifetime == 30)
    }

    @Test func aZeroAreaOrDurationKeepsTheHazardValues() {
        let launched = Self.spec(inherits: true)
            .launched(HazardLaunch(creator: .player, area: 0, duration: 0))
        #expect(launched.radius == 110)
        #expect(launched.lifetime == 30)
    }

    /// Spacing is radius x sqrt(0.8): about 98 units for a 110-unit hazard.
    @Test func aProjectileCopyTooNearTheSameCreatorsIsNotMade() {
        let spec = Self.spec(inherits: false)
        var runtime = HazardRuntime()
        runtime.place(
            spec, id: HazardRuntimeTests.id(1), at: .zero, source: .spawned, creator: .player
        )
        var launch = HazardLaunch(creator: .player, area: 0, duration: 0)
        launch.fromProjectile = true
        let settings = HazardLaunchSettings()
        #expect(!runtime.admits(spec, at: SIMD3(90, 0, 0), launch: launch, settings: settings))
        #expect(runtime.admits(spec, at: SIMD3(100, 0, 0), launch: launch, settings: settings))
        launch.creator = HazardRuntimeTests.npc
        #expect(runtime.admits(spec, at: SIMD3(90, 0, 0), launch: launch, settings: settings))
    }

    @Test func aConcentrationLaunchWaitsTheMinimumInterval() {
        let spec = Self.spec(inherits: false)
        var runtime = HazardRuntime()
        runtime.place(spec, id: HazardRuntimeTests.id(1), at: .zero, source: .spawned)
        var launch = HazardLaunch(creator: .player, area: 0, duration: 0)
        launch.isConcentration = true
        let far = SIMD3<Float>(1000, 0, 0)
        #expect(!runtime.admits(spec, at: far, launch: launch, settings: HazardLaunchSettings()))
        _ = runtime.step(0.1, among: HazardCandidates([]))
        #expect(runtime.admits(spec, at: far, launch: launch, settings: HazardLaunchSettings()))
    }
}

struct HazardLaunchSettingsTests {
    @Test func theHazardSettingsComeFromTheGameSettings() throws {
        let file = try GameSettingFixture.plugin(settings: [
            "fHazardSpacingMult": .float(0.5), "fHazardMinimumSpawnInterval": .float(0.3)
        ])
        let settings = HazardLaunchSettings.resolve(
            store: GameSettingStore(plugins: [("H.esp", file)])
        )
        #expect(settings.spacingMultiplier == 0.5)
        #expect(settings.minimumSpawnInterval == 0.3)
    }
}

/// A world that keeps the default launch settings.
@MainActor
private final class PlainHazardWorld: HazardWorld {
    func hazardCandidates() -> [MeleeTarget] {
        []
    }

    func hazardPayload(spell _: ReferenceKey, hazard _: ReferenceKey) -> SpellPayload? {
        nil
    }

    func actor(_: ReferenceKey, hasSpell _: ReferenceKey) -> Bool {
        false
    }

    func applySpellHit(_: SpellHit) -> SpellHitReport {
        SpellHitReport()
    }
}

@MainActor
struct HazardWorldDefaultsTests {
    @Test func aWorldWithoutSettingsUsesTheDefaults() {
        #expect(PlainHazardWorld().hazardLaunchSettings == HazardLaunchSettings())
        #expect(PlainHazardWorld().hazardCause(of: .generated(1)) == nil)
        #expect(PlainHazardWorld().hazardCell(at: .zero) == nil)
        PlainHazardWorld().touchRunes(RuneTouch(from: .zero, to: .one))
        #expect(PlainHazardWorld().actor(.player, isHostileTo: .generated(1)))
        #expect(PlainHazardWorld().grounded(SIMD3(1, 2, 3)) == SIMD3(1, 2, 3))
    }
}
