// A placed ARMO draws its ground models: MOD2, MOD4 for a female owner, and the
// models of its TNAM template (docs/skyrim/formats/armor.md).

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import Testing

extension RecordDecoderTests {
    @Test func anArmourDrawsItsGroundModelsNotItsBodyPieces() throws {
        let fields = ESMFixture.field("MOD2", ESMFixture.zstring("armor\\iron\\m\\go.nif"))
            + ESMFixture.field("MOD4", ESMFixture.zstring("armor\\iron\\f\\go.nif"))
            + ESMFixture.field("TNAM", ESMFixture.u32(0x500))
        let base = try ModelBase(record: record(ESMFixture.record(
            "ARMO", formID: 0x40, data: fields
        )))
        #expect(base.modelPath == "armor\\iron\\m\\go.nif")
        #expect(base.femaleModelPath == "armor\\iron\\f\\go.nif")
        #expect(base.details.armorTemplate == FormID(0x500))
        #expect(ModelBase.itemTypes.contains("ARMO"))
    }

    @Test func anArmourTakesItsTemplatesGroundModels() throws {
        let own = try ModelBase(record: record(ESMFixture.record(
            "ARMO", formID: 0x41,
            data: ESMFixture.field("MOD2", ESMFixture.zstring("own.nif"))
        )))
        let template = try ModelBase(record: record(ESMFixture.record(
            "ARMO", formID: 0x42,
            data: ESMFixture.field("MOD2", ESMFixture.zstring("male.nif"))
                + ESMFixture.field("MOD4", ESMFixture.zstring("female.nif"))
        )))
        let merged = own.inheritingModels(from: template)
        #expect(merged.modelPath == "male.nif")
        #expect(merged.femaleModelPath == "female.nif")
    }
}
