// The boss check of a location (docs/engine/cleared-locations.md), over synthetic LCTN
// and DOBJ records.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import Testing

struct LocationClearingTests {
    private static let bossType: UInt32 = 0x600
    private static let clearable: UInt32 = 0x900

    private static func store(keywords: [UInt32]) throws -> LocationStore {
        var dobj = Data()
        for (tag, object) in [("LRTB", bossType), ("KWDO", clearable)] {
            dobj.append(contentsOf: tag.utf8)
            dobj.appendUInt32(object)
        }
        let special = ESMFixture.words([bossType, 0x700, 0x3C, 0, bossType, 0x701, 0x3C, 0])
        var fields = ESMFixture.field("EDID", ESMFixture.zstring("Barrow"))
            + ESMFixture.field("LCSR", special)
        if !keywords.isEmpty {
            fields += ESMFixture.field("KSIZ", ESMFixture.words([UInt32(keywords.count)]))
                + ESMFixture.field("KWDA", ESMFixture.words(keywords))
        }
        let data = ESMFixture.tes4()
            + ESMFixture.topGroup("DOBJ", contents: ESMFixture.record(
                "DOBJ", formID: 0x31, data: ESMFixture.field("DNAM", dobj)
            ))
            + ESMFixture.topGroup("LCTN", contents: ESMFixture.record(
                "LCTN", formID: 0x500, data: fields
            ))
        return try LocationStore(plugins: [("Test.esm", ESMFile(data: data))])
    }

    private static func key(_ id: UInt32) -> ReferenceKey {
        ReferenceKey(resolved: ResolvedFormID(plugin: "Test.esm", objectID: id))
    }

    private static let barrow = ResolvedFormID(plugin: "Test.esm", objectID: 0x500)

    @Test func theLocationIsClearedWhenEveryCountedBossIsDead() throws {
        let store = try Self.store(keywords: [Self.clearable])
        #expect(store.locations(withBoss: Self.key(0x701)) == [Self.barrow])
        #expect(store.locations(withBoss: Self.key(0x702)).isEmpty)
        #expect(store.clearedState(of: Self.barrow) { _ in .dead } == true)
        let oneAlive = store.clearedState(of: Self.barrow) {
            $0 == Self.key(0x700) ? .dead : .alive
        }
        #expect(oneAlive == false)
    }

    /// A disabled boss is left out of the count; with no boss counted the state stays.
    @Test func aDisabledBossIsLeftOut() throws {
        let store = try Self.store(keywords: [Self.clearable])
        let oneDisabled = store.clearedState(of: Self.barrow) {
            $0 == Self.key(0x700) ? .disabled : .dead
        }
        #expect(oneDisabled == true)
        #expect(store.clearedState(of: Self.barrow) { _ in .disabled } == nil)
    }

    @Test func theClearableKeywordMustBeOnTheLocationItself() throws {
        #expect(try Self.store(keywords: [Self.clearable]).isClearable(Self.barrow))
        #expect(try !Self.store(keywords: []).isClearable(Self.barrow))
    }
}
