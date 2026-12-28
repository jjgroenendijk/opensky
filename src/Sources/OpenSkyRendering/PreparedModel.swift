// A model loaded away from the main thread, with its textures, for a library that draws it
// later (docs/opensky/decisions/concurrency.md).

public import Metal
import OpenSkyFormatsCore
import OpenSkyFormatsMesh
public import OpenSkyGameData
import OpenSkyRenderResources
import simd

nonisolated public struct PreparedModel: Sendable {
    let key: String
    let model: RenderModel
    let textures: PreparedTextures
    let textureKeys: Set<String>
    let particles: [ParticleSystemDefinition]
    let skippedShapes: Int
    let bounds: ModelBounds?

    /// Reads, parses, and uploads the model, in a library of its own.
    public init(path: String, fileSystem: any GameFileSource, device: any MTLDevice) throws {
        let library = try MeshLibrary(
            fileSystem: fileSystem, device: device,
            textures: TextureLibrary(fileSystem: fileSystem, device: device)
        )
        model = try library.model(path: path)
        // The playbacks read the textures of the particles.
        _ = try library.particlePlaybacks(
            path: path, placementTransform: matrix_identity_float4x4, formID: 0
        )
        key = try library.cacheKey(path: library.meshKey(for: path), terrainLODClipMask: nil)
        textures = library.textures.preparedTextures
        textureKeys = library.modelTextureKeys[key] ?? []
        particles = library.particleDefinitions[key] ?? []
        skippedShapes = library.skippedShapes[key] ?? 0
        bounds = library.modelBounds[key]
    }
}

nonisolated extension MeshLibrary {
    /// Whether the plain model at `path` is loaded.
    public func isLoaded(path: String) -> Bool {
        attempt { try meshKey(for: path) }.map(isLoaded(pathKey:)) ?? false
    }

    /// Takes over a model prepared elsewhere, so the next load of its path finds it.
    public func adopt(_ prepared: PreparedModel) {
        guard cache[prepared.key] == nil else { return }
        textures.adopt(prepared.textures)
        cache[prepared.key] = prepared.model
        modelTextureKeys[prepared.key] = prepared.textureKeys
        particleDefinitions[prepared.key] = prepared.particles
        skippedShapes[prepared.key] = prepared.skippedShapes
        modelBounds[prepared.key] = prepared.bounds
    }
}
