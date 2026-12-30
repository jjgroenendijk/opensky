// A damaged object that may explode soon is a threat
// (docs/skyrim/ai/danger-avoidance.md#what-counts-as-a-threat).

import Foundation
import OpenSkyCombat
@testable import OpenSkyCombatAdapters
import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyPhysics
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct ObjectDangerTests {
    private static let barrel = ReferenceKey.plugin(name: "base.esm", objectID: 0x50)
    private static let blast = ReferenceKey.plugin(name: "base.esm", objectID: 0x60)
    private static let puff = ReferenceKey.plugin(name: "base.esm", objectID: 0x61)

    private static func outlook(burn: Float = 0, left: Float) -> DestructionOutlook {
        DestructionOutlook(
            reference: barrel, selfDamagePerSecond: burn,
            blasts: [
                .init(explosion: puff, damageLeft: 1),
                .init(explosion: blast, damageLeft: left)
            ]
        )
    }

    private static func danger(_ outlook: DestructionOutlook) -> ObjectDanger? {
        ObjectDangerRule.danger(in: outlook) { key in
            key == blast ? ExplosionSpec(name: "Blast", damage: 25, radius: 100)
                : ExplosionSpec(name: "Puff", damage: 24, radius: 500)
        }
    }

    @Test func anObjectThatBurnsDownInTimeIsAThreatUntilThen() {
        #expect(Self.danger(Self.outlook(burn: 10, left: 50))?.secondsLeft == 5)
        #expect(Self.danger(Self.outlook(burn: 10, left: 51)) == nil)
    }

    @Test func anObjectNearItsBlastIsAThreatForThreeSeconds() {
        #expect(Self.danger(Self.outlook(left: 29))
            == ObjectDanger(secondsLeft: 3, damage: 25, radius: 100))
        #expect(Self.danger(Self.outlook(left: 30)) == nil)
        let whole = DestructionOutlook(reference: Self.barrel, selfDamagePerSecond: 9, blasts: [])
        #expect(Self.danger(whole) == nil)
    }

    @Test func theAdapterKeepsTheDangersAndLetsThemEnd() {
        let host = CombatHost()
        let bridge = FakePapyrusWorldStateBridgePort()
        host.fakeScripts.bridge = bridge
        host.fakeCombat.explosions.specForResult = ExplosionSpec(
            name: "Blast", damage: 40, radius: 200
        )
        let adapter = EffectsDestructionAdapter(game: host)
        var burns = DestructionBurns()
        bridge.takeDestructionOutlooksResult = [Self.outlook(left: 5)]
        adapter.step(0.5, burns: &burns)
        #expect(burns.dangers[Self.barrel]?.secondsLeft == 3)
        bridge.takeDestructionOutlooksResult = []
        adapter.step(2, burns: &burns)
        #expect(burns.dangers[Self.barrel]?.secondsLeft == 1)
        adapter.step(1, burns: &burns)
        #expect(burns.dangers.isEmpty)
    }

    @Test func aWorldWithoutDamageHasNoDangers() {
        let effects = EffectsWorldAdapter(game: CombatHost(), now: { .distantPast })
        #expect(effects.objectDangers.isEmpty)
    }

    /// Only an object with a body in the world counts.
    @Test func aDangerTakesThePlaceAndSpeedOfItsBody() throws {
        let host = CombatHost()
        host.fakeEffectsWorld.objectDangers = [
            Self.barrel: ObjectDanger(secondsLeft: 1, damage: 40, radius: 200),
            Self.puff: ObjectDanger(secondsLeft: 1, damage: 40, radius: 200)
        ]
        var bodies = DynamicBodyWorld()
        bodies.setCell(.interior(FormID(0x10)), placements: [DynamicBodyPlacement(
            key: Self.barrel, reference: FormID(0x50),
            definition: DynamicBodyDefinition(
                volumes: [.radial(first: .zero, second: .zero, radius: 5)], mass: 2,
                collisionLayer: DynamicBodyDefinition.clutterLayer
            ),
            originPosition: SIMD3(50, 0, 0), orientation: .identityRotation
        )])
        bodies.applyImpulse(SIMD3(200, 0, 0), at: SIMD3(50, 0, 0), to: Self.barrel)
        host.fakeStreamer.dynamicBodiesValue = bodies
        let threats = CombatWorldAdapter(game: host).movement.objectThreats()
        let threat = try #require(threats.first)
        #expect(threats.count == 1)
        #expect(threat.id == .object(Self.barrel))
        #expect(threat.source == nil)
        #expect(threat.radius == 216)
        #expect(simd_distance(threat.position, SIMD3(50, 0, 0)) < 0.01)
        #expect(threat.velocity.x > 0)
    }
}
