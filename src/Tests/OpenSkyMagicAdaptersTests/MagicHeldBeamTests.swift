// A held beam spell launches its bolt from the casting hand (docs/skyrim/magic/lightning-beams.md).

@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyMagicAdapters
import OpenSkyMagicInterface
import OpenSkySessionTesting
import simd
import Testing

@MainActor
struct MagicHeldBeamTests {
    private let host = MagicHost()
    private var adapter: MagicWorldAdapter {
        MagicWorldAdapter(game: host)
    }

    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)

    /// A spell with no effects, so it launches no projectile.
    private static func spell() throws -> ResolvedSpell {
        let record = try MagicEffectFixture.record(
            type: "ENCH", formID: 0x900,
            fields: ESMFixture.field("ENIT", EnchantmentFixture.enit(
                cost: 40, flags: 1, castingType: 2, delivery: 2, chargeTime: 0.5
            ))
        )
        return try ResolvedSpell(
            id: ResolvedFormID(plugin: "base.esm", objectID: 0x900),
            record: .staff(Enchantment(record: record, localized: false)),
            sourcePlugin: "base.esm", effects: [],
            cost: SpellCost.result(
                isManual: true,
                authoredCost: 40,
                total: 40,
                unresolvedEffects: 0
            )
        )
    }

    private static func hand(_ side: SpellHand) throws -> ConcentratingHand {
        try ConcentratingHand(caster: actor, hand: side, spell: spell(), held: 1)
    }

    @Test func aSpellWithoutABeamLaunchesNothingAndALetGoHandIsForgotten() throws {
        let adapter = adapter
        let effects = FakeEffectsPort()
        host.fakeEffectsWorld.effects = effects
        adapter.state.beamLaunches[CastingLightSlot(caster: Self.actor, hand: .left)] = 2
        try adapter.heldMagic.launchHeldBeams([Self.hand(.right)])
        #expect(adapter.state.beamLaunches.isEmpty)
        #expect(effects.showBeamCalls.isEmpty)
    }

    @Test func theHandPositionIsItsMagicNode() throws {
        let held = adapter.heldMagic
        let hand = try Self.hand(.right)
        #expect(held.handPosition(hand) == nil)
        var bone = matrix_identity_float4x4
        bone.columns.3 = SIMD4(1, 2, 3, 1)
        host.fakeEffectsWorld.effectBonesResult = [SpellHand.right.magicNode: bone]
        #expect(held.handPosition(hand) == SIMD3(1, 2, 3))
    }

    /// Both hands feed one dual cast, and it leaves the left hand.
    @Test func aDualCastLeavesTheLeftHand() throws {
        var hand = try Self.hand(.right)
        #expect(hand.payload.hand == .right)
        #expect(!hand.payload.isDualCast)
        hand.dualEntries = []
        #expect(hand.payload.hand == .left)
        #expect(hand.payload.isDualCast)
        #expect(hand.payload.caster == Self.actor)
    }
}
