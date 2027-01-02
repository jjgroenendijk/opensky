// bhkCompressedMeshShapeData to triangle soups. MOPP is only an acceleration
// structure; geometry comes from big triangles and quantized chunks (vertex =
// translation + ushort / 1000, then the chunk transform). Strip winding
// alternates. Sources: docs/skyrim/formats/nif-collision.md.

import Foundation
import OpenSkyFormatsCore
public import simd

nonisolated enum NIFCompressedCollisionMesh: Sendable {
    struct Soup: Sendable {
        let vertices: [SIMD3<Float>]
        let indices: [UInt32]
        /// `SkyrimHavokMaterial` from the chunk-material table. Nil when the
        /// table is empty or the index is past it; the geometry is kept,
        /// because a surface without a material still stops the player.
        let material: UInt32?
        /// One value for each triangle of `indices`.
        var welding: [NIFTriangleWelding] = []

        init(
            vertices: [SIMD3<Float>], indices: [UInt32], material: UInt32? = nil,
            welding: [NIFTriangleWelding] = []
        ) {
            self.vertices = vertices
            self.indices = indices
            self.material = material
            self.welding = welding
        }
    }

    /// The big triangles of one material.
    private struct BigTriangles {
        let material: UInt32?
        var indices: [UInt32]
        var welding: [NIFTriangleWelding]
    }

    struct ChunkTransform: Sendable {
        let translation: SIMD3<Float>
        let rotation: simd_quatf

        func apply(to point: SIMD3<Float>) -> SIMD3<Float> {
            rotation.act(point) + translation
        }
    }

    static func decode(data: Data, shapeScale: SIMD3<Float>) throws -> [Soup] {
        var reader = BinaryReader(data)
        let weldingType = try readHeader(reader: &reader)
        try skipIntegerArray(reader: &reader, label: "32-bit materials")
        try skipIntegerArray(reader: &reader, label: "16-bit materials")
        try skipIntegerArray(reader: &reader, label: "8-bit materials")
        let materials = try readChunkMaterials(reader: &reader)
        _ = try reader.readUInt32() // named material count; array is not serialized
        let transforms = try readTransforms(reader: &reader)
        let bigVertices = try readBigVertices(reader: &reader, scale: shapeScale)
        let bigTriangles = try readBigTriangles(
            reader: &reader,
            vertexCount: bigVertices.count,
            materials: materials
        )
        let chunks = try readChunks(
            reader: &reader,
            transforms: transforms,
            scale: shapeScale,
            materials: materials
        )
        _ = try reader.readUInt32() // unused Num Convex Piece A

        var soups = bigTriangles.map {
            Soup(
                vertices: bigVertices, indices: $0.indices, material: $0.material,
                welding: $0.welding
            )
        }
        soups.append(contentsOf: chunks)
        guard weldingType == oneSidedWelding else {
            return soups.map {
                Soup(vertices: $0.vertices, indices: $0.indices, material: $0.material)
            }
        }
        return soups
    }

    /// The one welding type in the files of the game: one-sided, the front anticlockwise.
    private static let oneSidedWelding: UInt8 = 0

    /// - Returns: the welding type.
    private static func readHeader(reader: inout BinaryReader) throws -> UInt8 {
        _ = try reader.readUInt32() // bits per index
        _ = try reader.readUInt32() // bits per winding index
        _ = try reader.readUInt32() // winding mask
        _ = try reader.readUInt32() // index mask
        _ = try reader.readFloat32() // quantization error
        _ = try reader.readVector4() // AABB min
        _ = try reader.readVector4() // AABB max
        let weldingType = try reader.readUInt8()
        _ = try reader.readUInt8() // material type
        return weldingType
    }

    private static func skipIntegerArray(
        reader: inout BinaryReader,
        label: String
    ) throws {
        let count = try checkedCount(
            reader: &reader,
            stride: 4,
            label: label
        )
        reader.skip(count * 4)
    }

    /// The block's `Chunk Materials` table: one `SkyrimHavokMaterial` plus the
    /// `HavokFilter` beside it, per entry. Chunks and big triangles both name
    /// their surface by indexing into this.
    private static func readChunkMaterials(
        reader: inout BinaryReader
    ) throws -> [UInt32] {
        let count = try checkedCount(
            reader: &reader,
            stride: 8,
            label: "chunk materials"
        )
        var materials: [UInt32] = []
        materials.reserveCapacity(count)
        for _ in 0 ..< count {
            try materials.append(reader.readUInt32())
            reader.skip(4) // HavokFilter: layer/flags/group, not a material
        }
        return materials
    }

    private static func readTransforms(
        reader: inout BinaryReader
    ) throws -> [ChunkTransform] {
        let count = try checkedCount(
            reader: &reader,
            stride: 32,
            label: "chunk transforms"
        )
        var transforms: [ChunkTransform] = []
        transforms.reserveCapacity(count)
        for _ in 0 ..< count {
            let translation = try reader.readVector4().xyz
            let value = try reader.readVector4()
            let length = simd_length(value)
            guard length.isFinite, length > .ulpOfOne else {
                throw NIFError.malformed("zero or non-finite compressed-mesh quaternion")
            }
            transforms.append(ChunkTransform(
                translation: translation,
                rotation: simd_quatf(vector: value / length)
            ))
        }
        return transforms
    }

    private static func readBigVertices(
        reader: inout BinaryReader,
        scale: SIMD3<Float>
    ) throws -> [SIMD3<Float>] {
        let count = try checkedCount(reader: &reader, stride: 16, label: "big vertices")
        let unitScale = NIFCollisionModel.havokToEngineScale
        var vertices: [SIMD3<Float>] = []
        vertices.reserveCapacity(count)
        for _ in 0 ..< count {
            try vertices.append(reader.readVector4().xyz * scale * unitScale)
        }
        return vertices
    }

    /// Big triangles grouped by the material each names, in first-appearance
    /// order. A chunk carries one material for all of its geometry, but the
    /// big-triangle array is per triangle, so grouping is what keeps one
    /// material per emitted soup without a per-triangle table downstream.
    private static func readBigTriangles(
        reader: inout BinaryReader,
        vertexCount: Int,
        materials: [UInt32]
    ) throws -> [BigTriangles] {
        let count = try checkedCount(reader: &reader, stride: 12, label: "big triangles")
        var groups: [BigTriangles] = []
        var groupIndexes: [Int: Int] = [:]
        for _ in 0 ..< count {
            let triangle = try [
                reader.readUInt16(),
                reader.readUInt16(),
                reader.readUInt16()
            ]
            let materialIndex = try Int(reader.readUInt32())
            let welding = try NIFTriangleWelding(rawValue: reader.readUInt16())
            var indices: [UInt32] = []
            try appendValidated(triangle, vertexCount: vertexCount, into: &indices)
            if let existing = groupIndexes[materialIndex] {
                groups[existing].indices.append(contentsOf: indices)
                groups[existing].welding.append(welding)
            } else {
                groupIndexes[materialIndex] = groups.count
                groups.append(BigTriangles(
                    material: material(at: materialIndex, in: materials), indices: indices,
                    welding: [welding]
                ))
            }
        }
        return groups
    }

    /// One entry of the chunk-material table, or nil when the index is out of
    /// range. nif.xml types a big triangle's material as a bare `uint` without
    /// saying it is a table index; every vanilla value observed is in range for
    /// the table, and the alternative reading — a raw `SkyrimHavokMaterial` —
    /// would have to be a value no material hashes to.
    static func material(at index: Int, in materials: [UInt32]) -> UInt32? {
        materials.indices.contains(index) ? materials[index] : nil
    }

    static func checkedCount(
        reader: inout BinaryReader,
        stride: Int,
        label: String
    ) throws -> Int {
        let count = try Int(reader.readUInt32())
        guard count <= reader.bytesRemaining / stride else {
            throw NIFError.malformed("\(label) count \(count) exceeds block size")
        }
        return count
    }
}
