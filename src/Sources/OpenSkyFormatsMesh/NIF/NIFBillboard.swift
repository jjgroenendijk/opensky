// How an `NiBillboardNode` turns to the camera, by its nif.xml `BillboardMode`.
// The modes and the axis each one turns: docs/skyrim/formats/nif-sequences.md#billboard-nodes.

import Foundation
public import simd

nonisolated public enum NIFBillboard {
    public static let typeName = "NiBillboardNode"

    /// The camera a billboard turns to.
    public struct Viewer: Equatable, Sendable {
        public let eye: SIMD3<Float>
        /// The view direction. Nil turns the camera-facing modes to the eye instead.
        public let forward: SIMD3<Float>?
        public let up: SIMD3<Float>
        /// The world's +Z in the viewer's space.
        public let vertical: SIMD3<Float>

        public init(
            eye: SIMD3<Float>, forward: SIMD3<Float>?, up: SIMD3<Float>,
            vertical: SIMD3<Float> = [0, 0, 1]
        ) {
            self.eye = eye
            self.forward = forward
            self.up = up
            self.vertical = vertical
        }

        /// The same camera in the space that `placement` maps to the world.
        public func local(to placement: float4x4) -> Self {
            let inverse = placement.inverse
            func direction(_ vector: SIMD3<Float>) -> SIMD3<Float> {
                let moved = inverse * SIMD4(vector, 0)
                return simd_normalize(SIMD3(moved.x, moved.y, moved.z))
            }
            let point = inverse * SIMD4(eye, 1)
            return Self(
                eye: SIMD3(point.x, point.y, point.z), forward: forward.map(direction),
                up: direction(up), vertical: direction(vertical)
            )
        }
    }

    /// The mode is the last 2 bytes of the block, after the `NiNode` fields.
    static func mode(of block: NIFBlock) -> UInt16? {
        guard block.typeName == typeName, block.data.count >= 2 else { return nil }
        let end = block.data.endIndex
        return UInt16(block.data[end - 2]) | UInt16(block.data[end - 1]) << 8
    }

    /// A node's turn to the camera in the viewer's space.
    public struct Turn: Equatable, Sendable {
        public let rotation: simd_quatf
        /// Multiplies the node's scale: -1 mirrors the node, else 1.
        public var scale: Float = 1
    }

    /// How the node faces `viewer`. `rotation` is its authored rotation and `origin` its
    /// position, both in the viewer's space. Nil where the view is degenerate.
    public static func turn(
        mode: UInt16, rotation: simd_quatf, origin: SIMD3<Float>, viewer: Viewer
    ) -> Turn? {
        let toEye = viewer.eye - origin
        // nif.xml stores the mode in the lowest 3 bits; 9 is 1 again.
        guard mode & 0x7 != 5 else { return upright(toEye, vertical: viewer.vertical) }
        return self.rotation(mode: mode & 0x7, rotation: rotation, toEye: toEye, viewer: viewer)
            .map { Turn(rotation: $0) }
    }

    /// Mode 5 drops every rotation, turns about the world's +Z, and mirrors the node: with F
    /// the flat direction to the eye, +Y goes to F and +X to Z x F. A mirror along Y is half
    /// a turn about Y with a scale of -1.
    private static func upright(_ toEye: SIMD3<Float>, vertical: SIMD3<Float>) -> Turn? {
        guard let front = flattened(toEye, across: vertical) else { return nil }
        let side = simd_cross(vertical, front)
        return basis(x: -side, y: -front, z: -vertical).map { Turn(rotation: $0, scale: -1) }
    }

    private static func rotation(
        mode: UInt16, rotation: simd_quatf, toEye: SIMD3<Float>, viewer: Viewer
    ) -> simd_quatf? {
        switch mode {
        case 1:
            // Turns about its own +Y; +Z goes toward the eye.
            let axis = rotation.act([0, 1, 0])
            guard let front = flattened(toEye, across: axis) else { return nil }
            return basis(x: simd_cross(axis, front), y: axis, z: front)
        case 0:
            return minimised(rotation, to: viewer.forward.map { -$0 } ?? toEye, viewer: viewer)
        case 2:
            return facing(viewer.forward.map { -$0 } ?? toEye, up: viewer.up)
        case 3:
            guard simd_length_squared(toEye) >= nearestSquaredDistance else { return nil }
            return minimised(rotation, to: toEye, viewer: viewer)
        default:
            return cameraTurned(to: toEye, viewer: viewer)
        }
    }

    /// Mode 3 does not turn a node nearer to the eye than this squared distance.
    private static let nearestSquaredDistance: Float = 0.001

    /// +Z along `front`, with the node's own +Y still up. A +Y along `front` takes the
    /// opposite of the camera's right and up instead.
    private static func minimised(
        _ rotation: simd_quatf, to front: SIMD3<Float>, viewer: Viewer
    ) -> simd_quatf? {
        facing(front, up: rotation.act([0, 1, 0]))
            ?? cameraTurned(to: front, viewer: viewer)
            .map { ($0 * simd_quatf(angle: .pi, axis: [0, 0, 1])).normalized }
    }

    /// The camera's right and up, after the shortest turn that takes the opposite of the view
    /// direction to `front`.
    private static func cameraTurned(to front: SIMD3<Float>, viewer: Viewer) -> simd_quatf? {
        guard let forward = viewer.forward else { return facing(front, up: viewer.up) }
        guard
            simd_length(front) > 1e-6, let camera = facing(-forward, up: viewer.up)
        else { return nil }
        let back = camera.act([0, 0, 1])
        let front = simd_normalize(front)
        let turn = simd_dot(back, front) < -0.9999
            ? simd_quatf(angle: .pi, axis: camera.act([0, 1, 0]))
            : simd_quatf(from: back, to: front)
        return (turn * camera).normalized
    }

    /// +Z along `front`, +Y as near `up` as the turn allows.
    private static func facing(_ front: SIMD3<Float>, up: SIMD3<Float>) -> simd_quatf? {
        guard simd_length(front) > 1e-6 else { return nil }
        let front = simd_normalize(front)
        guard let top = flattened(up, across: front) else { return nil }
        return basis(x: simd_cross(top, front), y: top, z: front)
    }

    /// `vector` with its part along the unit `axis` removed, made unit length.
    private static func flattened(
        _ vector: SIMD3<Float>,
        across axis: SIMD3<Float>
    ) -> SIMD3<Float>? {
        let flat = vector - simd_dot(vector, axis) * axis
        let length = simd_length(flat)
        return length > 1e-6 ? flat / length : nil
    }

    private static func basis(x: SIMD3<Float>, y: SIMD3<Float>, z: SIMD3<Float>) -> simd_quatf? {
        guard x.x.isFinite, y.x.isFinite, z.x.isFinite else { return nil }
        return simd_quatf(simd_float3x3(x, y, z)).normalized
    }
}
