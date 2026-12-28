// Ammunition and the lockpick weigh nothing outside survival mode.
// See docs/skyrim/items/inventory-equipment.md#items-with-no-weight.

import Foundation
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import Testing

@MainActor
struct ItemWeightTests {
    private static let arrow = FormID(0x100)
    private static let oldArrow = FormID(0x101)
    private static let lockpick = FormID(0x0A)
    private static let otherLockpick = FormID(0x102)

    private static func store() throws -> ItemDefinitionStore {
        func ammo(_ id: FormID, weight: Float?) -> Data {
            ESMFixture.record("AMMO", formID: id.rawValue, data: ESMFixture.field(
                "DATA", InventoryFixture.ammoData(
                    projectile: 0, flags: 0, damage: 8, value: 1, weight: weight
                )
            ))
        }
        func misc(_ id: FormID) -> Data {
            var data = Data()
            data.appendUInt32(2)
            data.appendUInt32(Float(0.1).bitPattern)
            return ESMFixture.record(
                "MISC", formID: id.rawValue, data: ESMFixture.field("DATA", data)
            )
        }
        return try ItemDefinitionStore(file: ESMFixture.plugin(records: [
            ammo(arrow, weight: 0.1), ammo(oldArrow, weight: nil), misc(lockpick),
            misc(otherLockpick)
        ]))
    }

    @Test func arrowsAndTheLockpickWeighNothingOutsideSurvivalMode() throws {
        let store = try Self.store()
        for item in [Self.arrow, Self.oldArrow, Self.lockpick] {
            #expect(store.weight(of: item) == -1)
            #expect(store.shownWeight(of: item) == 0)
        }
        #expect(store.weight(of: Self.otherLockpick) == 0.1)
        #expect(store.weight(of: FormID(0x999)) == 0)
    }

    @Test func survivalModeGivesTheRecordWeight() throws {
        let store = try Self.store()
        store.isSurvivalMode = { true }
        for item in [Self.arrow, Self.oldArrow, Self.lockpick, Self.otherLockpick] {
            #expect(store.shownWeight(of: item) == 0.1)
        }
    }
}
