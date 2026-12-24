// The bounds of every few triangles of a collision mesh. A body near a large mesh skips
// whole blocks with one test. See docs/opensky/physics/dynamic-narrowphase.md#triangle-blocks.

import simd

nonisolated struct DynamicTriangleBlocks {
    /// Triangles in one block.
    static let blockSize = 16

    /// Held so that the storage, whose address names the mesh in the cache, stays alive.
    private let vertices: [SIMD3<Float>]
    private let indices: [UInt32]
    private let bounds: [(low: SIMD3<Float>, high: SIMD3<Float>)]

    init(vertices: [SIMD3<Float>], indices: [UInt32]) {
        self.vertices = vertices
        self.indices = indices
        let end = indices.count - indices.count % 3
        bounds = stride(from: 0, to: end, by: Self.blockSize * 3).map { start in
            var low = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
            var high = -low
            for index in indices[start ..< min(start + Self.blockSize * 3, end)] {
                // An index past the end makes a triangle the test skips.
                guard Int(index) < vertices.count else { continue }
                low = simd_min(low, vertices[Int(index)])
                high = simd_max(high, vertices[Int(index)])
            }
            return (low, high)
        }
    }

    /// The index ranges of the blocks that touch the box, in mesh order.
    func ranges(from lower: SIMD3<Float>, to upper: SIMD3<Float>) -> [Range<Int>] {
        let end = indices.count - indices.count % 3
        var ranges: [Range<Int>] = []
        for (block, box) in bounds.enumerated()
            where all(box.low .<= upper) && all(box.high .>= lower)
        {
            let start = block * Self.blockSize * 3
            ranges.append(start ..< min(start + Self.blockSize * 3, end))
        }
        return ranges
    }
}

/// The blocks of the meshes that bodies stood near, by the storage of the mesh.
nonisolated struct DynamicTriangleBlockCache {
    /// Past this many meshes the cache starts over, so meshes of a cell that left are freed.
    static let capacity = 512

    /// The addresses of both arrays.
    private struct Key: Hashable {
        let vertices: Int
        let indices: Int
    }

    private var blocks: [Key: DynamicTriangleBlocks] = [:]

    /// Every triangle of a small mesh, or those in blocks that touch the box.
    mutating func ranges(
        vertices: [SIMD3<Float>], indices: [UInt32], lower: SIMD3<Float>, upper: SIMD3<Float>
    ) -> [Range<Int>] {
        let end = indices.count - indices.count % 3
        guard end > DynamicTriangleBlocks.blockSize * 6 else { return [0 ..< end] }
        let key = Key(
            vertices: vertices.withUnsafeBytes { Int(bitPattern: $0.baseAddress) },
            indices: indices.withUnsafeBytes { Int(bitPattern: $0.baseAddress) }
        )
        if let known = blocks[key] {
            return known.ranges(from: lower, to: upper)
        }
        if blocks.count >= Self.capacity {
            blocks.removeAll(keepingCapacity: true)
        }
        let made = DynamicTriangleBlocks(vertices: vertices, indices: indices)
        blocks[key] = made
        return made.ranges(from: lower, to: upper)
    }
}
