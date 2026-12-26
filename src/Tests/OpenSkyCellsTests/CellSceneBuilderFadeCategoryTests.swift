// The type of the base picks the fade distance multiplier of a reference, and a tree or a
// base with record flag 0x40 never fades (docs/skyrim/rendering/object-fade.md).

import Foundation
import OpenSkyCells
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyRenderCore
@testable import OpenSkyRendering
import OpenSkyTagsTesting
import OpenSkyWorldTesting
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
struct CellSceneBuilderFadeCategoryTests: CellSceneBuilderFixture {
    let dataURL: URL

    init() throws {
        dataURL = try Self.makeDataDirectory()
    }

    @Test(.enabled(if: Self.hasDevice), arguments: [
        ("CONT", UInt32(0), ReferenceFadeCategory.object), ("MISC", 0, .item),
        ("MISC", 0x40, .none), ("MISC", 0x8000, .visibleWhenDistant), ("TREE", 0, .tree),
        ("TREE", 0x40, .tree), ("TREE", 0x8000, .visibleWhenDistant)
    ])
    func theBaseRecordPicksTheMultiplier(
        type: String, flags: UInt32, category: ReferenceFadeCategory
    ) throws {
        try writeLooseFile("meshes/thing.nif", unitNIF())
        let base = ESMFixture.record(
            type, formID: 0x100, flags: flags,
            data: ESMFixture.field("EDID", ESMFixture.zstring("Thing"))
                + ESMFixture.field("MODL", ESMFixture.zstring("thing.nif"))
        )
        #expect(try drawnCategories(statics: Data(), bases: [type: base]) == [category])
    }

    @Test(.enabled(if: Self.hasDevice)) func aStaticIsAnObject() throws {
        try writeLooseFile("meshes/thing.nif", unitNIF())
        let base = statRecord(formID: 0x100, modelPath: "thing.nif")
        #expect(try drawnCategories(statics: base, bases: [:]) == [.object])
    }

    /// A reference with flag 0x10000 has a range of its own, and 0x8000 goes before it.
    @Test(.enabled(if: Self.hasDevice), arguments: [
        (UInt32(0x10000), ReferenceFadeCategory.distant), (0x18000, .visibleWhenDistant),
        (0x8000, .visibleWhenDistant)
    ])
    func theReferenceFlagsGoBeforeTheBase(
        flags: UInt32, category: ReferenceFadeCategory
    ) throws {
        try writeLooseFile("meshes/thing.nif", unitNIF())
        let base = statRecord(formID: 0x100, modelPath: "thing.nif")
        #expect(try drawnCategories(statics: base, bases: [:], flags: flags) == [category])
    }

    private func drawnCategories(
        statics: Data, bases: [String: Data], flags: UInt32 = 0
    ) throws -> [ReferenceFadeCategory] {
        var reference = refrRecord(formID: 0x200, base: 0x100)
        // The flags follow the type and the size in a record header.
        var bytes = Data()
        bytes.appendUInt32(flags)
        reference.replaceSubrange(8 ..< 12, with: bytes)
        let scene = try build(pluginData: plugin(
            temporaryRefs: reference,
            statRecords: statics, modelBaseRecords: bases
        ))
        let groups = scene.renderScene.opaque + scene.renderScene.alphaTested
        return groups.flatMap(\.instances).map { instance in instance.fadeCategory }
    }
}
