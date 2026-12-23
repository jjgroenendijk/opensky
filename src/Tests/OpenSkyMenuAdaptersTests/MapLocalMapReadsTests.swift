// The map adapter hands the local map look to the session, reads north from the
// NorthMarker, and names a nameless marker by its regions. The race adapter poses the
// player through the session's locomotion.

import Foundation
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyMenuAdapters
import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyRenderCore
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
struct MapLocalMapReadsTests {
    private let host = MenuHost()
    private typealias Fixture = ESMFixture

    @Test func theLocalMapLookAndNorthGoThroughTheSession() {
        let session = FakeGameSessionPort()
        host.gameSession = session
        let map = MapWorldAdapter(game: host)
        map.setLocalMapLook(LocalMapLook(fog: nil))
        #expect(session.localMapLook != nil)
        #expect(map.localMapNorth == 0, "outdoors in a world without fixed dimensions")
        let interior = FakeCellScenePort()
        interior.references = .empty
        host.fakeStreamer.interiorScene = interior
        #expect(map.localMapNorth == 0, "an interior without a NorthMarker")
    }

    /// The built-in marker door has no marker, and a random door has no name.
    @Test func theLocalMapListsTheSeenDoorsOfTheCell() {
        let interior = FormID(0x500)
        let destination = PlacedReference.TeleportDestination(
            door: FormID(0x900),
            placement: PlacedReference.Placement(position: .zero, rotation: .zero), flags: []
        )
        func entry(_ id: UInt32, base: UInt32) -> RuntimeReferenceEntry {
            let record = PlacedReference(
                spawnedBase: FormID(base),
                placement: PlacedReference.Placement(position: .zero, rotation: .zero),
                scale: 1, count: 1, formID: FormID(id)
            )
            return RuntimeReferenceEntry(
                key: ReferenceKey(
                    resolved: ResolvedFormID(plugin: "Skyrim.esm", objectID: id)
                ),
                formID: FormID(id), isPersistent: true, record: .reference(record)
            )
        }
        let scene = FakeCellScenePort()
        scene.location = .interior(interior)
        scene.references = RuntimeReferenceIndex(entries: [
            entry(1, base: 0x100), entry(2, base: 0x4), entry(3, base: 0x100)
        ])
        scene.doors = [
            PlacedDoor(reference: FormID(1), position: .zero, destination: destination),
            PlacedDoor(reference: FormID(2), position: .zero, destination: destination),
            PlacedDoor(reference: FormID(3), position: SIMD3(600, 0, 0), destination: nil),
            PlacedDoor(reference: FormID(4), position: .zero, destination: destination)
        ]
        host.fakeStreamer.interiorScene = scene
        host.fakeStreamer.residents.interactionNameResult = "Riverwood"
        let map = MapWorldAdapter(game: host)
        #expect(map.localMapDoors.isEmpty, "nothing is seen yet")
        var fog = LocalMapFogState()
        fog.reveal(LocalMapFogState.unit(at: .zero, interior: interior), around: .zero)
        host.fakeWorldState.componentResult = fog
        #expect(map.localMapDoors.map(\.name) == ["Riverwood", ""])
        scene.localMapHidePlanes = [LocalMapHidePlane(
            placement: PlacedReference.Placement(position: .zero, rotation: .zero), scale: 1
        )]
        #expect(map.localMapDoors.map(\.name) == [""], "the plane hides the first door")
        host.fakeStreamer.interiorScene = nil
        #expect(map.localMapDoors.isEmpty, "no cell of the grid is loaded")
    }

    /// A marker without `FULL` takes the regions' map name, then the world's, then
    /// "Wilderness".
    @Test func aNamelessMarkerTakesThePlaceName() throws {
        let marker = Fixture.recordBytes("REFR", formID: 0x900, fields: [
            ("NAME", Fixture.u32(0x10)),
            ("XMRK", Data()),
            ("FNAM", Fixture.u8(0x03)),
            ("TNAM", Fixture.u8(2, 0)),
            ("DATA", Fixture.f32(100, 200, 300, 0, 0, 0))
        ])
        let world = Fixture.recordBytes("WRLD", formID: 0x3C, fields: [
            ("EDID", Fixture.zstring("Tamriel"))
        ])
        let cell = Fixture.recordBytes("CELL", formID: 0xD74, fields: [("DATA", Fixture.u16(0))])
        let persistent = Fixture.childGroup(parent: 0xD74, groupType: 8, contents: marker)
        let children = Fixture.childGroup(parent: 0xD74, groupType: 6, contents: persistent)
        let file = try ESMFile(data: Fixture.tes4() + Fixture.topGroup(
            "WRLD",
            contents: world
                + Fixture.childGroup(parent: 0x3C, groupType: 1, contents: cell + children)
        ))
        let records = FakeMenuRecords()
        records.menuRecords = MenuRecordData(
            loadOrder: LoadOrderPlugins([("Skyrim.esm", file)]),
            settings: GameSettingStore(plugins: [])
        )
        host.menuRecords = records
        let sites = MapWorldAdapter(game: host).mapMarkerSites()
        #expect(sites.map(\.name) == [RegionPlaceName.wilderness])
    }

    @Test func theRaceMenuPosesThePlayerThroughTheLocomotion() {
        let session = FakeGameSessionPort()
        let locomotion = FakeLocomotionBridgePort()
        locomotion.realVariableResult = 0.3
        session.locomotion = locomotion
        host.gameSession = session
        let race = MenuWorldAdapter(game: host, now: { Date(timeIntervalSinceReferenceDate: 0) })
            .skillsRace
        #expect(race.playerGraphReal(named: "LookAtOnGain") == 0.3)
        race.setPlayerGraphReal(0.06, named: "LookAtOnGain")
        race.raisePlayerGraphEvent("OffsetBoundStandingPlayerInstant")
        race.setPlayerHeadLook(RaceMenuHeadLook())
        #expect(locomotion.writeCalls.map(\.name) == ["LookAtOnGain"])
        #expect(locomotion.raiseCalls == ["OffsetBoundStandingPlayerInstant"])
        #expect(locomotion.lookTargetOverride != nil)
        race.setPlayerHeadLook(nil)
        #expect(locomotion.lookTargetOverride == nil)
    }
}
