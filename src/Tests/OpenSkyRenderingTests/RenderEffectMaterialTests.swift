// The effect shader flags reach the GPU flag bits, and particles keep their colour.

import OpenSkyEngineTesting
import OpenSkyFormatsCore
@testable import OpenSkyRenderCore
@testable import OpenSkyRendering
@testable import OpenSkyRenderResources
import OpenSkyShaderTypes
import OpenSkyTagsTesting
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
struct RenderEffectMaterialTests {
    private static func shading() -> EffectShading {
        EffectShading(
            baseColor: SIMD4(repeating: 1), baseColorScale: 1, paletteTexture: nil,
            paletteColor: false, paletteAlpha: false, falloff: nil, vertexColors: false,
            vertexAlpha: false
        )
    }

    private static func bit(_ flag: EffectFlag) -> UInt32 {
        UInt32(flag.rawValue)
    }

    @Test func softLitAndEmittanceShadingSetTheirBits() {
        var shading = Self.shading()
        shading.softFalloffDepth = 32
        shading.lightingInfluence = 0.75
        shading.externalEmittance = true
        let material = RenderEffectMaterial(shading: shading, palette: nil)
        let wanted = Self.bit(.soft) | Self.bit(.lit) | Self.bit(.externalEmittance)
        #expect(material.flags & wanted == wanted)
        #expect(material.softDepth == 32)
        #expect(material.lightingInfluence == 0.75)
    }

    @Test func aZeroSoftDepthOrNoLightingLeavesTheBitsOff() {
        var shading = Self.shading()
        shading.softFalloffDepth = 0
        let flags = RenderEffectMaterial(shading: shading, palette: nil).flags
        #expect(flags & (Self.bit(.soft) | Self.bit(.lit) | Self.bit(.externalEmittance)) == 0)
    }

    @Test func onlyAStripSystemAlwaysTakesItsParticleColourAndAlpha() {
        let plain = RenderEffectMaterial(shading: Self.shading(), palette: nil)
        let colour = Self.bit(.vertexColors) | Self.bit(.vertexAlpha)
        #expect(RenderEffectMaterial.forParticles(plain, isStrip: false).flags & colour == 0)
        #expect(RenderEffectMaterial.forParticles(plain, isStrip: true).flags & colour == colour)
    }

