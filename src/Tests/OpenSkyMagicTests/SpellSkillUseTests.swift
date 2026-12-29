// Which casts teach a magic skill (docs/skyrim/magic/spellcasting.md#the-cast).

import Foundation
import OpenSkyFeaturesTesting
import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyMagic
import OpenSkyMagicFixtures
import Testing

@MainActor
struct SpellSkillUseTests {
    nonisolated private static let scrollID: UInt32 = 0x0900

    /// A firebolt whose record is a scroll.
    private static func scrollRecord() -> Data {
        var record = SpellbookFixture.spell(
            formID: scrollID, editorID: "FireboltScroll",
            equipType: SpellbookFixture.Slot.eitherHand,
            spit: SpellbookFixture.spit(type: 0, chargeTime: 0, casting: 3, delivery: 2),
            effects: [SpellbookFixture.EffectSpec(SpellbookFixture.fireDamage, 50, 0)]
        )
        record.replaceSubrange(0 ..< 4, with: Data("SCRL".utf8))
        return record
    }

    @Test(arguments: [(SpellbookFixture.Spell.firebolt, 1), (Self.scrollID, 0)])
    func onlyASpellTeaches(record: UInt32, uses: Int) throws {
        let index = try SpellbookFixture.index(extraRecords: [Self.scrollRecord()])
        let store = SpellStore(index: index)
        let spell = try #require(store.spell(key: SpellbookFixture.key(record)))
        let world = FakeCasterWorld()
        world.reportSkillUses(of: spell, amount: 20, caster: .player)
        #expect(world.skillUses.count == uses)
    }
}
