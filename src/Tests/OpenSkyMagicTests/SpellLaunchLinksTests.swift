// The launch links of a spell from a plugin whose own index differs from its load position.
// No game data is embedded.

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyMagicInterface
import Testing

struct SpellLaunchLinksTests {
    /// `DLC.esm` lists one master, so it writes its own forms as `0x01xxxxxx`. It loads
    /// third, so the load order numbers them `0x02xxxxxx`.
    private static func spell() throws -> ResolvedSpell {
        var data = MagicEffectFixture.data()
        for (offset, link) in [(0x48, 0x0100_0200), (0x64, 0x0100_0204), (0x6C, 0x0100_0205)] {
            data.replaceSubrange(offset ..< offset + 4, with: ESMFixture.words([UInt32(link)]))
        }
        let dlc = try ESMFixture.plugin(masters: ["Base.esm"], records: [
            ESMFixture.record("MGEF", formID: 0x0100_0050, data: ESMFixture.field("DATA", data)),
            ESMFixture.record(
                "DUAL", formID: 0x0100_0205,
                data: ESMFixture.field(
                    "DATA", ESMFixture.words([0x0100_0300, 0x0100_0301, 0, 0x302, 0x0100_0303, 0])
                )
            ),
            ESMFixture.record("SPEL", formID: 0x0100_0042, data: SpellStoreFixture.spellFields(
                editorID: "BendWill", name: "Bend Will", spit: SpellFixture.spit(),
                effects: [.init(0x0100_0050, magnitude: 1)]
            ))
        ])
        let store = try SpellStore(index: RecordIndex(
            plugins: [
                (name: "Base.esm", file: ESMFile(data: ESMFixture.tes4())),
                (name: "Mid.esm", file: ESMFile(data: ESMFixture.tes4())),
                (name: "DLC.esm", file: dlc)
            ],
            recordTypes: ["MGEF", "SPEL", "DUAL"]
        ))
        return try #require(store.spell(key: .plugin(name: "dlc.esm", objectID: 0x42)))
    }

    @Test func thePayloadNamesItsLinksInTheLoadOrder() throws {
        let payload = try Self.spell().payload(caster: .player)
        #expect(payload.launchedProjectile == FormID(0x0200_0200))
        #expect(payload.launchedImpactDataSet == FormID(0x0200_0204))
        let dual = payload.dualCast(payload.entries)
        #expect(dual.launchedProjectile == FormID(0x0200_0300))
        #expect(dual.dualCastExplosion == FormID(0x0200_0301))
        #expect(dual.launchedImpactDataSet == FormID(0x0200_0303))
        #expect(dual.dualCastArt?.hitEffectArt == FormID(0x302), "a link into the master")
        #expect(dual.dualCastArt?.effectShader == nil)
    }

    @Test func aFightAndTheNoiseReadTheSameLinks() throws {
        let spell = try Self.spell()
        #expect(NPCMagicSource(origin: .spell, spell: spell).projectile == FormID(0x0200_0200))
        #expect(spell.heardEffect?.launch.projectile == FormID(0x0200_0200))
    }
}
