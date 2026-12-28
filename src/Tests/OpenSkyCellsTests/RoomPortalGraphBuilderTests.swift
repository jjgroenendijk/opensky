// The main room of a linked group and the lighting each room shows. See
// docs/skyrim/formats/placed-references.md#room-lighting.

@testable import OpenSkyCells
@testable import OpenSkyFormatsESM
import OpenSkyRenderCore
import simd
import Testing

struct RoomPortalGraphBuilderTests {
    private static func room(
        main: Bool,
        links: [UInt32],
        template: UInt32? = nil,
        imageSpace: UInt32? = nil
    ) -> PlacedReferenceDetails.Room {
        var room = PlacedReferenceDetails.Room()
        room.mainRoomByte = main ? 1 : 0
        room.linkedRooms = links.map { FormID($0) }
        room.lightingTemplate = template.map { FormID($0) }
        room.imageSpace = imageSpace.map { FormID($0) }
        return room
    }

    private static func lighting(red: Float) -> RenderLighting {
        RenderLighting(
            ambientColor: SIMD3(red, 0, 0), directionalAmbient: .black,
            directionalDirection: SIMD3(0, 0, -1), directionalColor: .zero, fog: nil
        )
    }

    @Test func aSecondaryRoomShowsItsMainRoomAndLendsItsTemplate() {
        // 0x10 is secondary and links to 0x11, a secondary that links on to the main 0x12.
        // 0x13 stands alone. 0x14 and 0x15 are secondary rooms with no main room.
        let markers = [
            Self.room(main: false, links: [0x11], template: 0x50, imageSpace: 0x60),
            Self.room(main: false, links: [0x10, 0x12]),
            Self.room(main: true, links: [0x11]),
            Self.room(main: false, links: [], template: 0x51, imageSpace: 0x61),
            Self.room(main: false, links: [0x15]),
            Self.room(main: false, links: [0x14])
        ]
        let index: [UInt32: Int32] = [0x10: 0, 0x11: 1, 0x12: 2, 0x13: 3, 0x14: 4, 0x15: 5]
        let lights = RoomPortalGraphBuilder.lights(of: markers, roomIndex: index) {
            $0 == FormID(0x50) ? Self.lighting(red: 0.5) : Self.lighting(red: 0.1)
        }
        #expect(lights.map(\.mainRoom) == [2, 2, 2, 3, 4, 5])
        #expect(lights[2].lighting?.ambientColor.x == 0.5)
        #expect(lights[0].lighting == lights[2].lighting)
        #expect(lights[2].imageSpace == nil)
        #expect(lights[3].lighting?.ambientColor.x == 0.1)
        #expect(lights[3].imageSpace == FormID(0x61))
        #expect(lights[4].lighting == nil)
    }

    /// 0x10 links to the secondary 0x11 and then to the main 0x12. 0x11 links to the main 0x13.
    /// The direct link wins over the one behind 0x11.
    @Test func directLinksComeBeforeTheLinksBehindThem() {
        let markers = [
            Self.room(main: false, links: [0x11, 0x12]),
            Self.room(main: false, links: [0x13]),
            Self.room(main: true, links: [0x10]),
            Self.room(main: true, links: [0x11])
        ]
        let index: [UInt32: Int32] = [0x10: 0, 0x11: 1, 0x12: 2, 0x13: 3]
        let lights = RoomPortalGraphBuilder.lights(of: markers, roomIndex: index) { _ in nil }
        #expect(lights.map(\.mainRoom) == [2, 3, 2, 3])
    }
}
