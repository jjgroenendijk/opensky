// The volumetric light's apply step and blur, and how it and the indirect light find their
// history, run alone on hand-made textures
// (docs/skyrim/rendering/image-space-chain.md#volumetric-light). Needs Metal 4.

import OpenSkyEngineTesting
@testable import OpenSkyRendering
import OpenSkyShaderTypes
import OpenSkyTagsTesting
import simd
import Testing

@Suite(
    .tags(.gpu), .unlessPlanSkips(.gpu), .enabled(if: OffscreenRendererFixture.hasMetal4Device)
)
@MainActor
struct VolumetricLightKernelTests {
    private let bench: OcclusionBench

    init() throws {
        bench = try OcclusionBench()
    }

    private static func uniforms(holdsHistory: Bool = false) -> PostEffectUniforms {
        var uniforms = PostEffectUniforms()
        uniforms.inverseViewProjection = matrix_identity_float4x4
        uniforms.volumetricLight = SIMD4(2, holdsHistory ? 1 : 0, 40, 0.6)
        uniforms.volumetricPhase = SIMD4(1, 15, 0, 0)
        return uniforms
    }

    /// Intensity 2 times the sum 1 over 4 slices, and the noise values 0, 32, and 48 of 255.
    @Test func theValueIsTheMeanSliceWithTheFixedNoise() throws {
        let light = try bench.applyLight(sum: 1, uniforms: Self.uniforms())
        for (column, row, noise) in [(0, 0, 0), (1, 0, 32), (0, 1, 48), (8, 8, 0)] {
            let expected = 0.5 + Float(noise) / 255 / 32 - 1 / 128
            #expect(abs(light[column, row] - expected) < 1e-4)
        }
    }

    @Test func aStillSkyTakesThreeQuartersOfItsHistory() throws {
        let light = try bench.applyLight(
            sum: 1, uniforms: Self.uniforms(holdsHistory: true), history: { _, _ in 0.1 }
        )
        let current: Float = 0.5 - 1 / 128
        #expect(abs(light[0, 0] - (current * 0.25 + 0.1 * 0.75)) < 1e-3)
    }

    /// A thing that moved 4 pixels right under a still camera takes what lay where it was.
    @Test func aMovingThingTakesTheLightFromWhereItWas() throws {
        let light = try bench.applyLight(
            sum: 0, uniforms: Self.uniforms(holdsHistory: true), motion: -4 / 16,
            history: { column, _ in column == 4 ? 1 : 0 }
        )
        #expect(light[8, 8] > 0.7)
        #expect(light[4, 8] < 0.01)
    }

    /// The weight is 0.3 times three channels that differ by 0.5, so 0.585.
    @Test func aMovingThingTakesItsIndirectLightFromWhereItWas() throws {
        var uniforms = Self.uniforms()
        uniforms.indirectLight = SIMD4(250, 50, 2.5, 1)
        let light = try bench.indirectLight(
            uniforms: uniforms, motion: -4 / 16,
            history: { column, _ in column == 4 ? 0.5 : 0 }
        )
        #expect(abs(light[8, 8] - 0.285) < 0.02)
        #expect(light[4, 8] < 1e-4)
    }

    @Test func theBlurSpreadsTwelvePixelsOnAFlatSlope() throws {
        let dot: (Int, Int) -> Float = { column, _ in column == 32 ? 1 : 0 }
        let slope: (Int, Int) -> Float = { column, _ in 0.1 + Float(column) * 0.001 }
        let blurred = try bench.blurLight(value: dot, nearShare: slope)
        for (offset, weight) in [(0, Float(0.222338)), (6, 0.210431), (12, 0.1784), (3, 0)] {
            #expect(abs(blurred[32 + offset, 8] - weight) < 1e-4)
            #expect(abs(blurred[32 - offset, 8] - weight) < 1e-4)
        }
    }

    @Test func anEdgeInTheDepthKeepsThePixel() throws {
        let step: (Int, Int) -> Float = { column, _ in column < 32 ? 0.2 : 0.8 }
        let edge: (Int, Int) -> Float = { column, _ in column < 32 ? 0.1 : 0.2 }
        let blurred = try bench.blurLight(value: step, nearShare: edge)
        #expect(abs(blurred[31, 8] - 0.2) < 1e-4)
        #expect(abs(blurred[32, 8] - 0.8) < 1e-4)
    }
}
