// The local map's boxes: when the streamer measures them, and what stays between.

import OpenSkyCells
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyTerrain
@testable import OpenSkyWorld
import OpenSkyWorldFixtures
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct CellStreamerAreaBoundsTests {
    private static func box(_ size: Float) -> ModelBounds {
        ModelBounds(min: .zero, max: SIMD3(repeating: size))
    }

    private static func scene(
        location: CellSceneLocation? = nil, fixedBodies: ModelBounds?, landHeight: Float? = nil,
        hasLandscape: Bool = true, doorPieces: [NavigationObstaclePiece] = []
    ) throws -> CellScene {
        var collision = StaticCollisionSet(
            location: location, shapes: [], stats: StaticCollisionStats()
        )
        collision.fixedBodyBounds = fixedBodies
        collision.doorPieces = doorPieces
        let land = try landHeight.map { height in
            try #require(TerrainHeightField(
                coordinate: CellCoordinate(x: 0, y: 0),
                heights: [Float](repeating: height, count: Land.vertexCount),
                hasLandscape: hasLandscape
            ))
        }
        let empty = CellStreamerFixture.cellScene()
        return CellScene(
            renderScene: empty.renderScene, summary: empty.summary, bounds: empty.bounds,
            location: location, terrainHeightField: land, staticCollision: collision
        )
    }

    @Test func anInteriorIsMeasuredOnce() throws {
        let streamer = CellStreamerFixture.makeStreamer(runner: ManualCellBuildRunner())
        let first = CellSceneLocation.interior(FormID(0x10))
        streamer.interiorScene = try Self.scene(location: first, fixedBodies: nil)
        streamer.measureAreaBounds()
        #expect(streamer.areaBounds.fixedBodies == nil)
        streamer.interiorScene = try Self.scene(location: first, fixedBodies: Self.box(10))
        streamer.measureAreaBounds()
        #expect(streamer.areaBounds.fixedBodies == Self.box(10), "an empty cell is tried again")
        streamer.interiorScene = try Self.scene(location: first, fixedBodies: Self.box(20))
        streamer.measureAreaBounds()
        #expect(streamer.areaBounds.fixedBodies == Self.box(10), "a rebuild changes nothing")
        let second = CellSceneLocation.interior(FormID(0x11))
        streamer.interiorScene = try Self.scene(location: second, fixedBodies: Self.box(30))
        streamer.measureAreaBounds()
        #expect(streamer.areaBounds.fixedBodies == Self.box(30))
    }

    @Test func anExteriorIsMeasuredWhenItsGridIsIn() throws {
        let runner = ManualCellBuildRunner()
        let streamer = CellStreamerFixture.makeStreamer(runner: runner, radius: 0)
        let cell = CellStreamerFixture.coordinate(0, 0)
        let camera = CellGridManager.cellCenter(of: cell)
        streamer.update(cameraPosition: camera)
        #expect(streamer.areaBounds.land == nil)
        try runner.complete(cell, with: .success(
            Self.scene(fixedBodies: Self.box(10), landHeight: 7)
        ))
        streamer.update(cameraPosition: camera)
        #expect(streamer.areaBounds.land == nil, "the check runs before the update")
        streamer.update(cameraPosition: camera)
        #expect(streamer.areaBounds.land?.max == SIMD3(4096, 4096, 7))
        #expect(streamer.areaBounds.fixedBodies == Self.box(10))
    }

    /// The leaves of a double door are two pieces of one reference.
    @Test func theDoorPiecesOfTheLoadedCellsAreGroupedByDoor() throws {
        let streamer = CellStreamerFixture.makeStreamer(runner: ManualCellBuildRunner())
        #expect(streamer.navigationDoorPieces.isEmpty)
        let pieces = [FormID(0x20), FormID(0x20), FormID(0x21)].map {
            NavigationObstaclePiece(
                reference: $0, bounds: Self.box(10), transform: matrix_identity_float4x4
            )
        }
        streamer.interiorScene = try Self.scene(
            location: .interior(FormID(0x10)), fixedBodies: nil, doorPieces: pieces
        )
        let doors = streamer.navigationDoorPieces
        #expect(doors.mapValues(\.count) == [FormID(0x20): 2, FormID(0x21): 1])
    }

    /// The land of a "no landscape" world collides and does not count here.
    @Test func hiddenWorldLandIsNotMeasured() throws {
        let streamer = CellStreamerFixture.makeStreamer(runner: ManualCellBuildRunner())
        streamer.interiorScene = try Self.scene(
            location: .interior(FormID(0x10)), fixedBodies: Self.box(10), landHeight: 7,
            hasLandscape: false
        )
        streamer.measureAreaBounds()
        #expect(streamer.areaBounds.land == nil)
        #expect(streamer.areaBounds.fixedBodies == Self.box(10))
    }

    /// The measure after a border comes in the next update, from the cells that are in.
    @Test func aCellThatLoadsAfterTheBorderDoesNotCount() throws {
        let runner = ManualCellBuildRunner()
        let streamer = CellStreamerFixture.makeStreamer(runner: runner, radius: 0)
        let first = CellStreamerFixture.coordinate(0, 0)
        let second = CellStreamerFixture.coordinate(1, 0)
        streamer.update(cameraPosition: CellGridManager.cellCenter(of: first))
        try runner.complete(first, with: .success(Self.scene(
            fixedBodies: Self.box(10), landHeight: 7
        )))
        streamer.update(cameraPosition: CellGridManager.cellCenter(of: first))
        streamer.update(cameraPosition: CellGridManager.cellCenter(of: second))
        let old = streamer.areaBounds
        #expect(old.land != nil)
        streamer.update(cameraPosition: CellGridManager.cellCenter(of: second))
        #expect(streamer.areaBounds == old, "no cell of the new grid is in, so the old box stays")
        try runner.complete(second, with: .success(Self.scene(
            fixedBodies: Self.box(20), landHeight: 9
        )))
        streamer.update(cameraPosition: CellGridManager.cellCenter(of: second))
        streamer.update(cameraPosition: CellGridManager.cellCenter(of: second))
        #expect(streamer.areaBounds.land?.max.z == 9)
    }

    @Test func aPlaceWithoutLandKeepsTheOldLand() {
        var boxes = LoadedAreaBounds()
        let home = LoadedAreaBounds.Place(worldspace: "Tamriel", cell: nil)
        boxes.measure(home, cells: [
            .init(land: Self.box(1), fixedBodies: nil), .init(land: Self.box(2), fixedBodies: nil)
        ])
        #expect(boxes.land == Self.box(2))
        #expect(boxes.isMeasured(home))
        let inside = LoadedAreaBounds.Place(worldspace: nil, cell: .interior(FormID(1)))
        boxes.measure(inside, cells: [])
        #expect(!boxes.isMeasured(inside), "nothing was loaded")
        boxes.measure(inside, cells: [.init(land: nil, fixedBodies: Self.box(3))])
        #expect(boxes.land == Self.box(2))
        #expect(boxes.fixedBodies == Self.box(3))
    }
}
