// A reference of a static that a weather's `TNAM` lists carries its own FormID to the draw,
// so the weather can fade it (docs/skyrim/sky/weather-events.md#sky-statics).

import Foundation
import OpenSkyCells
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyRendering
import OpenSkyTagsTesting
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
struct CellSceneBuilderSkyStaticTests: CellSceneBuilderFixture {
    let dataURL: URL

    init() throws {
        dataURL = try Self.makeDataDirectory()
    }

    @Test(.enabled(if: Self.hasDevice)) func onlyAListedStaticIsASkyStatic() throws {
        try writeLooseFile("meshes/cloud.nif", unitNIF())
        try writeLooseFile("meshes/rock.nif", unitNIF())
        var listed = Data()
        listed.appendUInt32(0x100)
        let weather = ESMFixture.record(
            "WTHR", formID: 0x300,
            data: ESMFixture.field("EDID", ESMFixture.zstring("Cloudy"))
                + ESMFixture.field("DATA", Data(count: 19)) + ESMFixture.field("TNAM", listed)
        )
        let scene = try build(pluginData: plugin(
            temporaryRefs: refrRecord(formID: 0x200, base: 0x100)
                + refrRecord(formID: 0x201, base: 0x101),
            statRecords: statRecord(formID: 0x100, modelPath: "cloud.nif")
                + statRecord(formID: 0x101, modelPath: "rock.nif"),
            modelBaseRecords: ["WTHR": weather]
        ))
        let groups = scene.renderScene.opaque + scene.renderScene.alphaTested
        let statics = groups.flatMap(\.instances).map(\.skyStatic).sorted()
        #expect(statics == [0, 0x200])
    }

    /// Only a static that a script fades is drawn under its own FormID.
    @Test(.enabled(if: Self.hasDevice)) func aFadingStaticIsDrawnAlone() throws {
        try writeLooseFile("meshes/rock.nif", unitNIF())
        let key = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x200)
        let scene = try build(
            pluginData: plugin(
                temporaryRefs: refrRecord(formID: 0x200, base: 0x100)
                    + refrRecord(formID: 0x201, base: 0x100),
                statRecords: statRecord(formID: 0x100, modelPath: "rock.nif")
            ),
            state: WorldStateSnapshot(
                entries: [WorldStateSnapshotEntry(
                    key: key,
                    delta: ReferenceStateDelta(components: [.fade: ReferenceFadeState().erased])
                )],
                nextGeneratedSequence: 1, sequence: 1
            )
        )
        let groups = scene.renderScene.opaque + scene.renderScene.alphaTested
        #expect(groups.flatMap(\.instances).map(\.referenceFormID).sorted() == [0, 0x200])
    }
}
