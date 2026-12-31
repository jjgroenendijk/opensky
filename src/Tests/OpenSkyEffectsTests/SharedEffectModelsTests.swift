// At most three effects show one of the prepared models at once
// (docs/skyrim/physics/impulses.md#shared-splash-models).

@testable import OpenSkyEffects
import OpenSkyEngineTesting
import OpenSkyFormatsTesting
import OpenSkyGameData
@testable import OpenSkyRendering
import simd
import Testing

@MainActor
struct SharedEffectModelsTests {
    private static let splash = VisualEffectSpec(
        name: "Splash", artModel: "Effects\\waterSplash.nif", membrane: nil
    )

    private static func runtime() -> VisualEffectRuntime {
        var runtime = VisualEffectRuntime()
        runtime.sharedModels = SharedModelLimit(paths: ["", "Effects\\waterSplash.nif"])
        return runtime
    }

    @discardableResult
    private static func show(
        _ runtime: inout VisualEffectRuntime, _ spec: VisualEffectSpec = splash,
        at x: Float = 0, for seconds: Float = 1
    ) -> Int? {
        runtime.attach(spec, to: .point(SIMD3(x, 0, 0)), cause: .impact, duration: seconds)
    }

    @Test func aFourthEffectShowsNothingUntilOneEnds() {
        var runtime = Self.runtime()
        for index in 0 ..< 3 {
            #expect(Self.show(&runtime, at: Float(index)) != nil)
            runtime.advance(0.1)
        }
        let sameFile = VisualEffectSpec(
            name: "Splash", artModel: "data/MESHES/effects/WaterSplash.nif", membrane: nil
        )
        #expect(Self.show(&runtime, sameFile) == nil)
        runtime.advance(0.75)
        #expect(Self.show(&runtime, sameFile) != nil)
    }

    @Test func theCoordinatorTakesTheLimitOfTheSession() {
        let effects = EffectsCoordinator()
        let limit = SharedModelLimit(paths: ["effects/watersplash.nif"])
        effects.limitShared(limit)
        #expect(effects.visualEffects.sharedModels == limit)
    }

    /// Two in one update take one object: the later place, and the earlier end.
    @Test func twoInOneUpdateShareAnObject() {
        var runtime = Self.runtime()
        Self.show(&runtime, at: 1, for: 0.5)
        Self.show(&runtime, at: 2, for: 3)
        #expect(runtime.instances.map(\.anchor) == [.point(SIMD3(2, 0, 0))])
        #expect(runtime.instances.first?.duration == 0.5)
    }

    @Test func otherModelsHaveNoLimit() {
        var runtime = Self.runtime()
        let spark = VisualEffectSpec(name: "Spark", artModel: "fx/spark.nif", membrane: nil)
        for _ in 0 ..< 5 {
            Self.show(&runtime, spark)
        }
        #expect(runtime.instances.count == 5)
    }

    @Test func theScaleSizesTheModel() {
        var runtime = VisualEffectRuntime()
        var small = Self.splash
        small.scale = 0.4
        Self.show(&runtime, small)
        let model = runtime.models { _ in matrix_identity_float4x4 }.first
        #expect(model?.transform.columns.0.x == 0.4)
        #expect(model?.transform.columns.3 == SIMD4(0, 0, 0, 1))
    }

    @Test func theSettingsNameTheModels() throws {
        let vanilla = SharedEffectModels.resolve(store: GameSettingStore(plugins: []))
        #expect(vanilla == SharedModelLimit(paths: ["effects/watersplash.nif"]))
        let store = try GameSettingFixture.store(["sBloodParticleDefault": .text("fx/blood.nif")])
        #expect(SharedEffectModels.resolve(store: store) { _ in "fx/blood.nif" }
            == SharedModelLimit(paths: ["effects/watersplash.nif", "fx/blood.nif"]))
    }
}
