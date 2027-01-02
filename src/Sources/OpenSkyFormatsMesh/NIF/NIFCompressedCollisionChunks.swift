// Quantized bhkCMSChunk reconstruction split from container-array decode.
// Reference + conversion: docs/skyrim/formats/nif-collision.md.

import Foundation
import OpenSkyFormatsCore
import simd

nonisolated extension NIFCompressedCollisionMesh {
    static func readChunks(
        reader: inout BinaryReader,
        transforms: [ChunkTransform],
        scale: SIMD3<Float>,
        materials: [UInt32]
    ) throws -> [Soup] {
        let count = try Int(reader.readUInt32())
        guard count <= reader.bytesRemaining / 40 else {
            throw NIFError.malformed("compressed chunk count \(count) exceeds block size")
        }
        var chunks: [Chunk] = []
        chunks.reserveCapacity(count)
        for _ in 0 ..< count {
            try chunks.append(readChunk(reader: &reader, materials: materials))
        }
        return try chunks.map { chunk in
            try soup(
                of: geometrySource(of: chunk, in: chunks),
                placedBy: resolvedTransform(index: chunk.transformIndex, in: transforms),
                scale: scale
            )
        }
    }

    /// One chunk as the file stores it.
    private struct Chunk {
        let translation: SIMD3<Float>
        let material: UInt32?
        let reference: UInt16
        let transformIndex: UInt16
        let vertices: [SIMD3<Float>]
        let indices: [UInt16]
        let strips: [Int]
        let welding: [UInt16]
    }

    /// The chunk whose arrays `chunk` draws. A reference in that one is not followed.
    private static func geometrySource(of chunk: Chunk, in chunks: [Chunk]) throws -> Chunk {
        guard chunk.reference != .max else { return chunk }
        guard chunks.indices.contains(Int(chunk.reference)) else {
            throw NIFError.malformed("compressed chunk reference \(chunk.reference) out of range")
        }
        return chunks[Int(chunk.reference)]
    }

    private static func soup(
        of chunk: Chunk, placedBy transform: ChunkTransform?, scale: SIMD3<Float>
    ) throws -> Soup {
        let vertices = chunk.vertices.map { local in
            var point = local + chunk.translation
            if let transform {
                point = transform.apply(to: point)
            }
            return point * scale * NIFCollisionModel.havokToEngineScale
        }
        let triangles = try triangles(of: chunk)
        return Soup(
            vertices: vertices, indices: triangles.indices, material: chunk.material,
            welding: triangles.welding
        )
    }

    private static func readChunk(
        reader: inout BinaryReader, materials: [UInt32]
    ) throws -> Chunk {
        let translation = try reader.readVector4().xyz
        let material = try material(at: Int(reader.readUInt32()), in: materials)
        let reference = try reader.readUInt16()
        let transformIndex = try reader.readUInt16()
        let vertexCount = try readVertexCount(reader: &reader)
        return try Chunk(
            translation: translation, material: material, reference: reference,
            transformIndex: transformIndex,
            vertices: readVertices(reader: &reader, count: vertexCount),
            indices: readUInt16Array(reader: &reader, label: "compressed indices"),
            strips: readUInt16Array(reader: &reader, label: "compressed strips").map(Int.init),
            welding: readUInt16Array(reader: &reader, label: "compressed welding info")
        )
    }

    private static func readVertexCount(reader: inout BinaryReader) throws -> Int {
        let componentCount = try Int(reader.readUInt32())
        guard componentCount % 3 == 0, componentCount <= reader.bytesRemaining / 2 else {
            throw NIFError.malformed(
                "compressed vertex component count \(componentCount) is invalid"
            )
        }
        return componentCount / 3
    }

    private static func resolvedTransform(
        index: UInt16,
        in transforms: [ChunkTransform]
    ) throws -> ChunkTransform? {
        guard index != .max else { return nil }
        guard Int(index) < transforms.count else {
            throw NIFError.malformed("compressed transform index \(index) out of range")
        }
        return transforms[Int(index)]
    }

    /// The chunk-local points, before the chunk's translation and transform.
    private static func readVertices(
        reader: inout BinaryReader,
        count: Int
    ) throws -> [SIMD3<Float>] {
        var vertices: [SIMD3<Float>] = []
        vertices.reserveCapacity(count)
        for _ in 0 ..< count {
            try vertices.append(SIMD3<Float>(
                Float(reader.readUInt16()),
                Float(reader.readUInt16()),
                Float(reader.readUInt16())
            ) / 1000)
        }
        return vertices
    }

    private static func readUInt16Array(
        reader: inout BinaryReader,
        label: String
    ) throws -> [UInt16] {
        let count = try checkedCount(reader: &reader, stride: 2, label: label)
        var values: [UInt16] = []
        values.reserveCapacity(count)
        for _ in 0 ..< count {
            try values.append(reader.readUInt16())
        }
        return values
    }

    /// A triangle's welding value sits at the place of its first index.
    private static func triangles(
        of chunk: Chunk
    ) throws -> (indices: [UInt32], welding: [NIFTriangleWelding]) {
        let source = chunk.indices
        let stripIndexCount = chunk.strips.reduce(0, +)
        guard
            stripIndexCount <= source.count,
            (source.count - stripIndexCount) % 3 == 0
        else {
            throw NIFError.malformed("compressed strip lengths do not partition indices")
        }
        var output: [UInt32] = []
        var welding: [NIFTriangleWelding] = []
        func append(_ triangle: [UInt16], at place: Int, isOdd: Bool) throws {
            try appendValidated(triangle, vertexCount: chunk.vertices.count, into: &output)
            guard chunk.welding.indices.contains(place) else {
                welding.append(.none)
                return
            }
            let value = chunk.welding[place]
            welding.append(
                isOdd ? NIFTriangleWelding(oddStrip: value) : NIFTriangleWelding(rawValue: value)
            )
        }
        var cursor = 0
        for length in chunk.strips {
            guard length >= 3 else {
                throw NIFError.malformed("compressed strip length \(length) is below 3")
            }
            for place in cursor ..< cursor + length - 2 {
                let isOdd = !(place - cursor).isMultiple(of: 2)
                let rest = isOdd
                    ? [source[place + 2], source[place + 1]]
                    : [source[place + 1], source[place + 2]]
                try append([source[place]] + rest, at: place, isOdd: isOdd)
            }
            cursor += length
        }
        while cursor < source.count {
            try append(Array(source[cursor ..< cursor + 3]), at: cursor, isOdd: false)
            cursor += 3
        }
        return (output, welding)
    }

    static func appendValidated(
        _ triangle: [UInt16],
        vertexCount: Int,
        into output: inout [UInt32]
    ) throws {
        guard triangle.count == 3, triangle.allSatisfy({ Int($0) < vertexCount }) else {
            throw NIFError.malformed("collision triangle index exceeds \(vertexCount) vertices")
        }
        output.append(contentsOf: triangle.map(UInt32.init))
    }
}
