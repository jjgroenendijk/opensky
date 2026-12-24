// Which opaque groups may draw with a pipeline that never drops a pixel.

import OpenSkyFormatsCore
import OpenSkyRenderCore
@testable import OpenSkyRendering
import OpenSkyShaderTypes
import simd
import Testing

struct SolidSurfaceTests {
    private static let distances = ReferenceFadeDistances(actors: 6, items: 3, objects: 5)

    private static func fade(at x: Float, seconds: Float = 0.05) -> CullFade {
        CullFade(
            distances: distances, viewer: SIMD3(x, 0, 0), seconds: seconds, cameraFactor: 1
        )
    }

    @Test func aMaterialThatCanDropAPixelIsNotSolid() {
        #expect(SolidSurfaceRule.allows(DrawUniforms()))
        var effect = DrawUniforms()
        effect.effectFlags = UInt32(EffectFlag.enabled.rawValue)
        #expect(!SolidSurfaceRule.allows(effect))
        for term in [ShadingTerm.screenDoor, .refraction] {
            var uniforms = DrawUniforms()
            uniforms.materialFlags = UInt32(term.rawValue)
            #expect(!SolidSurfaceRule.allows(uniforms))
        }
        var overlay = DrawUniforms()
        overlay.projectedParameters.w = 3
        #expect(!SolidSurfaceRule.allows(overlay))
        overlay.projectedParameters.w = 2
        #expect(SolidSurfaceRule.allows(overlay))
    }

    @Test func onlyAStaticWithOrdinaryTermsIsPlain() {
        var uniforms = DrawUniforms()
        uniforms.materialFlags = UInt32(
            ShadingTerm.normalMap.rawValue | ShadingTerm.specular.rawValue
        )
        #expect(SolidSurfaceRule.surfaceClass(uniforms) == .plain)
        var actor = uniforms
        actor.layerCategory = UInt32(RenderLayerBit.actors.rawValue)
        #expect(SolidSurfaceRule.surfaceClass(actor) == .solid)
        var projected = uniforms
        projected.projectedParameters.w = 1
        #expect(SolidSurfaceRule.surfaceClass(projected) == .solid)
        for term in [ShadingTerm.softLighting, .environment, .emissive, .sparkle] {
            var special = uniforms
            special.materialFlags |= UInt32(term.rawValue)
            #expect(SolidSurfaceRule.surfaceClass(special) == .solid)
        }
        uniforms.effectFlags = 1
        #expect(SolidSurfaceRule.surfaceClass(uniforms) == .any)
    }

    @Test func aFadingOrCutInstanceIsNotSolid() {
        var instance = InstanceTransform()
        #expect(SolidSurfaceRule.allows(instance))
        instance.grassParameters.w = 0.1
        #expect(!SolidSurfaceRule.allows(instance))
        instance.grassParameters = SIMD4(0.5, 1, 0, 0)
        #expect(!SolidSurfaceRule.allows(instance))
    }

    /// The kernel's own fade is never longer than the bound says.
    @Test func aGroupIsWholeOnlyAfterEachOfItsFadesEnded() throws {
        let bounds = ModelBounds(min: SIMD3(-50, -50, -50), max: SIMD3(50, 50, 50))
        let radius = simd_length(bounds.max - bounds.min) * 0.5
        let band = try #require(Self.distances.band(.object, radius: radius))
        var state = ReferenceFadeState(distance: 1_000_000, band: band)
        var bound = GroupFadeBound()
        var wholeFrames = 0
        for frame in 0 ..< 200 {
            // In, past the far end, and in again.
            let x: Float = frame / 60 == 1 ? 1_000_000 : 10
            bound.advance(Self.fade(at: x), bounds: bounds) { [(.object, radius)] }
            state.advance(distance: x, band: band, seconds: 0.05)
            if bound.isWhole {
                wholeFrames += 1
                #expect(state.dissolve == 0)
            }
        }
        #expect(wholeFrames > 60)
    }

    @Test func aGroupThatNeverFadesIsWholeAtOnce() {
        var bound = GroupFadeBound()
        bound.advance(Self.fade(at: 1_000_000), bounds: nil) { [(.none, 100)] }
        #expect(bound.isWhole)
    }

    /// An instance without bounds hides how near the group is.
    @Test func aFadingGroupWithoutBoundsIsNeverWhole() {
        var bound = GroupFadeBound()
        for _ in 0 ..< 100 {
            bound.advance(Self.fade(at: 0), bounds: nil) { [(.object, 100)] }
        }
        #expect(!bound.isWhole)
    }
}
