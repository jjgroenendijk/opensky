// The places the compass reads each frame, and the points of the floating quest markers.

import Foundation
import OpenSkyEngineTesting
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
@testable import OpenSkyMenuAdapters
import OpenSkyMenusInterface
import OpenSkySessionInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct CompassAdapterTests {
    private let host = MenuHost()
    private let records = FakeMenuRecords()
    private let lookup: PlacedRecordLookup

    private static func key(_ id: UInt32) -> ReferenceKey {
        .plugin(name: "skyrim.esm", objectID: id)
    }

    init() throws {
        let plugin = try ESMFile(data: CellSceneFixture().doorPairPlugin())
        lookup = PlacedRecordLookup(index: LoadOrderRecordIndex(plugins: [("Skyrim.esm", plugin)]))
        host.menuRecords = records
        host.fakeStreamer.placedRecords = lookup
    }

    private func startSession(at feet: SIMD3<Float>) {
        let session = FakeGameSessionPort()
        let walk = FakeWalkPort()
        walk.feetPosition = feet
        session.walkController = walk
        host.gameSession = session
    }

    private func target(_ id: UInt32, isDoor: Bool = false) -> QuestCompassTarget {
        QuestCompassTarget(reference: Self.key(id), position: .one, isDoor: isDoor)
    }

    @Test func withoutASessionThereIsNoFrame() {
        #expect(CompassAdapter(game: host).frame(of: []) == nil)
    }

    @Test func aTargetStandsWhereItIsNow() throws {
        startSession(at: [7, 8, 9])
        let adapter = CompassAdapter(game: host)
        let placed = try #require(adapter.frame(of: [target(0x212)]))
        #expect(placed.player == [7, 8, 9])
        #expect(placed.quests == [CompassQuestPoint(position: [500, 0, 0])])
        host.fakeWorldState.componentResult = ReferenceTransformOverride(
            placement: PlacedReference.Placement(position: [1, 2, 3], rotation: .zero), scale: 1
        )
        #expect(adapter.frame(of: [target(0x212)])?.quests.first?.position == [1, 2, 3])
        host.fakeWorldState.componentResult = nil
        let unknown = QuestCompassTarget(reference: .generated(9), position: .one)
        #expect(adapter.frame(of: [unknown])?.quests.first?.position == .one)
    }

    @Test func theFightersOfThePlayerAreItsEnemies() {
        startSession(at: .zero)
        let loop = FakeCombatLoopRuntimePort()
        loop.fightersResult = [Self.key(0x212), Self.key(0x210)]
        host.fakeCombat.loop = loop
        #expect(CompassAdapter(game: host).frame(of: [])?.enemies == [[500, 0, 0], [100, 0, 0]])
    }

    @Test func aDoorsMarkerStandsHigherThanAnObjects() {
        startSession(at: .zero)
        let adapter = CompassAdapter(game: host)
        host.fakeStreamer.referenceEntryKeyResult = lookup.entry(for: Self.key(0x210))
        #expect(
            adapter.frame(of: [target(0x210, isDoor: true)])?.quests.first?.floating
                == [100, 0, 64]
        )
        host.fakeStreamer.referenceEntryKeyResult = lookup.entry(for: Self.key(0x212))
        #expect(adapter.frame(of: [target(0x212)])?.quests.first?.floating == [500, 0, 20])
    }

    /// Without a model the middle of the record's box counts, turned and scaled as the object.
    @Test func theMarkerStandsAboveTheMiddleOfTheBox() throws {
        var box = Data()
        for value in [-10, -20, 0, 10, 20, 100] as [Int16] {
            box.appendUInt16(UInt16(bitPattern: value))
        }
        let door = ESMFixture.record(
            "DOOR", formID: 0x100, data: ESMFixture.field("OBND", box)
        )
        let file = try ESMFile(
            data: ESMFixture.tes4(masters: []) + ESMFixture.topGroup("DOOR", contents: door)
        )
        records.locationKeywords = KeywordStore(index: RecordIndex(
            plugins: [("Skyrim.esm", file)], recordTypes: ["DOOR"]
        ))
        startSession(at: .zero)
        host.fakeStreamer.referenceEntryKeyResult = lookup.entry(for: Self.key(0x210))
        let point = CompassAdapter(game: host).frame(of: [target(0x210)])?.quests.first?.floating
        #expect(point == [100, 0, 114])
    }

    @Test func aFileThatIsNoModelHasNoMiddle() {
        #expect(throws: (any Error).self) {
            try CompassAdapter.centre(ofMeshAt: "meshes\\none.nif", in: InMemoryFileSource())
        }
    }
}

extension CompassAdapterTests {
    /// The middle of the model counts before the record's box.
    @Test func theMarkerStandsAboveTheMiddleOfTheModel() throws {
        let door = ESMFixture.record(
            "DOOR", formID: 0x100, data: ESMFixture.field("MODL", ESMFixture.zstring("door.nif"))
        )
        let file = try ESMFile(
            data: ESMFixture.tes4(masters: []) + ESMFixture.topGroup("DOOR", contents: door)
        )
        records.locationKeywords = KeywordStore(index: RecordIndex(
            plugins: [("Skyrim.esm", file)], recordTypes: ["DOOR"]
        ))
        let files = try InMemoryFileSource(files: [
            "meshes\\door.nif": CellSceneFixture().staticNIF(
                positions: [[0, 0, 0], [40, 0, 0], [0, 20, 100]]
            )
        ])
        startSession(at: .zero)
        host.fakeStreamer.referenceEntryKeyResult = lookup.entry(for: Self.key(0x210))
        let adapter = CompassAdapter(game: host)
        adapter.modelCentres = AssetLoader(worker: ImmediateAssetLoadWorker { path in
            try CompassAdapter.centre(ofMeshAt: path, in: files)
        })
        let point = try #require(
            adapter.frame(of: [target(0x210)])?.quests.first?.floating
        )
        #expect(point.x == 120)
        #expect(point.y == 10)
    }
}
