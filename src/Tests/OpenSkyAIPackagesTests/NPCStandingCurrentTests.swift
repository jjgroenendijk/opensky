// A current carries an actor that does not walk, by the rules of
// docs/skyrim/physics/water-physics.md#actors-in-a-current.

@testable import OpenSkyAIPackages
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct NPCStandingCurrentTests {
    private static let actor = ReferenceKey.plugin(name: "river.esm", objectID: 1)

    private static func river(surface: Float, speed: Float) -> NPCMovementWorld {
        var world = NPCMovementRuntimeTests.world()
        world.sampleWater = { _ in WaterReading(surface: surface, current: SIMD3(speed, 0, 0)) }
        return world
    }

    private static func drift(
        _ runtime: inout NPCMovementRuntime, in world: NPCMovementWorld
    ) -> Bool {
        runtime.drift(
            NPCMovementRuntimeTests.face(actor: actor, target: .zero),
            shape: ActorBodyShape(halfExtents: nil, sizing: .creature, scale: 1),
            configuration: .synthetic, world: world
        )
    }

    /// 500 units a second is over 7 Havok units, more than the knockdown speed of 3.75.
    @Test func aStrongCurrentCarriesAStandingActorUntilTheWaterEnds() {
        var runtime = NPCMovementRuntime()
        let river = Self.river(surface: 40, speed: 500)
        let started = Self.drift(&runtime, in: river)
        #expect(started)
        let again = Self.drift(&runtime, in: river)
        #expect(!again, "it slides already")
        for _ in 0 ..< 240 {
            runtime.advance(by: 1.0 / 60, world: river)
        }
        #expect(runtime.isSliding(Self.actor), "the push lasts longer than a knock")
        #expect((runtime.transform(for: Self.actor)?.position.x ?? 0) > 500)
        for _ in 0 ..< 10 {
            runtime.advance(by: 1.0 / 60, world: NPCMovementRuntimeTests.world())
        }
        #expect(!runtime.isSliding(Self.actor))
        #expect(runtime.readouts().first?.state == .halted)
    }

    @Test func aWeakCurrentCarriesOnlyASwimmer() {
        var runtime = NPCMovementRuntime()
        let wading = Self.drift(&runtime, in: Self.river(surface: 40, speed: 100))
        #expect(!wading)
        let deep = Self.river(surface: 300, speed: 100)
        let swimming = Self.drift(&runtime, in: deep)
        #expect(swimming)
        for _ in 0 ..< 60 {
            runtime.advance(by: 1.0 / 60, world: deep)
        }
        #expect((runtime.transform(for: Self.actor)?.position.x ?? 0) > 50)
        // Still water holds the swimmer up, and the slide ends there.
        for _ in 0 ..< 10 {
            runtime.advance(by: 1.0 / 60, world: Self.river(surface: 300, speed: 0))
        }
        #expect(!runtime.isSliding(Self.actor))
    }

    @Test func aRaceThatOnlySwimsAndARiddenActorStay() {
        var runtime = NPCMovementRuntime()
        var world = Self.river(surface: 300, speed: 500)
        world.waterPushRace = { _ in WaterPushRace(strongCurrent: 1, isSwimOnly: true) }
        let fish = Self.drift(&runtime, in: world)
        #expect(!fish)
        let dry = Self.drift(&runtime, in: NPCMovementRuntimeTests.world())
        #expect(!dry)
        _ = runtime.takeRidden(NPCMovementRuntimeTests.face(actor: Self.actor, target: .zero))
        let ridden = Self.drift(&runtime, in: Self.river(surface: 300, speed: 500))
        #expect(!ridden)
    }
}
