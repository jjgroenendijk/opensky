// A loading screen's model over synthetic plugins: its STAT is read when asked.

import Foundation
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import Testing

struct PresentationRecordStoreTests {
    private static func screen(_ formID: UInt32, model: UInt32) -> Data {
        var link = Data()
        link.appendUInt32(model)
        return ESMFixture.record("LSCR", formID: formID, data: ESMFixture.field("NNAM", link))
    }

    private static func staticObject(_ formID: UInt32, path: String) -> Data {
        ESMFixture.record(
            "STAT", formID: formID, data: ESMFixture.field("MODL", ESMFixture.zstring(path))
        )
    }

    private static func message(_ formID: UInt32) -> Data {
        ESMFixture.record(
            "MESG", formID: formID, data: ESMFixture.field("DESC", ESMFixture.zstring("Hi"))
        )
    }

    /// The Survival Mode plugin's list holds only its own tags.
    @Test func aLaterListWithoutTheStyleKeepsIt() throws {
        func list(_ tag: String, _ object: UInt32) throws -> ESMFile {
            var entry = Data(tag.utf8)
            entry.appendUInt32(object)
            return try ESMFixture.plugin(records: [
                ESMFixture.record("CSTY", formID: 0x3D, data: Data()),
                ESMFixture.record("DOBJ", formID: 0x31, data: ESMFixture.field("DNAM", entry))
            ])
        }
        let store = try PresentationRecordStore(plugins: [
            ("Base.esm", list("CSTY", 0x3D)), ("Patch.esm", list("SRVT", 0x3D))
        ])
        #expect(store.defaultCombatStyle?.record.formID == FormID(0x3D))
    }

    /// A list that names no style leaves the store without a default.
    @Test(arguments: [("CSTY", UInt32(0x3D)), ("CSTY", 0x99), ("PVMA", 0x3D)])
    func theDefaultStyleIsTheDefaultObjects(tag: String, object: UInt32) throws {
        var entry = Data(tag.utf8)
        entry.appendUInt32(object)
        let file = try ESMFixture.plugin(records: [
            ESMFixture.record("CSTY", formID: 0x3D, data: Data()),
            ESMFixture.record("DOBJ", formID: 0x31, data: ESMFixture.field("DNAM", entry))
        ])
        let store = PresentationRecordStore(plugins: [("Base.esm", file)])
        let named = store.defaultCombatStyle?.record.formID
        #expect(named == (tag == "CSTY" && object == 0x3D ? FormID(0x3D) : nil))
    }

    @Test func aLoadingScreenReadsTheModelOfItsStatic() throws {
        let file = try ESMFixture.plugin(records: [
            Self.screen(0x10, model: 0x20), Self.screen(0x11, model: 0x30),
            Self.staticObject(0x20, path: "Clutter\\Book.nif"), Self.message(0x30)
        ])
        let store = PresentationRecordStore(plugins: [("Base.esm", file)])
        let screens = Dictionary(
            uniqueKeysWithValues: store.loadScreens.records.map { ($0.record.formID.rawValue, $0) }
        )
        let shown = try #require(screens[0x10])
        let pointsAtAMessage = try #require(screens[0x11])
        #expect(store.model(of: shown) == "Clutter\\Book.nif")
        #expect(store.model(of: pointsAtAMessage) == nil)
        let model = store.model(ofStatic: ResolvedFormID(plugin: "Base.esm", objectID: 0x20))
        #expect(model == "Clutter\\Book.nif")
    }

    @Test func aStaticGivesItsBox() throws {
        let box = ESMFixture.field("OBND", ESMFixture.u16(0, 0, 0, 20, 40, 60))
        let store = try PresentationRecordStore(plugins: [("Base.esm", ESMFixture.plugin(records: [
            ESMFixture.record("STAT", formID: 0x20, data: box),
            ESMFixture.record("STAT", formID: 0x21, data: Data())
        ]))])
        let bounds = store.bounds(ofStatic: ResolvedFormID(plugin: "Base.esm", objectID: 0x20))
        #expect(bounds?.maximum == SIMD3(20, 40, 60))
        #expect(store.bounds(ofStatic: ResolvedFormID(plugin: "Base.esm", objectID: 0x21)) == nil)
    }
}
