// Particle playback construction split from MeshLibrary to keep cache code
// compact. Definitions + textures are shared; every REFR gets fresh sim state.

public import OpenSkyFormatsCore
import OpenSkyFormatsMesh
import OpenSkyGameData
public import OpenSkyRenderCore
import OpenSkyRenderResources
public import simd

nonisolated extension MeshLibrary {
    /// Whether the particle systems of the model at `path` are known yet. They are once
    /// any load of the model has decoded it, so an empty `particlePlaybacks` is then final.
    nonisolated public func knowsParticles(path: String) -> Bool {
        guard let pathKey = attempt({ try meshKey(for: path) }) else { return false }
        return particleDefinitions[cacheKey(path: pathKey, terrainLODClipMask: nil)] != nil
    }

    /// How much a beam `length` long stretches the shapes of the model at `path`: the
    /// length over the Y of its `BeamEnd` node, or 1 without that node.
    nonisolated public func beamStretch(path: String, length: Float) -> Float {
        guard
            let key = attempt({ try meshKey(for: path) }), let end = beamEnd(pathKey: key),
            end > 0, length.isFinite, length > 0
        else { return 1 }
        return length / end
    }

    private func beamEnd(pathKey: String) -> Float? {
        if let known = beamEnds[pathKey] {
            return known
        }
        let end = attempt { try fileSystem.contents(forPath: pathKey) }
            .flatMap { data in attempt { try NIFEffectScene(file: NIFFile(data: data)) } }?
            .beamEndY
        beamEnds[pathKey] = .some(end)
        return end
    }

    /// The alpha that the autoplay sequences of the model at `path` key; nil without them.
    public func autoplayAlpha(path: String) throws -> AutoplayAlpha? {
        let data = try fileSystem.contents(forPath: meshKey(for: path))
        return try NIFFile(data: data).autoplayAlpha()
    }

    /// `stretch` is a beam's; it changes the systems, not the placement.
    nonisolated public func particlePlaybacks(
        path: String,
        surface: ModelSurfaceOverride? = nil,
        placementTransform: float4x4,
        formID: UInt32,
        emittance: EmittanceSource? = nil,
        masterGroup: UInt32? = nil,
        stretch: Float = 1
    ) throws -> [ParticlePlayback] {
        let pathKey = try meshKey(for: path)
        let key = cacheKey(path: pathKey, terrainLODClipMask: nil, surface: surface)
        guard let definitions = particleDefinitions[key] else { return [] }
        var playbacks: [ParticlePlayback] = []
        for (index, definition) in definitions.enumerated() {
            let emits = definition.maxParticles > 0 && definition.emitters.contains(where: \.active)
            guard
                emits || definition.lightning?.isKeyed == true,
                let shader = definition.effectShader, let shading = definition.shading
            else { continue }
            let texture = textures.texture(key: shader.sourceTexturePath, usage: .color)
            let seed = (UInt64(formID) << 32) ^ UInt64(index + 1)
            try playbacks.append(ParticlePlayback(
                device: device,
                definition: definition.stretched(by: stretch),
                placementTransform: placementTransform,
                texture: texture,
                effect: RenderEffectMaterial(shading: shading, source: nil) {
                    textures.texture(key: $0, usage: $1)
                },
                emittance: emittance,
                seed: seed,
                sourcePath: pathKey,
                meshModel: particleMeshModel(
                    pathKey: pathKey,
                    definition: definition,
                    index: index
                ),
                // Each system of the shared model is a pool of its own.
                masterGroup: masterGroup.map { $0 << 8 | UInt32(index) }
            ))
        }
        return playbacks
    }

    /// The meshes a mesh particle system draws per particle; nil for a billboard system
    /// or a pool that does not load, which then draws billboards.
    private func particleMeshModel(
        pathKey: String, definition: ParticleSystemDefinition, index: Int
    ) -> RenderModel? {
        guard definition.meshPool >= 0 else { return nil }
        let key = pathKey + "|particle-mesh:\(index)"
        if let known = particleMeshModels[key] {
            return known
        }
        let model = attempt { try fileSystem.contents(forPath: pathKey) }
            .flatMap { element in attempt { try NIFFile(data: element) } }
            .flatMap { element in
                attempt { try element.particleMeshModel(pool: definition.meshPool) }
            }
            .flatMap { element in
                element.meshes.isEmpty ? nil : attempt { try makeRenderModel(element, key: key) }
            }
        particleMeshModels[key] = .some(model)
        return model
    }
}
