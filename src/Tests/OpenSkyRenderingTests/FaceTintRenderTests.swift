// A face or skin box looks like a plain box whose diffuse map already holds the result of
// the game's blend (docs/skyrim/rendering/surface-shading.md#faces-skin-and-hair).

import OpenSkyEngineTesting
@testable import OpenSkyFormatsCore
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
@MainActor
struct FaceTintRenderTests {
    struct Example: CustomTestStringConvertible, Sendable {
        let diffuse: Float
        let tint: Float
        let detail: Float
        /// The documented results, as (red and blue, green).
        let face: SIMD2<Float>
        let skin: SIMD2<Float>

        var testDescription: String {
            "d \(diffuse), t \(tint), m \(detail)"
        }
    }

    nonisolated static let examples = [
        Example(
            diffuse: 0.5, tint: 0.5, detail: 0.25,
            face: SIMD2(0.5059, 0.4980), skin: SIMD2(0.5059, 0.4980)
        ),
        Example(
            diffuse: 0.3, tint: 0.2, detail: 0.25,
            face: SIMD2(0.1760, 0.1733), skin: SIMD2(0.1760, 0.1733)
        ),
        Example(
            diffuse: 0.7, tint: 0.8, detail: 0.3,
            face: SIMD2(1, 0.9873), skin: SIMD2(0.8357, 0.8228)
        )
    ]

    private static func plain(_ value: SIMD2<Float>) throws -> SIMD3<Int> {
        try SurfaceProbe.pixel(
            SurfaceProbe.material(), maps: ["diffuse": SIMD3(value.x, value.y, value.x)]
        )
    }

    /// The maps hold bytes, so an input is off by up to 0.002, which the detail factor doubles.
    private static func expectAlike(_ shown: SIMD3<Int>, _ value: SIMD2<Float>) throws {
        let expected = try plain(value)
        #expect(SurfaceProbe.difference(shown, expected) <= 3, "\(shown), expected \(expected)")
    }

    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device), arguments: examples)
    func aFaceTakesItsTintAndDetail(example: Example) throws {
        var shading = SurfaceShading()
        shading.terms = [.faceDetail]
        shading.detailTexture = "detail"
        let shown = try SurfaceProbe.pixel(
            SurfaceProbe.material(shading: shading, tintTexture: "tint", isFaceGen: true),
            maps: [
                "diffuse": SIMD3(repeating: example.diffuse),
                "tint": SIMD3(repeating: example.tint), "detail": SIMD3(repeating: example.detail)
            ]
        )
        try Self.expectAlike(shown, example.face)
    }

    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device), arguments: examples)
    func skinTakesTheSkinColour(example: Example) throws {
        var shading = SurfaceShading()
        shading.tintColor = SIMD3(repeating: example.tint)
        let shown = try SurfaceProbe.pixel(
            SurfaceProbe.material(shading: shading, tintsSkin: true),
            maps: ["diffuse": SIMD3(repeating: example.diffuse)]
        )
        try Self.expectAlike(shown, example.skin)
    }

    /// Without its maps a face uses a tint of 128 and a detail of 64, which change little.
    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func aFaceWithoutMapsKeepsItsDiffuse() throws {
        let shown = try SurfaceProbe.pixel(
            SurfaceProbe.material(isFaceGen: true), maps: ["diffuse": SIMD3(repeating: 0.5)]
        )
        try Self.expectAlike(shown, SIMD2(0.5088, 0.5010))
    }
}
