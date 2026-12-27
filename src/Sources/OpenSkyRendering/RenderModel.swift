// One uploaded engine Model, shared by every placement of it.

@preconcurrency @unsafe public import Metal
public import OpenSkyFormatsCore
public import OpenSkyRenderResources

/// One uploaded engine Model: GPU meshes and materials, shared across instances. The mesh
/// library keys these by VFS path.
nonisolated public final class RenderModel: Sendable {
    public let meshes: [RenderMesh]
    public let materials: [RenderMaterial]
    /// What the model's sequences write into its materials; nil when they key no shader value.
    public let sequenceDrive: SequenceMaterialDrive?

    public init(device: any MTLDevice, model: Model, textureProvider: TextureProvider) throws {
        meshes = try model.meshes.map { try RenderMesh(device: device, mesh: $0) }
        let drive = SequenceMaterialDrive(tracks: model.sequenceTracks)
        sequenceDrive = drive
        materials = model.materials.enumerated().map { slot, material in
            RenderMaterial(
                material: material, drive: drive.map { ($0, slot) },
                textureProvider: textureProvider
            )
        }
    }

    init(meshes: [RenderMesh], materials: [Material], textureProvider: TextureProvider) {
        self.meshes = meshes
        sequenceDrive = nil
        self.materials = materials.map {
            RenderMaterial(material: $0, textureProvider: textureProvider)
        }
    }

    init(
        meshes: [RenderMesh], renderMaterials: [RenderMaterial],
        sequenceDrive: SequenceMaterialDrive? = nil
    ) {
        self.meshes = meshes
        self.sequenceDrive = sequenceDrive
        materials = renderMaterials
    }

    /// The model with its effect shapes at the alpha of its autoplay sequences.
    public func playing(_ alpha: AutoplayAlpha) -> RenderModel {
        RenderModel(meshes: meshes, renderMaterials: materials.map { material in
            guard material.effect != nil else { return material }
            var playing = material
            playing.autoplayAlpha = alpha
            return playing
        }, sequenceDrive: sequenceDrive)
    }

    /// The model with its own skinning palettes, for one actor. The geometry and
    /// textures stay shared. A model with no skinned mesh is returned as is.
    public func posableCopy(device: any MTLDevice) -> RenderModel {
        guard meshes.contains(where: \.isSkinned) else { return self }
        return RenderModel(
            meshes: meshes.map { $0.posableCopy(device: device) }, renderMaterials: materials,
            sequenceDrive: sequenceDrive
        )
    }
}
