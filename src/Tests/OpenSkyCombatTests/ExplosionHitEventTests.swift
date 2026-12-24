// The two `OnHit` events of an explosion, and what its cause reaches
// (docs/skyrim/combat/explosions.md#the-onhit-events).

import Foundation
@testable import OpenSkyCombat
import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
@testable import OpenSkyPhysics
import Testing

@MainActor
struct ExplosionHitEventTests {
    private static let npc = ExplosionOriginTests.npc
    private static let barrel = ExplosionOriginTests.barrel

    /// `OnHit` comes for everything in the radius, a second one for each damaged actor.
    @Test func anActorGetsTwoHitEventsAndAnObjectOne() throws {
        let shots = FakeProjectileWorld()
        let projectiles = ProjectileRuntime(settings: .synthetic, world: shots)
        let world = FakeOriginExplosionWorld()
        world.targets = [
            MeleeTarget(key: .player, feet: .zero), MeleeTarget(key: Self.npc, feet: .zero)
        ]
        world.objects = [MeleeTarget(key: Self.barrel, feet: .zero)]
        let runtime = try ExplosionOriginTests.runtime(world)
        projectiles.explosions = runtime
        var spec = ExplosionOriginTests.blast
        spec.form = FormID(0x900)
        var origin = ExplosionOrigin(shooter: .player)
        runtime.detonate(spec, at: .zero, cause: .projectile, origin: origin)
        #expect(world.contacts.map(\.target) == [.player, Self.npc, Self.barrel])
        #expect(world.contacts.allSatisfy { $0.aggressor == .player && $0.isBlast })
        #expect(world.contacts.allSatisfy { $0.source == FormID(0x900) && $0.projectile == nil })
        #expect(shots.scriptHits.map(\.target) == [Self.npc], "the owner takes no damage")
        #expect(shots.scriptHits.first?.source == ExplosionNotices.unarmed)
        #expect(shots.scriptHits.first?.damage == 40)
        #expect(world.owners == [.player])

        origin.weapon = FormID(0x55)
        runtime.detonate(spec, at: .zero, cause: .projectile, origin: origin)
        #expect(world.contacts.last?.source == FormID(0x55))
        #expect(shots.scriptHits.last?.source == FormID(0x55))
        withExtendedLifetime(projectiles) {}
    }

    /// A wall, no damage, and a harmless blast stop the second event, not the first.
    @Test func theFirstHitEventNeedsOnlyTheRadius() throws {
        let shots = FakeProjectileWorld()
        let projectiles = ProjectileRuntime(settings: .synthetic, world: shots)
        let world = FakeOriginExplosionWorld()
        world.targets = [
            MeleeTarget(key: Self.npc, feet: .zero),
            MeleeTarget(key: .player, feet: SIMD3(900, 0, 0))
        ]
        let runtime = try ExplosionOriginTests.runtime(world)
        projectiles.explosions = runtime
        world.wallDistance = 1
        runtime.detonate(ExplosionOriginTests.blast, at: .zero, cause: .script)
        world.wallDistance = nil
        var harmless = ExplosionOriginTests.blast
        harmless.isHostile = false
        runtime.detonate(harmless, at: .zero, cause: .script)
        #expect(world.contacts.map(\.target) == [Self.npc, Self.npc])
        #expect(world.contacts.allSatisfy { $0.isFromNobody })
        #expect(shots.scriptHits.isEmpty)
        let harm = ExplosionSpec(name: "Push", radius: 200, model: "fx/blast.nif")
        runtime.detonate(harm, at: .zero, cause: .script)
        #expect(shots.scriptHits.map(\.damage) == [0], "a blow for no damage counts")
        #expect(world.damage.isEmpty)
        withExtendedLifetime(projectiles) {}
    }

    /// A loose object takes over the cause, a fixed one does not.
    @Test func aLooseObjectTakesOverTheCause() throws {
        let world = FakeOriginExplosionWorld()
        world.objects = [
            MeleeTarget(key: Self.barrel, feet: .zero), MeleeTarget(key: Self.npc, feet: .zero)
        ]
        let bodies = FakeImpulseWorld()
        bodies.bodies = [ImpulseBody(
            key: Self.barrel, reference: FormID(0x710), position: .zero, velocity: .zero,
            mass: 30, boundingRadius: 10, kind: .clutter
        )]
        let runtime = try ExplosionOriginTests.runtime(world)
        let impulses = ImpulseRuntime(world: bodies)
        runtime.impulses = impulses
        runtime.detonate(ExplosionOriginTests.blast, at: .zero, cause: .script)
        #expect(world.causesPassed.isEmpty)
        runtime.detonate(
            ExplosionOriginTests.blast, at: .zero, cause: .script,
            origin: ExplosionOrigin(cause: .player)
        )
        #expect(world.causesPassed.map(\.cause) == [.player])
        #expect(world.causesPassed.map(\.object) == [Self.barrel])
        withExtendedLifetime(bodies) {}
    }

    /// A script holds the explosion that it placed and sets the cause before the hit.
    @Test func theCauseSetOnAnExplosionCountsAtTheHit() throws {
        let world = FakeOriginExplosionWorld()
        world.targets = [MeleeTarget(key: Self.npc, feet: .zero)]
        world.objectCauses = [.generated(5): .player]
        var origin = ExplosionOrigin()
        origin.reference = .generated(5)
        try ExplosionOriginTests.runtime(world).detonate(
            ExplosionOriginTests.blast,
            at: .zero,
            cause: .script,
            origin: origin
        )
        #expect(world.blamed.map(\.cause) == [.player])
        #expect(world.contacts.map(\.aggressor) == [.player])
    }
}
