// A weapon with flags-2 0x1000 starts no reaction in the actor it strikes
// (docs/skyrim/formats/item-records.md#weap).

import Foundation
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import Testing

struct NonHostileWeaponTests {
    private static func profile(moreFlags: UInt32) throws -> MeleeWeaponProfile {
        var fields = ESMFixture.field(
            "DATA", InventoryFixture.weaponData(value: 25, weight: 9, damage: 7)
        )
        fields += ESMFixture.field(
            "DNAM",
            InventoryFixture.weaponDNAM(
                animation: 1, speed: 1, reach: 1, flags: 0, moreFlags: moreFlags
            )
        )
        let weapon = try Weapon(
            record: InventoryFixture.record(ESMFixture.record("WEAP", formID: 0x55, data: fields)),
            localized: false
        )
        return MeleeWeaponProfile(weapon: weapon)
    }

    @Test func theFlagCarriesIntoTheSwingProfile() throws {
        #expect(try Self.profile(moreFlags: 0x1000).isNonHostile)
        #expect(try Self.profile(moreFlags: 0x1000).dealing(damage: 3).isNonHostile)
        #expect(try !Self.profile(moreFlags: 0).isNonHostile)
    }
}
