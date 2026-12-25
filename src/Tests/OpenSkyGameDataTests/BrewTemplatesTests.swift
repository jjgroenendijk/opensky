// A brewed potion copies the record that the Default Object `BAPO` or `BAPS` names.

import Foundation
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import Testing

struct BrewTemplatesTests {
    private static let potion: UInt32 = 0x10
    private static let poison: UInt32 = 0x11
    private static let made = FormID(0xFF00_0001)

    private static func template(_ id: UInt32, model: String, flags: UInt32) -> Data {
        var weight = Data()
        weight.appendFloat32(0.75)
        var effect = Data()
        for value in [UInt32(3), flags, 0, 0, 0x44] {
            effect.appendUInt32(value)
        }
        return ESMFixture.record(
            "ALCH", formID: id,
            data: ESMFixture.field("EDID", ESMFixture.zstring("Default\(id)"))
                + ESMFixture.field("MODL", ESMFixture.zstring(model))
                + ESMFixture.field("DATA", weight) + ESMFixture.field("ENIT", effect)
        )
    }

    private static func store(tags: [(String, UInt32)]) throws -> ItemDefinitionStore {
        var entries = Data()
        for (tag, object) in tags {
            entries += Data(tag.utf8)
            entries.appendUInt32(object)
        }
        return try ItemDefinitionStore(file: ESMFixture.plugin(records: [
            template(potion, model: "Potion.nif", flags: 0),
            template(poison, model: "Poison.nif", flags: 0x20000),
            ESMFixture.record("DOBJ", formID: 0x31, data: ESMFixture.field("DNAM", entries))
        ]))
    }

    private static func brew(isPoison: Bool) -> Ingestible {
        var fields = InventoryItemFields()
        fields.name = .inline("Brew")
        return Ingestible(
            formID: made, fields: fields, itemValue: ItemValue(value: 9, weight: 0.5),
            flags: isPoison ? .poison : [], effects: []
        )
    }

    @Test(arguments: [(false, "Potion.nif"), (true, "Poison.nif")])
    func aBrewCopiesItsTemplate(isPoison: Bool, model: String) throws {
        let store = try Self.store(tags: [("BAPO", Self.potion), ("BAPS", Self.poison)])
        store.registerCreated(Self.brew(isPoison: isPoison))
        let item = try #require(store.ingestibles[Self.made.rawValue])
        #expect(item.fields.modelPath == model)
        #expect(item.fields.name == .inline("Brew"))
        #expect(item.fields.editorID == nil)
        #expect(item.itemValue == ItemValue(value: 9, weight: 0.75))
        #expect(item.consumeSound == FormID(0x44))
        #expect(item.flags.contains(.poison) == isPoison)
        #expect(store.definition(Self.made)?.modelPath == model)
    }

    @Test func withoutATemplateABrewStaysPlain() throws {
        let store = try Self.store(tags: [("BAPO", 0x99)])
        #expect(store.brewTemplates == BrewTemplates(potion: FormID(0x99)))
        store.registerCreated(Self.brew(isPoison: false))
        #expect(store.ingestibles[Self.made.rawValue]?.fields.modelPath == nil)
        #expect(store.ingestibles[Self.made.rawValue]?.itemValue.weight == 0.5)
    }
}
