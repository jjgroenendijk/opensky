// What a complex scene leaves out of a hit
// (docs/skyrim/formats/body-parts.md#blood-around-a-hit).

@testable import OpenSkyCombatAdapters
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkySessionTesting
import simd
import Testing

@MainActor
struct CombatComplexSceneTests {
    private let host = CombatHost()
    private let session = FakeGameSessionPort()
    private let point = SIMD3<Float>(3000, 0, 0)

    private static let foe = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let guardKey = ReferenceKey.plugin(name: "base.esm", objectID: 0x21)

    init() {
        host.gameSession = session
        session.isSceneComplex = true
        session.viewHoldsResult = true
        host.fakeActorWorld.combatActorResult = CombatActorObservation(key: Self.foe, feet: .zero)
        host.fakeEffects.showsProjectileMarkResult = false
    }

    private func bleeds(by attacker: ReferenceKey?, at point: SIMD3<Float>?) -> Bool {
        CombatWorldAdapter(game: host).bleeds(Self.foe, struckBy: attacker, at: point)
    }

    @Test func aFarHitInViewDrawsNoBlood() {
        #expect(!bleeds(by: .player, at: point))
        #expect(bleeds(by: .player, at: nil))
        session.viewHoldsResult = false
        #expect(bleeds(by: .player, at: point), "out of view")
        session.viewHoldsResult = true
        host.fakeEffects.showsProjectileMarkResult = true
        #expect(bleeds(by: .player, at: point), "near")
        host.fakeEffects.showsProjectileMarkResult = false
        session.isSceneComplex = false
        #expect(bleeds(by: .player, at: point))
    }

    /// A blow that struck the player far from the camera leaves the screen clean.
    @Test func theScreenStaysCleanToo() {
        var hit = CombatHitRecord(damage: 12, kind: .melee, attacker: Self.foe)
        hit.point = point
        CombatWorldAdapter(game: host).run([.drewBlood(hit, target: .player)])
        #expect(host.fakeEffects.splatterScreenDamageCalls.isEmpty)
        session.isSceneComplex = false
        CombatWorldAdapter(game: host).run([.drewBlood(hit, target: .player)])
        #expect(host.fakeEffects.splatterScreenDamageCalls.count == 1)
    }

    /// The player fights too in this fake, so four others make five fighters.
    @Test(arguments: [(3, false), (4, true)])
    func aBigFightWithoutThePlayerKeepsItsBlood(others: Int, bleeds expected: Bool) {
        host.fakeActorWorld.isInCombatResult = true
        host.fakeActorWorld.combatActorsResult = (0 ..< others).map {
            CombatActorObservation(key: .generated(UInt64($0)), feet: .zero)
        }
        #expect(bleeds(by: Self.guardKey, at: point) == expected)
        #expect(!bleeds(by: .player, at: point))
        #expect(!bleeds(by: nil, at: point))
    }

    @Test func aProjectileLeavesNoMarkAtAnyDistance() {
        host.fakeEffects.showsProjectileMarkResult = true
        var impact = ResolvedMeleeImpact(sound: FormID(0x10), impact: nil, target: nil)
        let adapter = CombatImpactEffectsAdapter(game: host)
        #expect(adapter.isInReach(impact, at: .zero), "a blade's own mark")
        impact.isProjectileMark = true
        #expect(!adapter.isInReach(impact, at: .zero))
        session.isSceneComplex = false
        #expect(adapter.isInReach(impact, at: .zero))
    }

    @Test func aSlowFrameShortensTheLimit() {
        #expect(ComplexSceneRules.limitDivisor(seconds: 0.042) == 1)
        #expect(ComplexSceneRules.limitDivisor(seconds: 0.043) == 3)
    }
}
