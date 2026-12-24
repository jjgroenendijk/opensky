// Snow land seen at a low angle: the rim is a grey added to the stored colour, with the
// subsurface pass and without it (docs/skyrim/world/terrain.md#snow-ground).

import OpenSkyEngineTesting
import OpenSkyFormatsESM
import OpenSkyRenderCore
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
@MainActor
struct SnowSheenRenderTests {
    private static let camera = SceneCamera(
        eye: SIMD3(256, -400, 60), target: LandQuadRender.point,
        sunDirection: SIMD3(0, 0, -1), sunColor: .zero, ambientColor: .zero
    )

    /// The light brings the texture to a stored 1, which the subsurface pass leaves alone. So
    /// both frames show 1 plus the rim times the mask.
    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func theRimIsAGreyOnTopOfTheSubsurfacePass() throws {
        let toEye = simd_normalize(Self.camera.eye - LandQuadRender.point)
        let rim = pow(1 - toEye.z, 5) * 0.3
        #expect(rim > 0.15)
        let expected = (1 + rim * LandQuadRender.texel) * LandQuadRender.outputScale
        for subsurface in [true, false] {
            let colour = try Self.snow(subsurface: subsurface, fogged: true).storedColour()
            for channel in 0 ..< 3 {
                #expect(abs(colour[channel] - expected) < 0.02, "subsurface \(subsurface)")
            }
        }
    }

    /// With neither fog nor ambient occlusion the game's composite adds no rim.
    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func aFrameWithoutTheCompositeHasNoRim() throws {
        for subsurface in [true, false] {
            let colour = try Self.snow(subsurface: subsurface, fogged: false).storedColour()
            #expect(colour.x < LandQuadRender.outputScale + 0.02, "subsurface \(subsurface)")
        }
    }

    /// Snow under an even light of 1 over the texture's value. The fog starts far behind it.
    private static func snow(subsurface: Bool, fogged: Bool) -> LandQuadRender {
        let fog = FogParameters(
            nearColor: .zero, farColor: .zero, nearDistance: 100_000, farDistance: 200_000,
            power: 1, maximum: 1
        )
        return LandQuadRender(
            camera: camera,
            lighting: RenderLighting(
                ambientColor: SIMD3(repeating: 1 / LandQuadRender.texel),
                directionalAmbient: .black, directionalDirection: SIMD3(0, 0, -1),
                directionalColor: .zero, fog: fogged ? fog : nil
            ),
            isSnow: true, runsSubsurface: subsurface
        )
    }
}
