// A shot at an object that is no actor aims at the centre of its box
// (docs/skyrim/formats/nif-extra-data.md#what-uses-the-rest).

import Foundation
@testable import OpenSkyAIAdapters
import OpenSkyEngineTesting
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct ObjectBoxCentresTests {
    private static let target = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x41)
    private static let model = "meshes\\box.nif"

    private static func mesh(withBox: Bool) -> Data {
        NIFFixture.file(blocks: [
            .init("NiNode", NIFFixture.niNode(
                prefix: NIFFixture.avObjectPrefix(extraDataRefs: withBox ? [1] : [])
            )),
            .init("BSBound", NIFBlockFixture.extraData(
                NIFBlockFixture.floats([1, 2, 64, 22, 14, 64])
            ))
        ])
    }

    private static func plugin() throws -> ESMFile {
        try ESMFixture.plugin(records: [
            ESMFixture.record(
                "MSTT",
                formID: 0x40,
                data: ESMFixture.field("OBND", ESMFixture.u16(0, 0, 0, 20, 40, 60))
                    + ESMFixture.field("MODL", ESMFixture.zstring("box.nif"))
            )
        ])
    }

    /// The box is read off the main actor: the record's box answers until the model is there.
    @Test(arguments: [true, false]) func theModelsBoxWinsOverTheRecords(withBox: Bool) throws {
        let host = AIHost()
        let records = FakeAIRecords()
        records.locationKeywords = try KeywordStore(index: RecordIndex(
            plugins: [("Skyrim.esm", Self.plugin())],
            recordTypes: RecordIndex.referenceRecordTypes
        ))
        host.aiRecords = records
        let placed = try PlacedReference(record: ESMFixture.parseRecord(ESMFixture.record(
            "REFR", formID: 0x41, data: ESMFixture.field("NAME", Data([0x40, 0, 0, 0]))
                + ESMFixture.field("DATA", Data(count: 24))
        )))
        host.fakeStreamer.referenceEntryKeyResult = RuntimeReferenceEntry(
            key: Self.target, formID: FormID(0x41), isPersistent: true, record: .reference(placed)
        )
        let adapter = AIWorldAdapter(game: host, stage: nil)
        let files = InMemoryFileSource(files: [Self.model: Self.mesh(withBox: withBox)])
        adapter.frames.objectBoxes.loader = AssetLoader(worker: ImmediateAssetLoadWorker { path in
            try ObjectBoxCentres.centre(ofMeshAt: path, in: files)
        })
        let aim = adapter.packageActs.references.shoutAimPoint(of: Self.target)
        #expect(aim == (withBox ? SIMD3(1, 2, 64) : SIMD3(10, 20, 30)))
    }

    @Test func theFilesOfTheSessionStartOneLoader() {
        let boxes = ObjectBoxCentres()
        boxes.start(files: nil)
        #expect(boxes.centre(ofModel: "box.nif") == nil)
        boxes.start(files: InMemoryFileSource())
        let first = boxes.loader
        boxes.start(files: InMemoryFileSource())
        #expect(first != nil && boxes.loader === first)
    }
}