    @Test func aParticleSystemWithVertexColoursKeepsThem() {
        var shading = Self.shading()
        shading.vertexColors = true
        shading.vertexAlpha = true
        let material = RenderEffectMaterial(shading: shading, palette: nil)
        let colour = Self.bit(.vertexColors) | Self.bit(.vertexAlpha)
        #expect(RenderEffectMaterial.forParticles(material, isStrip: false)
            .flags & colour == colour)
    }

    @Test(.enabled(if: OffscreenRendererFixture.device != nil))
    func anAutoplayingModelMovesTheAlphaOfItsEffectShapesOnly() throws {
        func material(effect: EffectShading?) -> Material {
            Material(
                diffuseTexture: nil, normalTexture: nil, uvOffset: .zero, uvScale: .one,
                alpha: 1, glossiness: 0, specularColor: .zero, specularStrength: 0,
                doubleSided: false, alphaBlend: false, alphaTestThreshold: nil, effect: effect
            )
        }
        let device = try #require(OffscreenRendererFixture.device)
        let texture = try OffscreenRendererFixture.solidTexture(device: device)
        let model = try RenderModel(
            device: device,
            model: Model(
                meshes: [], materials: [material(effect: Self.shading()), material(effect: nil)],
                skippedShapeCount: 0
            )
        ) { _, _ in texture }
        func track(_ value: Float) -> MaterialAnimation.Track {
            MaterialAnimation.Track(
                target: .alpha,
                clock: ControllerClock(
                    cycle: .clamp, frequency: 1, phase: 0, startTime: 0, stopTime: 1
                ),
                times: [0], values: [SIMD3(value, 0, 0)]
            )
        }
        let playing = model.playing(AutoplayAlpha(play: track(0.25), loop: track(0.5)))
        #expect(playing.materials[0].scalars(at: 0).effectBaseColor.w == 0.25)
        #expect(playing.materials[0].scalars(at: 3).effectBaseColor.w == 0.5)
        #expect(playing.materials[1].scalars(at: 3).alpha == 1)
        #expect(model.materials[0].scalars(at: 3).effectBaseColor.w == 1)
        var lit = model.materials[1]
        lit.autoplayAlpha = AutoplayAlpha(play: track(0.25), loop: track(0.5))
        #expect(lit.scalars(at: 0).alpha == 0.25)
    }

    /// Every value a sequence can write into an effect shader reaches the draw.
    @Test func runningSequencesDriveTheLookOfAnEffect() {
        let look = RenderEffectMaterial(shading: Self.shading(), palette: nil).driven(by: [
            .emissiveColor: SIMD3(0.1, 0.2, 0.3), .alpha: SIMD3(0.4, 0, 0),
            .emissiveMultiple: SIMD3(2, 0, 0), .falloffStartAngle: SIMD3(0.5, 0, 0),
            .falloffStopAngle: SIMD3(0.6, 0, 0), .falloffStartOpacity: SIMD3(0.7, 0, 0),
            .falloffStopOpacity: SIMD3(0.8, 0, 0), .glossiness: SIMD3(9, 0, 0)
        ])
        #expect(look.baseColor == SIMD4(0.1, 0.2, 0.3, 0.4))
        #expect(look.baseColorScale == 2)
        #expect(look.falloff == SIMD4(0.5, 0.6, 0.7, 0.8))
    }

    /// A copy of a model whose sequence fades the effect shape in.
    @Test(.enabled(if: OffscreenRendererFixture.device != nil))
    func aRunningSequenceDrivesTheMaterialsOfItsModelCopy() throws {
        let device = try #require(OffscreenRendererFixture.device)
        let texture = try OffscreenRendererFixture.solidTexture(device: device)
        var model = Model(
            meshes: [], materials: [Material(
                diffuseTexture: nil, normalTexture: nil, uvOffset: .zero, uvScale: .one,
                alpha: 1, glossiness: 0, specularColor: .zero, specularStrength: 0,
                doubleSided: false, alphaBlend: false, alphaTestThreshold: nil,
                effect: Self.shading()
            )],
            skippedShapeCount: 0
        )
        model.sequenceTracks = [SequenceMaterialTrack(
            sequence: "AutoPlay", slot: 0, track: MaterialAnimation.Track(
                target: .alpha,
                clock: ControllerClock(
                    cycle: .clamp, frequency: 1, phase: 0, startTime: 0, stopTime: 1
                ),
                times: [0, 1], values: [.zero, SIMD3(1, 0, 0)]
            )
        )]
        let copy = try RenderModel(device: device, model: model) { _, _ in texture }
        let effect = try #require(copy.materials[0].effect)
        #expect(effect.flags & UInt32(EffectFlag.noSource.rawValue) != 0)
        #expect(copy.materials[0].scalars(at: 9).effectBaseColor.w == 1)
        copy.sequenceDrive?.play([RunningSequence(name: "AutoPlay", seconds: 0.25)])
        #expect(copy.materials[0].scalars(at: 9).effectBaseColor.w == 0.25)
        copy.sequenceDrive?.reset()
        #expect(copy.materials[0].scalars(at: 9).effectBaseColor.w == 1)
    }

    @Test func onlyAdditiveParticleBlendsAddLight() {
        #expect(ParticleBlendMode.additive.addsLight)
        #expect(ParticleBlendMode.additiveOne.addsLight)
        #expect(!ParticleBlendMode.alpha.addsLight)
        #expect(!ParticleBlendMode.multiply.addsLight)
    }

    @Test func aRegionTakesItsColourOnlyOnceTheWeatherGivesOne() {
        let unknown = SIMD4<Float>(1, 1, 1, 0)
        #expect(EmittanceSource.colour(of: nil, regions: [:]) == unknown)
        let red = EmittanceSource.colour(of: .light(SIMD3(1, 0, 0)), regions: [:])
        #expect(red == SIMD4(1, 0, 0, 1))
        #expect(EmittanceSource.colour(of: .region(7), regions: [:]) == unknown)
        let green = EmittanceSource.colour(of: .region(7), regions: [7: SIMD3(0, 1, 0)])
        #expect(green == SIMD4(0, 1, 0, 1))
    }
}
