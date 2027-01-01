// A location spell aims from the player's hand, a failed cast reads its sound from the
// defaults, and a placed hazard drops to the ground and asks what an actor carries.

import Foundation
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagic
@testable import OpenSkyMagicAdapters
@testable import OpenSkyMagicInterface
@testable import OpenSkyPhysics
import OpenSkyRenderCore
import OpenSkySessionTesting
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct MagicAimTests {
    private let host = MagicHost()
    private var adapter: MagicWorldAdapter {
        MagicWorldAdapter(game: host)
    }

    private static let foe = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let spell = ReferenceKey.plugin(name: "base.esm", objectID: 0x600)

    /// The player's location aim starts at the hand and runs along the camera, so with no
    /// actor or wall in the way it ends at the full reach.
    @Test func aLocationAimWithNothingInTheWayEndsAtItsReach() {
        let session = FakeGameSessionPort()
        session.freeFlyCameraValue = FreeFlyCamera(position: [0, 0, 120], yaw: 0, pitch: 0)
        host.fakeGameSession = session

        let payload = SpellPayload(
            spell: Self.spell, sourcePlugin: "base.esm", caster: .player, entries: [],
            isHostile: true, ignoresResistance: false, projectile: nil, name: "Rune"
        )
        host.fakeCombat.projectileShooterValue = ProjectileShooter(
            key: .player, origin: [0, 0, 120], aim: [1, 0, 0], isFirstPerson: true, location: nil
        )
        let aim = adapter.aimedLocationTarget(within: 500, of: payload)

        #expect(!aim.hitSomething)
        #expect(aim.target == nil)
        #expect(abs(aim.position.x - 500) < 1)
        #expect(host.fakeEffectsWorld.effectBonesCalls == [.player])
    }

    /// The land names no layer. Layer 4 is a loose item.
    @Test(arguments: [(nil, true), (1, true), (13, true), (17, true), (4, false)]
        as [(UInt8?, Bool)])
    func anAimKnowsAFixedSurface(layer: UInt8?, isFixed: Bool) {
        var hit = ShapeSweepHit(
            reference: FormID(0x0003_0000), distance: 82, position: SIMD3(82, 0, 120),
            normal: SIMD3(-1, 0, 0), startsOverlapping: false, material: nil
        )
        hit.layer = layer
        host.fakeCombat.sweepProjectileResult = hit
        let aiming = MagicSpellDeliveryAdapter.Aiming(owner: MagicSpellDeliveryAdapter(game: host))
        let aim = aiming.ray(
            from: [0, 0, 120], reaching: [500, 0, 0], by: .player, landsAtFeet: true
        )
        #expect(aim.hitSomething)
        #expect(aim.hitFixedSurface == isFixed)
    }

    @Test func thePlayerAimsAlongTheCamera() throws {
        let session = FakeGameSessionPort()
        session.freeFlyCameraValue = FreeFlyCamera(position: [0, 0, 120], yaw: 0, pitch: 0)
        host.fakeGameSession = session

        let direction = try #require(adapter.aimDirection(of: .player))

        #expect(simd_distance(direction, SIMD3(1, 0, 0)) < 0.001)
    }

    @Test func aFailedCastHasNoSoundWithoutTheDefaults() {
        let effects = FakeEffectsPort()
        effects.recordsValue = EffectRecordStore(plugins: [])
        host.fakeEffectsWorld.effects = effects
        #expect(adapter.castFailSound(shout: false) == nil)
        #expect(adapter.castFailSound(shout: true) == nil)
    }

    /// A ray from 32 units above the hazard moves it down to the ground it meets, and a
    /// ray that meets nothing leaves it where it is.
    @Test func aGroundedHazardDropsToTheGroundBelowIt() {
        let hazards = hazardAdapter()
        host.fakeCombat.sweepProjectileResult = ShapeSweepHit(
            reference: FormID(0x0003_0000), distance: 82, position: SIMD3(0, 0, -50),
            normal: SIMD3(0, 0, 1), startsOverlapping: false, material: nil
        )
        #expect(hazards.grounded(SIMD3(10, 20, 0)) == SIMD3(10, 20, -50))
        host.fakeCombat.sweepProjectileResult = nil
        #expect(hazards.grounded(SIMD3(10, 20, 0)) == SIMD3(10, 20, 0))
    }

    /// With no effect runtime no actor carries a spell's effect.
    @Test func withoutEffectsNoActorCarriesASpell() {
        #expect(!hazardAdapter().actor(Self.foe, hasSpell: Self.spell))
    }

    private func hazardAdapter() -> HazardWorldAdapter {
        let world = adapter
        let magic = MagicCoordinator(world: world)
        return HazardWorldAdapter(HazardWorldDependencies(
            hazards: { HazardCoordinator() }, combat: host.fakeCombat,
            magic: { magic }, spellHits: { world },
            gameSession: { nil }, now: { Date(timeIntervalSinceReferenceDate: 0) }
        ))
    }
}
