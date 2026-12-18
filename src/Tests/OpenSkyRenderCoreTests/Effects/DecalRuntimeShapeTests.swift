// A decal's shape: square for a projectile, along the surface normal, the shared angle
// cosine, and its ENAM layer.

import Foundation
@testable import OpenSkyFormatsESM
@testable import OpenSkyRenderCore
import simd
import Testing

struct DecalRuntimeShapeTests {
    private let up = SIMD3<Float>(0, 0, 1)

    @Test func aProjectileDecalIsASquareOnTheSurface() throws {
        let look = try #require(DecalRuntimeLimitTests.square)
        var runtime = DecalRuntime()
        let placed = runtime.place(look, at: .zero, normal: up, square: true)
        #expect(placed != nil)
        let decal = try #require(runtime.decals.first)
        #expect(abs(simd_length(decal.axisU) - 8) < 1e-4)
        #expect(abs(simd_length(decal.axisV) - 8) < 1e-4)
        #expect(abs(decal.axisU.z) < 1e-4 && abs(decal.axisV.z) < 1e-4)
    }

    /// The box lies along the wall's normal, so a slanted hit leaves the same square.
    @Test func aDecalOnAWallFacesTheWallsNormal() throws {
        let look = try #require(DecalRuntimeLimitTests.square)
        var runtime = DecalRuntime()
        let wall = SIMD3<Float>(1, 0, 0)
        runtime.place(look, at: .zero, normal: wall, square: true)
        let decal = try #require(runtime.decals.first)
        #expect(abs(simd_dot(decal.normal, wall) - 1) < 1e-4)
        let area = simd_length(simd_cross(decal.axisU, decal.axisV))
        #expect(abs(area - 64) < 0.01)
    }

    @Test func anImpactAngleSetsTheSharedCosine() throws {
        let look = try #require(DecalRuntimeLimitTests.square)
        var runtime = DecalRuntime()
        #expect(runtime.angleCosine == 0.25)
        runtime.place(look, at: .zero, normal: up, angle: 60)
        #expect(abs(runtime.angleCosine - 0.5) < 1e-5)
        runtime.place(look, at: SIMD3(500, 0, 0), normal: up, angle: 90)
        #expect(runtime.angleCosine == 0.01)
        runtime.place(look, at: SIMD3(900, 0, 0), normal: up)
        #expect(runtime.angleCosine == 0.01)
    }

    /// Kept only above the threshold, and faded toward it.
    @Test func theAngleFadeRisesFromTheThreshold() {
        #expect(DecalRuntime.angleFade(cosine: 0.5, threshold: 0.5) == 0)
        #expect(DecalRuntime.angleFade(cosine: 0.4, threshold: 0.5) == 0)
        #expect(abs(DecalRuntime.angleFade(cosine: 0.75, threshold: 0.5) - 0.5) < 1e-6)
        #expect(DecalRuntime.angleFade(cosine: 1, threshold: 0.5) == 1)
        #expect(DecalRuntime.angleFade(cosine: 1, threshold: 1) == 0)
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
