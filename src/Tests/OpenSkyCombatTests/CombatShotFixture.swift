// A spell payload with one effect, for the suites that need any shot of a spell.

@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyMagicInterface

enum CombatShotFixture {
    static var payload: SpellPayload {
        SpellPayload(
            spell: .plugin(name: "base.esm", objectID: 0x0230), sourcePlugin: "Base.esm",
            caster: .player,
            entries: [MagicItemEffect(
                effect: FormID(0x0012), magnitude: 25, area: 0, duration: 0,
                conditions: ConditionList()
            )],
            isHostile: true, ignoresResistance: false, projectile: FormID(0x0020),
            name: "Firebolt"
        )
    }
}
