// The weapon adjust of worn armour, and the weight slider of its models
// (docs/skyrim/animation/weapon-adjust.md).

import Foundation
@testable import OpenSkyActorPresentation
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import Testing

struct WornWeaponAdjustTests {
    /// The worn clothes of the fixture, `ARMO` 0x300 with the addon 0x310, whose addon covers
    /// `slots` and has the value 0.2.
    private func visual(slots: UInt32) throws -> ResolvedActorVisual {
        let base = makeResolver()
        var template = Data()
        template.appendUInt32(slots)
        template.appendUInt32(0)
        var race = Data()
        race.appendUInt32(0x100)
        var addons = base.armorAddons
        addons[0x310] = try ArmorAddon(record: ESMFixture.record("ARMA", formID: 0x310, fields: [
            ("BOD2", template), ("RNAM", race),
            ("DNAM", Data(InventoryFixture.armorAddonDNAM(
                male: 0, female: 0, sliders: (2, 0), weaponAdjust: 0.2
            ).dropFirst(6))),
            ("MOD2", ESMFixture.zstring("clothes_1.nif"))
        ]))
        return try ActorVisualResolver(
            races: base.races, armors: base.armors, armorAddons: addons, outfits: base.outfits,
            leveledItems: base.leveledItems, formIDResolver: base.formIDResolver,
            equipment: base.equipment
        ).resolve(appearance: appearance(), equipped: [FormID(0x300)])
    }

    @Test func anAddonCountsOnceForEachSlotItSharesWithItsArmour() throws {
        let worn = try #require(makeResolver().armors[0x300]?.bodyTemplate?.slots)
        let count = Float(worn.rawValue.nonzeroBitCount)
        #expect(count > 0)
        #expect(try abs(visual(slots: .max).wornWeaponAdjust - 0.2 * count) < 1e-5)
        #expect(try visual(slots: ~worn.rawValue).wornWeaponAdjust == 0)
    }

    @Test func theSliderByteOfTheSexTurnsTheWeightBlendOn() throws {
        let part = try #require(visual(slots: 4).parts.first { $0.armature.rawValue == 0x310 })
        #expect(part.blendsWeight)
        let plain = try makeResolver().resolve(appearance: appearance(), equipped: [FormID(0x300)])
        #expect(!plain.parts.contains { $0.blendsWeight }, "no `DNAM`, so no blend")
    }
}
