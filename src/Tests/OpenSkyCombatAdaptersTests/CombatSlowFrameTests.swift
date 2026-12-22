// What a slow frame leaves out of a hit
// (docs/skyrim/formats/body-parts.md#blood-on-a-slow-frame).

import Foundation
import OpenSkyCombatAdapters
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkySessionTesting
import Testing

@MainActor
struct CombatSlowFrameTests {
    private let host = CombatHost()
    private let session = FakeGameSessionPort()
    private var adapter: CombatWorldAdapter {
        CombatWorldAdapter(game: host)
    }

    private static let foe = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)

    init() {
        host.gameSession = session
        host.fakeActorWorld.combatActorResult = CombatActorObservation(key: Self.foe, feet: .zero)
        host.fakeEffects.showsProjectileMarkResult = true
    }

    private static func impact(by attacker: ReferenceKey) throws -> ResolvedMeleeImpact {
        let file = try ESMFixture.plugin(records: [
            ESMFixture.record("IPCT", formID: 0x300, data: ESMFixture.field(
                "MODL", ESMFixture.zstring("Impacts\\Spray.nif")
            ))
        ])
        var impact = try ResolvedMeleeImpact(
            sound: FormID(0x10),
            impact: Impact(record: ESMFixture.firstRecord(type: "IPCT", in: file)),
            target: foe
        )
        impact.attacker = attacker
        return impact
    }

    /// The body, the screen, and the weapon keep their blood when the player attacks.
    @Test(arguments: [(Float(0.042), 2), (0.043, 1)])
    func aSlowFrameDrawsBloodForThePlayersBlowsAlone(seconds: Float, marks: Int) throws {
        session.frameSeconds = seconds
        for attacker in [Self.foe, .player] {
            let hit = CombatHitRecord(damage: 12, kind: .melee, attacker: attacker)
            try adapter.run([
                .playImpact(Self.impact(by: attacker), at: .zero),
                .drewBlood(hit, target: .player)
            ])
        }
        #expect(host.fakeEffects.showImpactCalls.count == marks)
        #expect(host.fakeEffects.splatterScreenDamageCalls.count == marks)
        #expect(host.fakeEffects.bloodyWeaponCalls.count == marks)
        #expect(host.fakeEffects.bloodyWeaponCalls.last == .player)
    }

    /// An actor that is not loaded keeps its blood at any frame time.
    @Test func anActorOutsideTheLoadedWorldIgnoresTheFrameTime() {
        session.frameSeconds = 0.1
        #expect(!adapter.bleeds(Self.foe, struckBy: Self.foe))
        host.fakeActorWorld.combatActorResult = nil
        #expect(adapter.bleeds(Self.foe, struckBy: Self.foe))
        let hit = CombatHitRecord(damage: 12, kind: .melee, attacker: Self.foe)
        adapter.run([.drewBlood(hit, target: Self.foe)])
        #expect(host.fakeEffects.bloodyWeaponCalls == [Self.foe])
    }

    /// The nearest point of the bounds counts: 64 units nearer than the middle.
    @Test func aFarTargetDrawsNoBloodForThePlayerEither() {
        session.frameSeconds = 0.043
        host.fakeEffects.cameraDistanceResult = 1352 + 64
        #expect(adapter.bleeds(Self.foe, struckBy: .player))
        #expect(host.fakeEffects.cameraDistanceCalls == [SIMD3(0, 0, 64)])
        host.fakeEffects.cameraDistanceResult = 1353 + 64
        #expect(!adapter.bleeds(Self.foe, struckBy: .player))
        let hit = CombatHitRecord(damage: 12, kind: .melee, attacker: .player)
        adapter.run([.drewBlood(hit, target: Self.foe)])
        #expect(host.fakeEffects.bloodyWeaponCalls.isEmpty)
        #expect(adapter.bleeds(.player, struckBy: .player), "the player is never far")
        session.frameSeconds = 0.04
        #expect(adapter.bleeds(Self.foe, struckBy: .player))
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.foe, feet: .zero, isDead: true
        )
        #expect(!adapter.bleeds(Self.foe, struckBy: .player))
    }

    @Test func aProjectileOfAnotherActorLosesItsMarkAndASlowFrameShortensTheLimit() throws {
        for (seconds, attacker) in [
            (Float(0.039), Self.foe), (0.04, Self.foe), (0.043, Self.foe), (0.043, .player)
        ] {
            session.frameSeconds = seconds
            var mark = try Self.impact(by: attacker)
            mark.isProjectileMark = true
            adapter.run([.playImpact(mark, at: .zero)])
        }
        #expect(host.fakeEffects.showImpactCalls.count == 3)
        #expect(Set(host.fakeEffects.showsProjectileMarkCalls.map(\.limitDivisor)) == [1, 2, 4])
        #expect(host.fakeEffects.showsProjectileMarkCalls.last?.limitDivisor == 2)
    }
}
