// Picks a birth point on a mesh emitter's shapes by its nif.xml `EmitFrom` mode. Rules:
// docs/skyrim/rendering/particle-motion.md#start-place. The game sets no place for the modes
// `vertices`, `edgeCenter`, and `edgeSurface`; they use what their name says here.

public import OpenSkyFormatsMesh
import simd

nonisolated public struct MeshEmitterSampler: Sendable {
    public struct Point: Equatable, Sendable {
        public let position: SIMD3<Float>
        /// Nil when the shape stores no normals and the face has no area.
        public let normal: SIMD3<Float>?
        /// The shape the point lies on; nil when the emitter has none.
        public var part: MeshEmitterSource.Part?
    }

    public let source: MeshEmitterSource

    public init(source: MeshEmitterSource) {
        self.source = source
    }

    /// `unit` returns a value in 0 ..< 1 for each random choice.
    public func sample(_ unit: () -> Float) -> Point {
        guard !source.parts.isEmpty else { return Point(position: .zero, normal: nil) }
        let part = source.parts[pick(source.parts.count, unit)]
        var point = sample(part, unit)
        point.part = part
        return point
    }

    private func sample(_ part: MeshEmitterSource.Part, _ unit: () -> Float) -> Point {
        guard !part.triangles.isEmpty, source.emitFrom != .vertices else {
            let index = pick(part.positions.count, unit)
            return Point(
                position: part.positions[index],
                normal: part.normals.indices.contains(index) ? part.normals[index] : nil
            )
        }
        let triangle = part.triangles[pick(part.triangles.count, unit)]
        let corners = [Int(triangle.x), Int(triangle.y), Int(triangle.z)]
        let points = corners.map { part.positions[$0] }
        let position: SIMD3<Float> = switch source.emitFrom {
        case .vertices, .faceCenter:
            (points[0] + points[1] + points[2]) / 3
        case .faceSurface:
            // The game's own fault: only the edge between the last two corners.
            points[1] + (points[2] - points[1]) * (unit() * unit().squareRoot())
        case .edgeCenter:
            edgePoint(points, along: 0.5, unit)
        case .edgeSurface:
            edgePoint(points, along: unit(), unit)
        }
        return Point(position: position, normal: normal(of: corners, in: part))
    }

    private func edgePoint(
        _ points: [SIMD3<Float>], along: Float, _ unit: () -> Float
    ) -> SIMD3<Float> {
        let edge = pick(3, unit)
        return points[edge] + (points[(edge + 1) % 3] - points[edge]) * along
    }

    /// The mean of the three stored normals, or the way the triangle faces.
    private func normal(of corners: [Int], in part: MeshEmitterSource.Part) -> SIMD3<Float>? {
        let sum: SIMD3<Float>
        if part.normals.count == part.positions.count {
            sum = part.normals[corners[0]] + part.normals[corners[1]] + part.normals[corners[2]]
        } else {
            let points = corners.map { part.positions[$0] }
            sum = simd_cross(points[1] - points[0], points[2] - points[0])
        }
        let length = simd_length(sum)
        return length > 1e-6 ? sum / length : nil
    }

    private func pick(_ count: Int, _ unit: () -> Float) -> Int {
        min(Int(unit() * Float(count)), count - 1)
    }
}
