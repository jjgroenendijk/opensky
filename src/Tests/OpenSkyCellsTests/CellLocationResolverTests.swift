// A cell's location: its XLCN link first, then the LCTN cell lists for an exterior.

import Foundation
@testable import OpenSkyCells
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyRendering
import Testing

struct CellLocationResolverTests {
    @Test
    func linkWinsOverTheCellList() throws {
        let resolver = try Self.resolver()
        let scene = Self.scene(.exterior(CellCoordinate(x: 4, y: -20)), link: 0x30)

        #expect(resolver.location(of: scene) == Self.fort)
    }

    @Test
    func exteriorWithoutLinkUsesTheCellList() throws {
        let resolver = try Self.resolver()

        #expect(resolver.location(of: Self.scene(.exterior(CellCoordinate(x: 4, y: -20))))
            == ResolvedFormID(plugin: "Base.esm", objectID: 0x20))
        #expect(resolver.location(of: Self.scene(.exterior(CellCoordinate(x: 9, y: 9)))) == nil)
        #expect(resolver.location(of: Self.scene(.interior(FormID(0x40)))) == nil)
    }

    @Test
    func anUnclaimedCellTakesItsWorldspaceLocation() throws {
        let resolver = try Self.resolver()
        let city = Self.scene(.exterior(CellCoordinate(x: 1, y: 1)), worldspace: Self.city)

        #expect(resolver.location(of: city) == Self.fort)
    }

    @Test
    func musicFollowsTheResolvedLocation() throws {
        let resolver = try Self.resolver()
        let linked = Self.scene(.exterior(CellCoordinate(x: 4, y: -20)), link: 0x30)
        #expect(resolver.musicType(of: linked.locationKey) == FormID(0x50))
        let town = Self.scene(.exterior(CellCoordinate(x: 4, y: -20)))
        #expect(resolver.musicType(of: town.locationKey) == nil)
    }

    /// The zone's location counts before the cell's own link and before the cell list.
    @Test
    func theEncounterZonesLocationAnswersFirst() throws {
        let resolver = try Self.resolver()
        let place = CellSceneLocation.exterior(CellCoordinate(x: 4, y: -20))
        let zoned = Self.scene(place, link: 0x20, zone: 0x60)
        #expect(resolver.location(of: zoned) == Self.fort)
        #expect(resolver.musicType(of: zoned.locationKey) == FormID(0x50))
        let town = ResolvedFormID(plugin: "Base.esm", objectID: 0x20)
        #expect(resolver.location(of: Self.scene(place, zone: 0x61)) == town, "no location")
        #expect(resolver.location(of: Self.scene(place, zone: 0x62)) == town, "no such zone")
        let cave = Self.scene(.interior(FormID(0x40)), zone: 0x60)
        #expect(resolver.location(of: cave) == Self.fort)
    }

    /// With no cell loaded the cell list answers before the zone, and the worldspace's own
    /// location comes last.
    @Test
    func aPlaceWithoutALoadedCellAsksTheCellListFirst() throws {
        let resolver = try Self.resolver()
        let listed = CellSceneLocation.exterior(CellCoordinate(x: 4, y: -20))
        let empty = CellSceneLocation.exterior(CellCoordinate(x: 9, y: 9))
        func location(
            _ place: CellSceneLocation, zone: UInt32? = nil, worldspace: UInt32 = Self.world
        ) -> ResolvedFormID? {
            resolver.unloadedLocation(
                of: Self.scene(place, zone: zone, worldspace: worldspace).locationKey
            )
        }
        #expect(location(listed, zone: 0x60)
            == ResolvedFormID(plugin: "Base.esm", objectID: 0x20))
        #expect(location(empty, zone: 0x60) == Self.fort)
        #expect(location(empty) == nil)
        #expect(location(empty, worldspace: Self.city) == Self.fort)
        #expect(location(.interior(FormID(0x40)), zone: 0x60) == Self.fort)
    }

    // MARK: - Fixtures

    private static let world: UInt32 = 0x3C
    private static let city: UInt32 = 0x3D
    private static let fort = ResolvedFormID(plugin: "Base.esm", objectID: 0x30)

    private static func resolver() throws -> CellLocationResolver {
        var data = ESMFixture.tes4(masters: [])
        data += ESMFixture.topGroup("LCTN", contents: [
            LocationFixture.recordBytes(0x20, "Town", cellLists: [
                .init("LCEC", worldspace: world, cells: [CellCoordinate(x: 4, y: -20)])
            ]),
            LocationFixture.recordBytes(0x30, "Fort", music: 0x50)
        ].reduce(Data(), +))
        data += ESMFixture.topGroup("WRLD", contents: ESMFixture.recordBytes(
            "WRLD", formID: city,
            fields: [("EDID", ESMFixture.zstring("City")), ("XLCN", ESMFixture.words([0x30]))]
        ))
        data += ESMFixture.topGroup("ECZN", contents: [(0x60, 0x30), (0x61, 0)].map { id, place in
            ESMFixture.record(
                "ECZN", formID: id, data: ESMFixture.field("DATA", ESMFixture.u32(0, place, 0))
            )
        }.reduce(Data(), +))
        let plugins = try [("Base.esm", ESMFile(data: data))]
        return CellLocationResolver(
            store: LocationStore(plugins: plugins),
            encounterZones: EncounterZoneStore(plugins: plugins)
        )
    }

    private static func scene(
        _ location: CellSceneLocation, link: UInt32? = nil, zone: UInt32? = nil,
        worldspace: UInt32 = world
    ) -> CellScene {
        var scene = CellScene(
            renderScene: RenderScene(instances: []),
            summary: CellLoadSummary(
                cellName: "test", gridX: 0, gridY: 0,
                totalRefCount: 0, drawnRefCount: 0,
                unsupportedBaseSkipCount: 0, markerSkipCount: 0,
                modelFailureSkipCount: 0, malformedRefSkipCount: 0,
                modelCount: 0, textureCount: 0, missingTextureCount: 0
            ),
            bounds: nil,
            location: location,
            locationLink: link.map { FormID($0) },
            ownerPluginName: "Base.esm",
            worldspace: FormID(worldspace)
        )
        scene.encounterZone = zone.map { FormID($0) }
        return scene
    }
}
