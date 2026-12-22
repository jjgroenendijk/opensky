// The world map's cloud model: held once loaded, replaced with the worldspace, drawn only
// with the map open, and timed by a clock of its own
// (docs/skyrim/ui/world-map.md#map-clouds).

import Foundation
import Metal
import OpenSkyEngineTesting
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsTesting
@testable import OpenSkyRenderCore
@testable import OpenSkyRendering
import OpenSkyTagsTesting
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
@MainActor
struct WorldMapCloudsTests {
    private static let bank = "Sky\\Bank.nif"
    private static let isle = "Sky\\Isle.nif"

    /// One triangle under a root node.
    private static func cloudNIF() -> Data {
        var record = Data()
        for value in [Float(1), 2, 3, 0] {
            record.appendFloat32(value)
        }
        record.appendFloat16(0)
        record.appendFloat16(0)
        record.append(contentsOf: [128, 128, 255, 128, 255, 128, 128, 128])
        let shape = NIFFixture.bsTriShape(
            skinRef: -1, shaderPropertyRef: 2, attributes: 0x1B, strideDwords: 7,
            vertexRecords: Array(repeating: record, count: 3), triangles: [0, 1, 2]
        )
        return NIFFixture.file(blocks: [
            .init("NiNode", NIFFixture.niNode(children: [1])),
            .init("BSTriShape", shape),
            .init("BSLightingShaderProperty", NIFFixture.bsLightingShaderProperty())
        ])
    }

    private static func clouds(device: any MTLDevice) -> WorldMapClouds {
        WorldMapClouds(
            fileSystem: InMemoryFileSource(files: [
                "meshes\\" + bank: cloudNIF(), "meshes\\" + isle: cloudNIF()
            ]),
            device: device, immediate: true
        )
    }

    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func theModelIsHeldUntilAnotherOneIsWanted() throws {
        let device = try #require(OffscreenRendererFixture.device)
        let clouds = Self.clouds(device: device)
        #expect(clouds.prepare(nil).added.isEmpty)
        #expect(!clouds.isLoaded)
        let first = clouds.prepare(Self.bank)
        #expect(!first.added.isEmpty)
        #expect(clouds.isLoaded)
        let again = clouds.prepare(Self.bank)
        #expect(again.added.isEmpty && again.retired.isEmpty)
        let changed = clouds.prepare(Self.isle)
        #expect(clouds.path == Self.isle)
        #expect(changed.retired.count == first.added.count)
        #expect(!changed.added.isEmpty)
        _ = clouds.prepare("Sky\\Missing.nif")
        #expect(!clouds.isLoaded)
        #expect(clouds.failure != nil)
    }

    /// The clock runs with the map open and closed. A long frame counts whole.
    @Test func theClockStopsOnlyWhileTheLocalMapShows() {
        var clock = WorldMapCloudClock()
        clock.advance(to: 10, localMapShows: false)
        clock.advance(to: 12, localMapShows: false)
        #expect(abs(clock.seconds - 2) < 0.001)
        clock.advance(to: 15, localMapShows: true)
        #expect(abs(clock.seconds - 2) < 0.001)
        clock.advance(to: 15.5, localMapShows: false)
        #expect(abs(clock.seconds - 2.5) < 0.001)
    }

    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func theCloudsDrawOnlyOnTheWorldMapAndOnTheirClock() throws {
        let device = try #require(OffscreenRendererFixture.device)
        let renderer = try OffscreenRendererFixture.makeRenderer(
            device: device, width: 64, height: 64, scene: RenderScene(instances: []),
            shaderLibrary: ShaderLibraryFixture.library(device: device)
        )
        renderer.worldMapClouds = Self.clouds(device: device)
        renderer.frameInput.worldMapCloudModel = Self.bank
        renderer.prepareWorldMapClouds()
        #expect(renderer.drawnWorldMapClouds == nil)
        _ = try renderer.renderOffscreen(width: 64, height: 64)
        #expect(renderer.lastDrawStats.drawCalls == 0)

        renderer.frameInput.showsWorldMapSky = true
        let scene = try #require(renderer.drawnWorldMapClouds)
        let group = try #require((scene.opaque + scene.alphaTested).first)
        #expect(!group.castsShadows)
        renderer.advanceWorldMapCloudClock()
        renderer.animationTime = 7
        #expect(renderer.materialTime(of: group) == Float(renderer.worldMapCloudSeconds))
        _ = try renderer.renderOffscreen(width: 64, height: 64)
        #expect(renderer.lastDrawStats.drawCalls == 1)
        for allocation in scene.residencyAllocations {
            #expect(renderer.residencySet.containsAllocation(allocation))
        }
    }
}
