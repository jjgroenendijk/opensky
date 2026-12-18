import Foundation
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsTesting
import OpenSkyTagsTesting
import Testing

@Suite("Reference scripts over base scripts", .tags(.parser))
struct AttachedScriptBaseTests {
    @Test("a base script runs on a reference without one")
    func aBaseScriptRunsAlone() throws {
        let base = try scripts(.init("OreVeinScript", properties: [.init("Count", .integer(3))]))
        let merged = [AttachedScript]().overlaying(base: base)
        #expect(merged == base)
    }

    @Test("a same-named reference script overrides one base property and keeps the rest")
    func aReferenceOverridesOneProperty() throws {
        let base = try scripts(.init("OreVeinScript", properties: [
            .init("Count", .integer(3)), .init("Ore", .string("Iron"))
        ]))
        let own = try scripts(.init(
            "oreveinscript", flags: 1, properties: [.init("Count", .integer(9))]
        ))
        let merged = own.overlaying(base: base)
        #expect(merged.count == 1)
        #expect(merged.first?.name == "oreveinscript")
        let values = Dictionary(
            uniqueKeysWithValues: merged[0].properties
                .map { ($0.name, $0.value) }
        )
        #expect(values == ["Count": .integer(9), "Ore": .string("Iron")])
    }

    @Test("other scripts of both records are kept, and value 2 leaves the base's script as it is")
    func otherScriptsStay() throws {
        let base = try scripts(
            .init("BaseOnly", properties: []),
            .init("Unchanged", properties: [.init("Count", .integer(3))])
        )
        let own = try scripts(
            .init("RefOnly", properties: []),
            .init("Unchanged", flags: 2, properties: [.init("Count", .integer(9))])
        )
        let merged = own.overlaying(base: base)
        #expect(merged.map(\.name) == ["BaseOnly", "Unchanged", "RefOnly"])
        #expect(merged.allSatisfy { !$0.isRemoved })
        #expect(merged[1].properties.map(\.value) == [.integer(3)])
    }

    @Test("values 4 to 7 run one script with no properties, matched or not")
    func unusedValuesRunWithoutProperties() throws {
        let base = try scripts(.init("OreVeinScript", properties: [.init("Ore", .string("Iron"))]))
        let own = try scripts(
            .init("OreVeinScript", flags: 6, properties: [.init("Count", .integer(9))]),
            .init("Lonely", flags: 7, properties: [.init("Count", .integer(9))])
        )
        let merged = own.overlaying(base: base)
        #expect(merged.map(\.name) == ["OreVeinScript", "Lonely"])
        #expect(merged.allSatisfy { $0.properties.isEmpty && !$0.isRemoved })
    }

    @Test("a reference property with flags 3 hides the base's value and is not set")
    func anEditedRemovedPropertyHidesTheBase() throws {
        let base = try scripts(.init("OreVeinScript", properties: [
            .init("Count", .integer(3)), .init("Ore", .string("Iron"), flags: 3)
        ]))
        let own = try scripts(.init("OreVeinScript", flags: 1, properties: [
            .init("Count", .integer(9), flags: 3)
        ]))
        let merged = own.overlaying(base: base)
        #expect(merged.map(\.name) == ["OreVeinScript"])
        #expect(merged[0].properties.map(\.name) == ["Ore"])
    }

    @Test("the last entry of a name wins on each record")
    func theLastDuplicateWins() throws {
        let base = try scripts(
            .init("OreVeinScript", properties: [.init("Count", .integer(1))]),
            .init("OREVEINSCRIPT", properties: [.init("Count", .integer(2))])
        )
        let own = try scripts(
            .init("OreVeinScript", flags: 3, properties: []),
            .init("oreveinscript", flags: 1, properties: [])
        )
        let merged = own.overlaying(base: base)
        #expect(merged.count == 1)
        #expect(merged[0].properties.map(\.value) == [.integer(2)])
        #expect(!merged[0].isRemoved)
    }

    @Test("a local reference script replaces the base's, and a base script removed by 3 is gone")
    func aLocalScriptReplacesTheBase() throws {
        let base = try scripts(
            .init("OreVeinScript", properties: [.init("Ore", .string("Iron"))]),
            .init("Hidden", flags: 3, properties: []),
            .init("Kept", flags: 2, properties: [])
        )
        let own = try scripts(.init("OreVeinScript", properties: [.init("Count", .integer(9))]))
        let merged = own.overlaying(base: base)
        #expect(merged.map(\.name) == ["OreVeinScript", "Kept"])
        #expect(merged[0].properties.map(\.name) == ["Count"])
        #expect(merged.allSatisfy { !$0.isRemoved })
    }

    @Test("a reference script with value 3 removes the base's script of the same name")
    func aReferenceRemovesTheBaseScript() throws {
        let base = try scripts(
            .init("OreVeinScript", properties: [.init("Ore", .string("Iron"))]),
            .init("Kept", properties: [])
        )
        let own = try scripts(.init("OREVEINSCRIPT", flags: 3, properties: []))
        let running = own.overlaying(base: base).filter { !$0.isRemoved }
        #expect(running.map(\.name) == ["Kept"])
    }

    @Test("an ARMO and a LIGH give their base scripts, and an EXPL never does")
    func baseScriptsByRecordType() throws {
        let vmad = ESMFixture.field(
            "VMAD", VMADFixture.payload(scripts: [.init("TorchScript", properties: [])])
        )
        func scripts(_ type: String, _ fields: Data = Data()) throws -> [String] {
            let record = try ESMFixture.parseRecord(
                ESMFixture.record(type, formID: 0x800, data: fields + vmad)
            )
            return try RecordFields.scripts(of: record).map(\.name)
        }
        #expect(try scripts("ARMO") == ["TorchScript"])
        #expect(try scripts("LIGH", ESMFixture.field("DATA", Data(count: 48))) == ["TorchScript"])
        #expect(try scripts("ACTI") == ["TorchScript"])
        #expect(try scripts("EXPL").isEmpty)
    }

    private func scripts(_ entries: VMADFixture.Script...) throws -> [AttachedScript] {
        var data = ScriptData()
        let field = ESMField(type: "VMAD", data: VMADFixture.payload(scripts: entries))
        _ = try data.decode(field: field)
        return data.scripts
    }
}
