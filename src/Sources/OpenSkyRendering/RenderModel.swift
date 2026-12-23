// One uploaded engine Model, shared by every placement of it.

@preconcurrency @unsafe public import Metal
public import OpenSkyFormatsCore
public import OpenSkyRenderResources

/// One uploaded engine Model: GPU meshes and materials, shared across instances. The mesh
/// library keys these by VFS path.
nonisolated public final class RenderModel: Sendable {
    public let meshes: [RenderMesh]
    public let materials: [RenderMaterial]

    public init(device: any MTLDevice, model: Model, textureProvider: TextureProvider) throws {
        meshes = try model.meshes.map { try RenderMesh(device: device, mesh: $0) }
        materials = model.materials.map {
            RenderMaterial(material: $0, textureProvider: textureProvider)
        }
    }

    init(meshes: [RenderMesh], materials: [Material], textureProvider: TextureProvider) {
        self.meshes = meshes
        self.materials = materials.map {
            RenderMaterial(material: $0, textureProvider: textureProvider)
        }
    }

    init(meshes: [RenderMesh], renderMaterials: [RenderMaterial]) {
        self.meshes = meshes
        materials = renderMaterials
    }

    /// The model with its effect shapes at the alpha of its autoplay sequences.
    public func playing(_ alpha: AutoplayAlpha) -> RenderModel {
        RenderModel(meshes: meshes, renderMaterials: materials.map { material in
            guard material.effect != nil else { return material }
            var playing = material
            playing.autoplayAlpha = alpha
            return playing
        })
    }

    /// The model with its own skinning palettes, for one actor. The geometry and
    /// textures stay shared. A model with no skinned mesh is returned as is.
    public func posableCopy(device: any MTLDevice) -> RenderModel {
        guard meshes.contains(where: \.isSkinned) else { return self }
        return RenderModel(
            meshes: meshes.map { $0.posableCopy(device: device) }, renderMaterials: materials
        )
    }
}
