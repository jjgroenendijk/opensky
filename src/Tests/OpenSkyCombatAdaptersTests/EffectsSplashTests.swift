// What a splash shows: its particle, its scale, and its ripples
// (docs/skyrim/physics/impulses.md).

import Foundation
import OpenSkyCombat
@testable import OpenSkyCombatAdapters
import OpenSkyCombatInterface
import OpenSkyEngineTesting
import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkyRendering
import OpenSkySessionTesting
import simd
import Testing

@MainActor
struct EffectsSplashTests {
    private let host = CombatHost()
    private let renderer: FakeRendererPort
    private let adapter: EffectsWorldAdapter

    init() throws {
        renderer = try #require(FakeRendererPort())
        host.fakeStreamer.dynamicBodiesValue = DynamicBodyWorld()
        host.renderer = renderer
        host.gameSession = FakeGameSessionPort()
        adapter = EffectsWorldAdapter(game: host, now: { Date(timeIntervalSince1970: 0) })
    }

    private func splash(_ kind: SplashKind, at position: SIMD3<Float> = .zero) -> SplashEvent {
        var splash = SplashEvent(
            source: nil, position: position, model: "splash.nif", weight: .silent, scale: 0.75
        )
        splash.kind = kind
        return splash
    }

    @Test(arguments: [(SplashKind.body, 2), (.cone, 1), (.explosion, 0)])
    func theKindPicksTheRipples(kind: SplashKind, ripples: Int) {
        adapter.showSplash(splash(kind))
        #expect(renderer.waterRipplesAdded.count == ripples)
        #expect(host.fakeEffects.showModelCalls.map(\.look.scale) == [0.75])
    }

    /// The ripple map reaches 512 units from the player along each axis.
    @Test func aFarSplashLeavesNoRipple() {
        adapter.showSplash(splash(.cone, at: SIMD3(500, 500, 0)))
        #expect(renderer.waterRipplesAdded.count == 1)
        adapter.showSplash(splash(.cone, at: SIMD3(520, 0, 0)))
        #expect(renderer.waterRipplesAdded.count == 1)
        #expect(host.fakeEffects.showModelCalls.count == 2)
    }

    @Test func thePlayersDamagingWaterHidesEveryParticleButAnExplosions() {
        host.fakeStreamer.collision.waterResult = WaterReading(surface: 0, isDangerous: true)
        adapter.showSplash(splash(.body))
        #expect(host.fakeEffects.showModelCalls.isEmpty)
        adapter.showSplash(splash(.explosion))
        #expect(host.fakeEffects.showModelCalls.count == 1)
    }

    @Test func anActorSplashStartsOneRipple() {
        adapter.showActorSplash(ActorSplash(
            source: .generated(1), surface: SIMD3(0, 0, 10), feet: .zero, model: "splash.nif",
            humanoidVolume: 0.5, weight: .light, scale: 0.4
        ))
        #expect(renderer.waterRipplesAdded == [.zero])
        #expect(host.fakeEffects.showModelCalls.map(\.look.scale) == [1, 0.4])
    }
}
