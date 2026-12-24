// Skipping whole blocks of a mesh leaves out no triangle that touches the box.

@testable import OpenSkyPhysics
import simd
import Testing

struct DynamicTriangleBlocksTests {
    /// A strip of 100 triangles along X, 10 units each. The last index is out of range.
    private static let vertices: [SIMD3<Float>] = (0 ..< 102).map { (index: Int) -> SIMD3<Float> in
        let y: Float = index.isMultiple(of: 2) ? 0 : 10
        return SIMD3<Float>(Float(index * 10), y, Float(index % 7))
    }

    private static let indices: [UInt32] = (0 ..< 100).flatMap { (index: UInt32) -> [UInt32] in
        [index, index + 1, index == 99 ? 9999 : index + 2]
    }

    private func touching(_ lower: SIMD3<Float>, _ upper: SIMD3<Float>) -> [Int] {
        stride(from: 0, to: Self.indices.count, by: 3).filter { offset in
            let corners = Self.indices[offset ..< offset + 3]
                .compactMap { Int($0) < Self.vertices.count ? Self.vertices[Int($0)] : nil }
            guard corners.count == 3 else { return false }
            let low = corners.reduce(corners[0], simd_min)
            let high = corners.reduce(corners[0], simd_max)
            return all(low .<= upper) && all(high .>= lower)
        }
    }

    @Test func everyTouchingTriangleIsInABlock() {
        var cache = DynamicTriangleBlockCache()
        for step in 0 ..< 60 {
            let lower = SIMD3<Float>(Float(step) * 20 - 60, -5, -5)
            let upper = lower + SIMD3(35, 12, 9)
            let ranges = cache.ranges(
                vertices: Self.vertices, indices: Self.indices, lower: lower, upper: upper
            )
            let covered = ranges.flatMap { Array($0) }
            #expect(covered == covered.sorted())
            #expect(Set(covered).isSuperset(of: touching(lower, upper)))
            #expect(ranges.count <= 3, "a small box is near few blocks")
        }
    }

    @Test func aSmallMeshIsTestedWhole() {
        var cache = DynamicTriangleBlockCache()
        let ranges = cache.ranges(
            vertices: Self.vertices, indices: [0, 1, 2, 3], lower: .zero, upper: .zero
        )
        #expect(ranges == [0 ..< 3])
    }

    /// The cache starts over when it is full, and answers the same.
    @Test func aFullCacheStartsOver() {
        var cache = DynamicTriangleBlockCache()
        for _ in 0 ... DynamicTriangleBlockCache.capacity {
            let copy = Self.vertices.map { $0 + SIMD3(1, 0, 0) }
            let ranges = cache.ranges(
                vertices: copy, indices: Self.indices, lower: SIMD3(0, -5, -5),
                upper: SIMD3(20, 20, 9)
            )
            #expect(ranges == [0 ..< 48])
        }
    }
}
