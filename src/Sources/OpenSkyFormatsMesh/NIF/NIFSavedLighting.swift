// The lighting shader property of a `MATO` `DNAM` stream: a NIF that holds one saved
// property and no shape (docs/skyrim/formats/environment-shading.md#mato).

public import Foundation
public import OpenSkyFormatsCore

/// The look of an overlay material.
nonisolated public struct NIFSavedLighting: Equatable, Sendable {
    /// The property's textures, colours, values, and shader type, as a shape would draw them.
    /// Its diffuse is nil when the property has no texture set or an empty first slot.
    public let material: Material

    /// The last lighting shader property of `streams`; alpha and effect shader properties do
    /// not count. Nil without one.
    public static func last(in streams: [Data]) throws -> Self? {
        for stream in streams.reversed() {
            let file = try NIFFile(data: stream)
            if let block = file.blocks.last(where: { $0.typeName == "BSLightingShaderProperty" }) {
                return try Self(block, in: file)
            }
        }
        return nil
    }

    private init(_ block: NIFBlock, in file: NIFFile) throws {
        let property = try NIFLightingShaderProperty(data: block.data, header: file.header)
        let index = Int(property.textureSetRef)
        var textures: NIFShaderTextureSet?
        if
            file.blocks.indices.contains(index),
            file.blocks[index].typeName == "BSShaderTextureSet"
        {
            textures = try NIFShaderTextureSet(
                data: file.blocks[index].data, header: file.header
            )
        }
        material = NIFFile.Flattener.NodeDraws.material(property, textures: textures)
    }
}
