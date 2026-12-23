// The route map of the load order: a later plugin's NAVI entry wins, its NVSI list removes
// a navmesh, and a door keeps its place and its partner.

import Foundation
@testable import OpenSkyCells
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsTesting
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import Testing

struct PlacedRecordLookupRoutesTests {
    @Test
    func aLaterPluginReplacesAndRemovesNavmeshes() throws {
        let fixtures = try CellSceneFixture()
        let refs = fixtures.refrRecord(
            formID: 0x210, base: 0x100,
            teleport: TeleportFixture(door: 0x211, position: SIMD3(1, 2, 3), rotation: .zero)
        ) + fixtures.refrRecord(formID: 0x211, base: 0x100)
        let master = try ESMFile(
            data: ESMFixture.tes4(masters: [])
                + ESMFixture.topGroup(
                    "CELL", contents: fixtures.interiorCellGroup(formID: 0x1234, refs: refs)
                )
                + ESMFixture.topGroup("NAVI", contents: NavmeshFixture.naviRecord(
                    infos: NavmeshFixture.info(navmesh: 0x300, doors: [0x210, 0x211])
                        + NavmeshFixture.info(navmesh: 0x301, edgeLinks: [0x300])
                        + NavmeshFixture.info(navmesh: 0x302)
                ))
        )
        let mod = try ESMFile(
            data: ESMFixture.tes4(masters: ["Skyrim.esm"])
                + ESMFixture.topGroup("NAVI", contents: NavmeshFixture.naviRecord(
                    infos: NavmeshFixture.info(
                        navmesh: 0x300, location: SIMD3(7, 8, 9), island: true
                    ) + NavmeshFixture.info(navmesh: 0x303),
                    deleted: [0x302]
                ))
        )
        let lookup = PlacedRecordLookup(index: LoadOrderRecordIndex(
            plugins: [("Skyrim.esm", master), ("Mod.esp", mod)]
        ))
        let routes = lookup.navmeshRoutes()
        // 0x303 has no neighbour, no door, and no island data, so it is dropped.
        #expect(routes.nodes.keys.map(\.rawValue).sorted() == [0x300, 0x301])
        #expect(routes.nodes[FormID(0x300)]?.centre == SIMD3(7, 8, 9))
        #expect(routes.nodes[FormID(0x301)]?.location == .interior(cell: FormID(0x1234)))
        // The winning entry lists no doors, so no door is kept.
        #expect(routes.doors.isEmpty)

        let alone = PlacedRecordLookup(index: LoadOrderRecordIndex(plugins: [(
            "Skyrim.esm",
            master
        )]))
        .navmeshRoutes()
        #expect(alone.doors[FormID(0x210)]?.destination == FormID(0x211))
        // A door without a teleport link is no route door.
        #expect(alone.doors[FormID(0x211)] == nil)
        #expect(alone.doorNavmeshes[FormID(0x211)] == FormID(0x300))
    }
}
