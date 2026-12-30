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

    @discardableResult
    private func soak(
        _ actors: [CombatActorObservation], marks: [ReferenceKey: ActorWaterMark] = [:]
    ) -> [ReferenceKey: ActorWaterMark] {
        var marks = marks
        ActorBreathStep(game: host).advanceDamagingWater(
            delta: 1, actors: actors, marks: &marks, holder: { _ in nil }
        )
        return marks
    }

    @Test func onlyALivingActorsWaterMarkChanges() {
        let dead = ReferenceKey.generated(5)
        let old = ActorWaterMark(isWet: true, isDangerousCell: true)
        let actors = [Self.actor(Self.mudcrab), Self.actor(dead, dead: true)]
        let dry = soak(actors, marks: [Self.mudcrab: old, dead: old])
        #expect(dry == [dead: old])
        host.fakeStreamer.collision.waterResult = WaterReading(surface: 500)
        #expect(soak(actors)[Self.mudcrab] == ActorWaterMark(isWet: true, isDangerousCell: false))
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
        var marks: [ReferenceKey: ActorWaterMark] = [:]
        ActorBreathStep(game: host).advanceDamagingWater(
            delta: 0, actors: [], marks: &marks, holder: { _ in nil }
        )
        #expect(host.fakeCombat.applyEnvironmentDamageCalls.isEmpty)
    }
}
