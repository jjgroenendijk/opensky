// The rain and snow grid, its layers and scroll, and the weather cross-fade.

import Foundation
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyRenderCore
import simd
import Testing

struct PrecipitationGridTests {
    private typealias Fixture = ESMFixture

    static func geometry(
        type: UInt32, gravity: Float, size: SIMD2<Float>, density: Float
    ) throws -> ShaderParticleGeometry {
        let data = Fixture.f32(gravity, 0, size.x, size.y, 0, 0, 0) + Fixture.u32(1, 1, type)
            + Fixture.u32(5000) + Fixture.f32(density)
        return try ShaderParticleGeometry(record: Fixture.record("SPGD", fields: [
            ("EDID", Fixture.zstring("TestRain")), ("DATA", data)
        ]))
    }

    @Test func aRecordGivesItsKindBoxAndDensity() throws {
        let rain = try #require(PrecipitationParticles(record: Self.geometry(
            type: 0, gravity: 675, size: SIMD2(0.35, 2), density: 2
        )))
        #expect(rain.kind == .rain)
        #expect(rain.boxSize == 5000)
        #expect(rain.density == 2)
        #expect(rain.source == "TestRain")
        let odd = try Self.geometry(type: 7, gravity: 1, size: SIMD2(1, 1), density: 1)
        #expect(PrecipitationParticles(record: odd) == nil)
    }

    private static let rain = PrecipitationParticles(
        source: "rain", kind: .rain, fallSpeed: 600, size: SIMD2(0.5, 2), boxSize: 900,
        density: 2.5
    )

    @Test func densityDrawsWholeLayersAndFadesTheLast() {
        let grid = PrecipitationGrid(particles: Self.rain, seed: 1)
        let points = grid.drawnPoints(centre: .zero, density: 2.5)
        #expect(points.count == 3000)
        #expect(points.first?.alpha == 1)
        #expect(points.last?.alpha == 0.5)
        #expect(grid.drawnPoints(centre: .zero, density: 30).count == 10000)
        #expect(grid.drawnPoints(centre: .zero, density: 0).isEmpty)
    }

    @Test func everyPointStaysInsideTheBoxAroundItsCentre() {
        var grid = PrecipitationGrid(particles: Self.rain, seed: 7)
        grid.advance(deltaTime: 3.3, velocity: SIMD3(120, -40, -600))
        let centre = SIMD3<Float>(5000, -2000, 300)
        for point in grid.drawnPoints(centre: centre, density: 1) {
            #expect(simd_reduce_max(abs(point.position - centre)) <= 450.001)
        }
    }

    @Test func pointsStayFixedInTheWorldWhileTheBoxMoves() {
        let grid = PrecipitationGrid(particles: Self.rain, seed: 3)
        let before = Set(grid.drawnPoints(centre: .zero, density: 1).map(Self.key))
        let after = grid.drawnPoints(centre: SIMD3(10, 0, 0), density: 1).map(Self.key)
        let shared = after.filter(before.contains).count
        #expect(shared > 950, "only \(shared) points kept their place")
    }

    @Test func theScrollFollowsTheVelocityAndWraps() {
        var grid = PrecipitationGrid(particles: Self.rain, seed: 3)
        grid.advance(deltaTime: 1, velocity: SIMD3(0, 0, -1000))
        #expect(abs(grid.scroll.z - 800) < 0.01)
        let wind = WindState(direction: SIMD2(0, 1), speed: 0.4, meanderRange: 0)
        #expect(PrecipitationGrid.velocity(fallSpeed: 675, wind: wind) == SIMD3(0, 200, -675))
    }

    @Test func theBoxSitsHalfABoxAheadOfTheEye() {
        let grid = PrecipitationGrid(particles: Self.rain, seed: 1)
        #expect(grid.centre(eye: SIMD3(1, 2, 3), forward: SIMD3(0, 2, 0)) == SIMD3(1, 452, 3))
    }

    @Test func aWeatherChangeFadesTheRecordsByTheirBytes() {
        let snow = PrecipitationParticles.fallbackSnow
        let draws = PrecipitationDraw.crossFade(
            from: (Self.rain, 0.5), to: (snow, 0.5), progress: 0.75
        )
        let rain = draws.first { $0.particles == Self.rain }
        let fallen = draws.first { $0.particles == snow }
        #expect(rain == nil, "the old record is gone by its fade-out end")
        #expect(fallen.map { abs($0.density - 0.5 * snow.density) < 1e-4 } == true)
        let early = PrecipitationDraw.crossFade(
            from: (Self.rain, 0.5), to: (snow, 0.5), progress: 0.25
        )
        #expect(early.count == 1)
        #expect(early.first.map { abs($0.density - 0.5 * 2.5) < 0.01 } == true)
        let settled = PrecipitationDraw.crossFade(from: nil, to: (snow, 0.9), progress: 1)
        #expect(settled == [PrecipitationDraw(particles: snow, density: snow.density)])
    }

    @Test func aRecordReadsTheGameDefaults() {
        let particles = PrecipitationParticles(
            source: "odd", kind: .snow, fallSpeed: .nan, size: SIMD2(1, 1), boxSize: 0,
            density: 0
        )
        #expect(particles.boxSize == PrecipitationParticles.defaultBoxSize)
        #expect(particles.density == 1)
        #expect(particles.fallSpeed == 0)
        let fallback = PrecipitationDraw.fallback(for: PrecipitationState(.rainy))
        #expect(fallback.map(\.particles) == [.fallbackRain])
    }

    @Test func aLookKeepsItsGrid() throws {
        let look = try #require(PrecipitationLook(texturePath: "Effects\\a.dds", grid: SIMD2(4, 2)))
        #expect(look.cellRects.count == 8)
        #expect(look.dataPath == "Textures\\Effects\\a.dds")
        #expect(PrecipitationLook(texturePath: "a.dds", grid: SIMD2(0, 99))?.cellRects.count == 1)
        #expect(PrecipitationLook(texturePath: nil, grid: SIMD2(4, 4)) == nil)
    }

    @Test func aReadoutLineNamesTheRecordKindDensityBoxAndTexture() {
        let snow = PrecipitationParticles(
            source: "TestSnow", kind: .snow, fallSpeed: 50, size: SIMD2(4, 4), boxSize: 2048,
            density: 1, look: PrecipitationLook(texturePath: "Effects\\snow.dds", grid: SIMD2(2, 2))
        )
        #expect(PrecipitationDraw(particles: snow, density: 0.5).readoutLine
            == "TestSnow: snow, density 0.50, box 2048, texture Effects\\snow.dds")
        #expect(PrecipitationDraw(particles: Self.rain, density: 2).readoutLine
            == "rain: rain, density 2.00, box 900, texture generated")
    }

    private static func key(_ point: PrecipitationPoint) -> SIMD3<Int32> {
        SIMD3<Int32>(point.position * 100, rounding: .toNearestOrEven)
    }
}
