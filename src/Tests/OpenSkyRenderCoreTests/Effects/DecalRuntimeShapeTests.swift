// A projectile's decal shape: square, projected along the shot, and its ENAM layer.

import Foundation
@testable import OpenSkyFormatsESM
@testable import OpenSkyRenderCore
import simd
import Testing

struct DecalRuntimeShapeTests {
    private let up = SIMD3<Float>(0, 0, 1)

    @Test func aShotStraightDownGivesASquareOnTheSurface() throws {
        let look = try #require(DecalRuntimeLimitTests.square)
        var runtime = DecalRuntime()
        let placed = runtime.place(look, at: .zero, normal: up, direction: SIMD3(0, 0, -1))
        #expect(placed != nil)
        let decal = try #require(runtime.decals.first)
        #expect(abs(simd_length(decal.axisU) - 8) < 1e-4)
        #expect(abs(simd_length(decal.axisV) - 8) < 1e-4)
        #expect(abs(decal.axisU.z) < 1e-4 && abs(decal.axisV.z) < 1e-4)
    }

    @Test func anObliqueShotStretchesTheDecalAlongItsFlight() throws {
        let look = try #require(DecalRuntimeLimitTests.square)
        var runtime = DecalRuntime()
        let slanted = simd_normalize(SIMD3<Float>(1, 0, -1))
        let placed = runtime.place(look, at: .zero, normal: up, direction: slanted)
        #expect(placed != nil)
        let decal = try #require(runtime.decals.first)
        // Both axes lie on the surface, and the area grows by 1 / cos(45°).
        #expect(abs(decal.axisU.z) < 1e-4 && abs(decal.axisV.z) < 1e-4)
        let area = simd_length(simd_cross(decal.axisU, decal.axisV))
        #expect(abs(area - 64 * Float(2).squareRoot()) < 0.01)
    }

    @Test func aGrazingShotLaysTheDecalFlat() throws {
        let look = try #require(DecalRuntimeLimitTests.square)
        var runtime = DecalRuntime()
        let grazing = simd_normalize(SIMD3<Float>(1, 0, -0.1))
        let placed = runtime.place(look, at: .zero, normal: up, direction: grazing)
        #expect(placed != nil)
        let decal = try #require(runtime.decals.first)
        let area = simd_length(simd_cross(decal.axisU, decal.axisV))
        #expect(abs(area - 64) < 0.01)
    }

    @Test func aLayerTakesTheShapeOfItsDecalAndIsNotSpaced() throws {
        let look = try #require(DecalRuntimeLimitTests.square)
        var runtime = DecalRuntime()
        let placed = runtime.place(look, at: .zero, normal: up)
        let id = try #require(placed)
        let layered = runtime.layer(look, over: id)
        let layer = try #require(layered)
        #expect(layer != id)
        #expect(runtime.decals.count == 2)
        #expect(runtime.decals[1].axisU == runtime.decals[0].axisU)
        #expect(runtime.decals[1].center == runtime.decals[0].center)
        #expect(runtime.layer(look, over: 999) == nil)
        runtime.remove(id: id)
        #expect(runtime.decals.map(\.id) == [layer])
    }
}
