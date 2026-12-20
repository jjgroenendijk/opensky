// The ADDN node index table over synthetic nodes.
// Rule: docs/skyrim/formats/visual-effects.md#node-index-table.

import Foundation
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyTagsTesting
import Testing

@Suite(.tags(.parser))
struct AddonNodeTableTests {
    private static func node(_ formID: UInt32, index: UInt32?) throws -> AddonNode {
        var fields: [(String, Data)] = [("MODL", ESMFixture.zstring("fx\(formID).nif"))]
        if let index { fields.append(("DATA", ESMFixture.u32(index))) }
        return try AddonNode(record: ESMFixture.record("ADDN", formID: formID, fields: fields))
    }

    private static func formIDs(_ slots: [UInt32: AddonNode]) -> [UInt32: UInt32] {
        slots.mapValues(\.formID.rawValue)
    }

    @Test func firstNodeKeepsItsIndexAndLaterOneTakesFirstEmptySlot() throws {
        let slots = try AddonNodeTable.slots(of: [
            Self.node(1, index: 2), Self.node(2, index: 2), Self.node(3, index: 2)
        ])
        #expect(Self.formIDs(slots) == [2: 1, 0: 2, 1: 3])
    }

    @Test func fullTableGrowsAtTheEnd() throws {
        let slots = try AddonNodeTable.slots(of: [
            Self.node(1, index: 0), Self.node(2, index: 1), Self.node(3, index: 0)
        ])
        #expect(Self.formIDs(slots) == [0: 1, 1: 2, 2: 3])
    }

    @Test func unassignedIndexTakesASlotAndMissingDataTakesNone() throws {
        let slots = try AddonNodeTable.slots(of: [
            Self.node(1, index: 1), Self.node(2, index: UInt32.max), Self.node(3, index: nil),
            Self.node(4, index: 0)
        ])
        #expect(Self.formIDs(slots) == [1: 1, 0: 2, 2: 4])
    }
}
