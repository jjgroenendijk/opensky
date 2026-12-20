// An actor wet in damaging water loses health and reacts to the pain; a dead actor and
// dry ground cost nothing (docs/skyrim/world/walk-mode.md).

@testable import OpenSkyActorAdapters
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkySessionTesting
import simd
import Testing

@MainActor
struct ActorDamagingWaterTests {
    private let host = ActorHost()
    private static let mudcrab = ReferenceKey.generated(4)

    private static func actor(_ key: ReferenceKey, dead: Bool = false) -> CombatActorObservation {
        CombatActorObservation(key: key, feet: .zero, isDead: dead)
    }

    private func soak(_ actors: [CombatActorObservation]) {
        ActorBreathStep(game: host)
            .advanceDamagingWater(delta: 1, actors: actors, holder: { _ in nil })
    }

    @Test func anActorInDamagingWaterLosesHealthAndFeelsPain() {
        var water = WaterReading(surface: 500)
        water.damagePerSecond = 10
        host.fakeStreamer.collision.waterResult = water
        host.fakeCombat.applyEnvironmentDamageResult = true
        soak([Self.actor(Self.mudcrab), Self.actor(.generated(5), dead: true)])
        #expect(host.fakeCombat.applyEnvironmentDamageCalls.map(\.target) == [Self.mudcrab])
        #expect(host.fakeCombat.reactToPainCalls.map(\.cause) == [.damagingWater])
    }

    @Test func dryGroundAndHarmlessWaterCostNothing() {
        soak([Self.actor(Self.mudcrab)])
        host.fakeStreamer.collision.waterResult = WaterReading(surface: 500)
        soak([Self.actor(Self.mudcrab)])
        ActorBreathStep(game: host).advanceDamagingWater(delta: 0, actors: [], holder: { _ in nil })
        #expect(host.fakeCombat.applyEnvironmentDamageCalls.isEmpty)
    }
}
