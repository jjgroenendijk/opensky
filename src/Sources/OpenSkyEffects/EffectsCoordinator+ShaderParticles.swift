// Effect shader particles: born on the target's bones, or at the point an effect plays at,
// then handed to the renderer (docs/skyrim/formats/effect-shaders.md#how-the-game-emits-particles).

import Metal
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyRendering
import OpenSkyRenderResources
import simd

extension EffectsCoordinator {
    struct ShaderParticleUpload {
        unowned let owner: EffectsCoordinator

        func step(_ seconds: Float, renderer: Renderer) {
            let world = owner.world
            owner.visualEffects.advanceParticles(seconds) { anchor in
                Self.sampler(for: anchor, world: world)
            }
            let draws = owner.visualEffects.particleDraws { anchor in
                EffectsCoordinator.locate(anchor, world: world).map {
                    SIMD3($0.columns.3.x, $0.columns.3.y, $0.columns.3.z)
                }
            }
            renderer.setShaderParticles(draws, textures: textures(for: draws))
        }

        /// Bone segments for an actor; the anchor's own point, leaving along its up, for
        /// anything else.
        static func sampler(
            for anchor: EffectAnchor, world: (any EffectsWorld)?
        ) -> ((inout SplitMix64) -> ParticleEmissionPoint?)? {
            if case let .actor(key) = anchor {
                guard let segments = world?.effectBoneSegments(of: key) else { return nil }
                return { segments.sample(&$0) }
            }
            guard let place = EffectsCoordinator.locate(anchor, world: world) else { return nil }
            let point = ParticleEmissionPoint(
                position: SIMD3(place.columns.3.x, place.columns.3.y, place.columns.3.z),
                normal: SIMD3(place.columns.2.x, place.columns.2.y, place.columns.2.z)
            )
            return { _ in point }
        }

        func textures(for draws: [EffectShaderParticleDraw]) -> [String: any MTLTexture] {
            var textures: [String: any MTLTexture] = [:]
            guard let library = owner.meshes?.textures else { return textures }
            for path in draws.flatMap({ [$0.look.texture, $0.look.paletteTexture] })
                .compactMap(\.self) where textures[path] == nil
            {
                textures[path] = library.texture(
                    key: NIFShaderTextureSet.vfsKey(for: path), usage: .color
                )
            }
            return textures
        }
    }
}
