// The files a cell's models will load, worked out from records before any mesh is
// read: the model, its MODT textures, its addon nodes' models and textures, and its
// MODS texture sets (docs/skyrim/formats/records.md#model-texture-hashes).

public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData

nonisolated public struct CellWarmupPlan: Equatable, Sendable {
    /// VFS keys under `meshes\`, each once, in the order the game queues them.
    public private(set) var meshes: [String] = []
    /// VFS keys under `textures\`, each once.
    public private(set) var textures: [String] = []

    private var seen = Set<String>()

    public var fileCount: Int {
        meshes.count + textures.count
    }

    public init() {}

    /// - Parameters:
    ///   - addOns: `ADDN` models by `DATA` index, without the always-loaded nodes.
    ///   - archivePath: the archive file a resource ID names, or nil.
    public init(
        models: [ModelData],
        textureSets: [UInt32: TextureSet],
        addOns: [UInt32: ModelData],
        archivePath: (ArchiveResourceID) -> String?
    ) {
        for model in models {
            let list = model.textureList
            addTextures(list.textures, archivePath: archivePath)
            for index in list.addonIndexes {
                guard let addOn = addOns[index] else { continue }
                addTextures(addOn.textureList.textures, archivePath: archivePath)
                addTextureSets(addOn.alternateTextures, textureSets: textureSets)
                addMesh(addOn.path)
            }
            addTextureSets(model.alternateTextures, textureSets: textureSets)
            addMesh(model.path)
        }
    }

    private mutating func addTextures(
        _ ids: [ArchiveResourceID], archivePath: (ArchiveResourceID) -> String?
    ) {
        for id in ids {
            if let path = archivePath(id), seen.insert(path).inserted {
                textures.append(path)
            }
        }
    }

    private mutating func addTextureSets(
        _ alternates: [ModelData.AlternateTexture], textureSets: [UInt32: TextureSet]
    ) {
        for alternate in alternates {
            for raw in textureSets[alternate.textureSet.rawValue]?.paths ?? [] {
                guard
                    let raw, let key = NIFShaderTextureSet.vfsKey(for: raw),
                    let path = attempt({ try VirtualFileSystem.normalize(key) }),
                    seen.insert(path).inserted
                else { continue }
                textures.append(path)
            }
        }
    }

    private mutating func addMesh(_ path: String) {
        guard
            let key = attempt({ try VirtualFileSystem.meshPath(path) }),
            seen.insert(key).inserted
        else { return }
        meshes.append(key)
    }
}
