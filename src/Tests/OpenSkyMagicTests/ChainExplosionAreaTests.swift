// A chain explosion keeps a spell from its area targets
// (docs/skyrim/combat/explosions.md#how-the-effects-reach-the-targets).

import OpenSkyConditions
import OpenSkyFormatsESM
@testable import OpenSkyMagic
@testable import OpenSkyMagicInterface
import OpenSkyPhysics
import Testing

@MainActor
struct ChainExplosionAreaTests {
    private static let wide = FormID(0x10)
    private static let narrow = FormID(0x11)
    private static let struck = ReferenceKey.generated(1)
    private static let near = ReferenceKey.generated(2)

    private static func payload(chained: Set<FormID>) -> SpellPayload {
        var payload = SpellPayload(
            spell: ReferenceKey.generated(9), sourcePlugin: "Base.esm", caster: .player,
            entries: [(wide, UInt32(15)), (narrow, UInt32(10))].map {
                MagicItemEffect(
                    effect: $0.0, magnitude: 1, area: $0.1, duration: 0,
                    conditions: ConditionList()
                )
            },
            isHostile: true, ignoresResistance: false, projectile: nil, name: "Chain"
        )
        payload.chainEffects = chained
        return payload
    }

    private static func reached(_ payload: SpellPayload) -> [ReferenceKey] {
        SpellHitTargeting.targets(
            of: payload, landing: (.zero, struck),
            candidates: [MeleeTarget(key: near, feet: SIMD3(100, 0, 0))], excluding: .player
        ).map(\.key)
    }

    @Test func aChainOnTheWidestEffectSkipsTheSearch() {
        #expect(Self.reached(Self.payload(chained: [])) == [Self.struck, Self.near])
        #expect(Self.reached(Self.payload(chained: [Self.wide])) == [Self.struck])
        #expect(Self.reached(Self.payload(chained: [Self.narrow])) == [Self.struck, Self.near])
    }

    @Test func aChainOnAnotherEffectKeepsThatEffectFromBystanders() {
        let payload = Self.payload(chained: [Self.narrow])
        let bystander = SpellHitTarget(key: Self.near, distance: 50, isDirect: false)
        let direct = SpellHitTarget(key: Self.struck)
        let around = SpellHitApplication.entries(of: payload, reaching: bystander)
        #expect(around.map(\.effect) == [Self.wide])
        #expect(SpellHitApplication.entries(of: payload, reaching: direct).count == 2)
    }
}
