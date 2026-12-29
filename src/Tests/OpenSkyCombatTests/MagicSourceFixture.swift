// Spells an NPC could cast, built from synthetic records.

import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyMagicInterface
import Testing

enum MagicSourceFixture {
    /// How the effect and the spell reach their receiver: 0 is Self, 2 Aimed, 3 Target Actor.
    struct Shape {
        var archetype: UInt32 = 0
        var delivery: UInt32 = 2
        var casting: UInt32 = 1
        var flags: MagicEffectFlags = [.hostile, .detrimental]
    }

    /// A spell on `Health` with a taper of 0.5 over 2 s, so it scores 1.5 times its magnitude.
    static func spell(
        _ id: UInt32 = 0x42, magnitude: Float = 30, charge: Float = 0, shape: Shape = Shape()
    ) throws -> NPCMagicSource {
        let effect = ESMFixture.record(
            "MGEF", formID: 0x60,
            data: ESMFixture.field("EDID", ESMFixture.zstring("TestEffect"))
                + ESMFixture.field("DATA", MagicEffectFixture.data(
                    archetype: shape.archetype, castingType: shape.casting,
                    delivery: shape.delivery, flags: shape.flags
                ))
        )
        let file = try SpellStoreFixture.plugin(records: [
            effect,
            ESMFixture.record("SPEL", formID: id, data: SpellStoreFixture.spellFields(
                editorID: "TestSpell", name: "Spell",
                // With the manual-cost flag the spell's own charge time counts.
                spit: SpellFixture.spit(
                    flags: SpellFlags.manualCostCalc.rawValue, chargeTime: charge,
                    castingType: shape.casting, delivery: shape.delivery
                ),
                effects: [SpellStoreFixture.EffectSpec(0x60, magnitude: magnitude)]
            ))
        ])
        let spell = try #require(SpellStore(plugins: [("Base.esm", file)])
            .spell(editorID: "TestSpell"))
        var source = NPCMagicSource(origin: .spell, spell: spell)
        source.hands = .choice([.rightHand, .leftHand])
        source.cost = 20
        return source
    }
}
