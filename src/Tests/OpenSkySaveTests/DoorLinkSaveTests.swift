// RDLK chunk: a random door's link comes back, and a session with no link writes
// no chunk.

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkySave
import OpenSkySaveFixtures
@testable import OpenSkyWorldState
import Testing

@MainActor
struct DoorLinkSaveTests {
    private let cellarDoor = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x0001_2345)
    private let caveDoor = ReferenceKey.plugin(name: "dawnguard.esm", objectID: 0x0000_0ABC)

    @Test func bothSidesOfALinkSurviveAnEncodeAndDecode() throws {
        let original = OpenSkySaveFixture.snapshot(
            [
                OpenSkySaveFixture.entry(
                    key: cellarDoor,
                    cell: .exterior(CellCoordinate(x: 5, y: -24)),
                    components: [ReferenceDoorLink(door: caveDoor).erased]
                ),
                OpenSkySaveFixture.entry(
                    key: caveDoor,
                    cell: .interior(FormID(0x0000_1D00)),
                    components: [ReferenceDoorLink(door: cellarDoor).erased]
                )
            ],
            bystanderCell: OpenSkySaveFixture.riverwood
        )
        let data = OpenSkySaveFixture.encode(original)
        #expect(data.range(of: Data("RDLK".utf8)) != nil)
        let file = try OpenSkySaveDecoder.decode(data)
        #expect(file.snapshot == original)
        #expect(file.snapshot[cellarDoor]?.component(ReferenceDoorLink.self)?.door == caveDoor)
    }

    @Test func theLastDestinationIndexSurvivesAndAnOlderChunkStillLoads() throws {
        let used = ReferenceDoorLink(door: caveDoor, destinationIndex: 2)
        let found = ReferenceDoorLink(door: cellarDoor)
        var payload = BinaryWriter()
        payload.writeUInt32(2)
        for (key, link) in [(cellarDoor, used), (caveDoor, found)] {
            payload.writeKey(key)
            payload.writeCell(nil)
            payload.writeKey(link.door)
        }
        let older = try OpenSkySaveDoorLinkDecoder.decodeDoorLinks(payload.data)
        #expect(older.map(\.link.door) == [caveDoor, cellarDoor])
        #expect(older.allSatisfy { $0.link.destinationIndex == nil })

        payload.writeUInt32(3)
        payload.writeUInt32(0)
        let newer = try OpenSkySaveDoorLinkDecoder.decodeDoorLinks(payload.data)
        #expect(newer.map(\.link) == [used, found])

        let original = OpenSkySaveFixture.snapshot(
            [OpenSkySaveFixture.entry(
                key: cellarDoor,
                cell: .interior(FormID(0x0000_1D00)),
                components: [used.erased]
            )],
            bystanderCell: OpenSkySaveFixture.riverwood
        )
        let file = try OpenSkySaveDecoder.decode(OpenSkySaveFixture.encode(original))
        #expect(file.snapshot[cellarDoor]?.component(ReferenceDoorLink.self) == used)
    }

    @Test func noLinkWritesNoChunk() {
        let data = OpenSkySaveFixture.encode(
            OpenSkySaveFixture.snapshot([], bystanderCell: OpenSkySaveFixture.riverwood)
        )
        #expect(data.range(of: Data("RDLK".utf8)) == nil)
    }
}
