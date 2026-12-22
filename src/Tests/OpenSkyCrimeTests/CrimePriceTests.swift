// What a faction with the "Use Defaults" flag charges.

import Foundation
import OpenSkyCrimeInterface
import OpenSkyFeaturesTesting
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import Testing

struct CrimePriceTests {
    /// "Use Defaults" fills in every price but the werewolf's, which stays the record's own.
    @Test
    func theDefaultPricesHaveNoWerewolf() throws {
        func gold(_ kind: CrimeKind, crimeValues: Data) throws -> Int32 {
            let bytes = CrimeFixture.faction(
                0x40, "Probe", flags: Faction.Flags.crimeGoldUseDefaults.rawValue,
                crimeValues: crimeValues
            )
            let faction = try Faction(record: FactionFixture.decode(bytes), localized: false)
            return CrimeGoldTable(faction: faction).bounty(for: CrimeFixture.event(kind))
        }
        let own = FactionFixture.crimeValues(murder: 7, werewolf: 300)
        #expect(try gold(.murder, crimeValues: own) == 1000)
        #expect(try gold(.werewolf, crimeValues: own) == 300)
        #expect(try gold(.murder, crimeValues: Data()) == 1000)
        #expect(try gold(.werewolf, crimeValues: Data()) == 0)
    }
}
