// An explosion starts with its model, hits at the model's hit time, and ends after its life
// (docs/skyrim/combat/explosions.md#the-life-of-an-explosion).

@testable import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct ExplosionTimelineTests {
    private static let npc = ReferenceKey.generated(3)
    private static let sound = ReferenceKey.generated(4)
    private static let light = ReferenceKey.generated(5)
    private static let hazard = ReferenceKey.generated(6)

    private let world = FakeExplosionWorld()

    private func spec(model: String? = "fx/blast.nif") -> ExplosionSpec {
        var spec = ExplosionSpec(
            name: "Blast", damage: 40, radius: 200, sounds: [Self.sound],
            placement: .hazard(Self.hazard), model: model
        )
        spec.light = Self.light
        return spec
    }

    private func runtime() -> ExplosionRuntime {
        world.targets = [MeleeTarget(key: Self.npc, feet: .zero)]
        return ExplosionRuntime(world: world)
    }

    @Test func theDamageWaitsForTheHitTime() {
        world.modelState = .loaded(ExplosionModelTiming(hitSeconds: 0.25, sequenceEnd: 4))
        let runtime = runtime()
        let first = runtime.detonate(spec(), at: .zero, cause: .debug)
        #expect(first.soundsPlayed == 1)
        #expect(first.damaged.isEmpty)
        #expect(world.sounds == [Self.sound])
        #expect(world.modelSeconds == [4])
        #expect(world.lightSeconds == [2])

        runtime.advance(0.125)
        runtime.advance(0.125)
        #expect(world.damage.isEmpty)
        runtime.advance(0.125)
        #expect(world.damage == [Self.npc: 40])
        #expect(runtime.reports.last?.damaged == [Self.npc: 40])
        runtime.advance(1)
        #expect(world.damage == [Self.npc: 40], "it hits once")
        #expect(world.sounds.count == 1)
    }

    @Test func anExplosionEndsAfterItsLife() {
        let runtime = runtime()
        runtime.detonate(spec(), at: .zero, cause: .debug)
        runtime.advance(3)
        #expect(runtime.live.count == 1)
        runtime.advance(0)
        #expect(runtime.live.count == 1)
        runtime.advance(0.5)
        #expect(runtime.live.isEmpty)
    }

    @Test func nothingButThePlacedObjectComesBeforeTheModel() {
        world.modelState = .loading
        let runtime = runtime()
        #expect(runtime.detonate(spec(), at: .zero, cause: .debug).hazardPlaced)
        runtime.advance(10)
        #expect(world.hazards == [Self.hazard])
        #expect(world.sounds.isEmpty)
        #expect(world.damage.isEmpty)

        // The age counts from the start, so the wait costs no life.
        world.modelState = .loaded(ExplosionModelTiming())
        runtime.advance(1)
        #expect(world.sounds == [Self.sound])
        #expect(world.damage == [Self.npc: 40])
        #expect(runtime.live.count == 1)
    }

    @Test(arguments: [nil, "fx/broken.nif"])
    func withoutAModelOnlyThePlacedObjectIsMade(model: String?) {
        world.modelState = .failed
        let runtime = runtime()
        let report = runtime.detonate(spec(model: model), at: .zero, cause: .debug)
        #expect(report.hazardPlaced)
        #expect(report.soundsPlayed == 0)
        #expect(runtime.live.isEmpty)
        #expect(world.models.isEmpty)
        #expect(world.lights.isEmpty)
        #expect(world.damage.isEmpty)
    }

    @Test func anNPCIsLeftOutOfItsOwnBlastAndThePlayerIsNot() {
        var enchanted = spec()
        enchanted.enchantment = .generated(8)
        world.targets = [
            MeleeTarget(key: Self.npc, feet: .zero), MeleeTarget(key: .player, feet: .zero)
        ]
        let runtime = ExplosionRuntime(world: world)
        runtime.detonate(
            enchanted, at: .zero, cause: .spell, origin: ExplosionOrigin(shooter: Self.npc)
        )
        #expect(world.enchantments.last?.targets == [.player])
        runtime.detonate(
            enchanted, at: .zero, cause: .spell, origin: ExplosionOrigin(shooter: .player)
        )
        #expect(world.enchantments.last?.targets == [Self.npc, .player])
        #expect(world.damage[.player] == 40)
        #expect(world.damage[Self.npc] == 40)
    }

    /// Only the position counts: a tall actor whose feet are out of reach takes nothing.
    @Test func theFalloffCountsToTheFeet() {
        let runtime = runtime()
        runtime.detonate(spec(), at: SIMD3(0, 0, 201), cause: .debug)
        #expect(world.damage.isEmpty)
        runtime.detonate(spec(), at: SIMD3(0, 0, 100), cause: .debug)
        #expect(world.damage == [Self.npc: 30])
    }
}
