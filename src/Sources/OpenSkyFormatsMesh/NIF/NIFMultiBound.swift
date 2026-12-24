// Bethesda multi-bound blocks: a `BSMultiBoundNode` names a `BSMultiBound`, whose
// data is a box around the node's subtree. Terrain and object LOD and many
// interiors use them. Layout: docs/skyrim/formats/nif.md#multi-bounds.

public import Foundation
import OpenSkyFormatsCore
public import simd

nonisolated public struct NIFMultiBoundNode: Sendable {
    public let object: NIFObjectPrefix
    public let children: [Int32]
    public let multiBoundRef: Int32
    public let cullingMode: UInt32

    public init(data: Data, header: NIFHeader) throws {
        var reader = BinaryReader(data)
        object = try NIFObjectPrefix(reader: &reader, header: header)
        children = try NIFNode.readRefs(&reader, label: "child")
        _ = try NIFNode.readRefs(&reader, label: "effect")
        multiBoundRef = try Int32(bitPattern: reader.readUInt32())
        // BSCPCullingType is uint in Skyrim's nif.xml enum storage.
        cullingMode = try reader.readUInt32()
    }
}

nonisolated struct NIFMultiBound: Sendable {
    static let typeName = "BSMultiBound"

    let dataRef: Int32

    init(data: Data) throws {
        var reader = BinaryReader(data)
        dataRef = try reader.readNIFRef()
    }
}

/// `BSMultiBoundAABB` or `BSMultiBoundOBB`: a box in the node's space.
nonisolated struct NIFMultiBoundBox: Equatable, Sendable {
    static let alignedType = "BSMultiBoundAABB"
    static let orientedType = "BSMultiBoundOBB"

    let center: SIMD3<Float>
    /// Half the box's size along each of its axes.
    let extent: SIMD3<Float>
    /// The box's axes; identity for an axis-aligned box.
    let rotation: simd_float3x3

    init(reader: inout BinaryReader, oriented: Bool) throws {
        center = try reader.readVector3()
        extent = try reader.readVector3()
        guard extent.x >= 0, extent.y >= 0, extent.z >= 0 else {
            throw NIFError.malformed("multi-bound box carries a negative extent")
        }
        // Row-vector storage, read as rows for the column-vector transpose.
        rotation = oriented
            ? try simd_float3x3(rows: [
                reader.readVector3(),
                reader.readVector3(),
                reader.readVector3()
            ])
            : matrix_identity_float3x3
    }

    /// The half size of the smallest box along the node's axes that holds this one.
    var enclosingHalfSize: SIMD3<Float> {
        simd_abs(rotation.columns.0) * extent.x + simd_abs(rotation.columns.1) * extent.y
            + simd_abs(rotation.columns.2) * extent.z
    }

    /// The eight corners after `transform`.
    func corners(transform: float4x4) -> [SIMD3<Float>] {
        (0 ..< 8).map { index in
            let sign = SIMD3<Float>(
                index & 1 == 0 ? -1 : 1, index & 2 == 0 ? -1 : 1, index & 4 == 0 ? -1 : 1
            )
            let local = center + rotation * (extent * sign)
            let point = transform * SIMD4(local, 1)
            return SIMD3(point.x, point.y, point.z)
        }
    }
}

nonisolated extension NIFFile.Flattener {
    /// The box around the shapes below `block`, a `BSMultiBoundNode` that `node` places in the
    /// model. Nil for any other block and for a node without a readable box.
    func multiBound(of block: NIFBlock, node: float4x4) -> MeshMultiBound? {
        guard
            block.typeName == "BSMultiBoundNode",
            let bound = attempt({
                try NIFMultiBoundNode(data: block.data, header: file.header).multiBoundRef
            }).flatMap(decoded(at:)) as? Int32,
            let box = decoded(at: bound) as? NIFMultiBoundBox
        else { return nil }
        return MeshMultiBound(node: node, center: box.center, halfSize: box.enclosingHalfSize)
    }

    private func decoded(at ref: Int32) -> (any Sendable)? {
        guard ref >= 0, Int(ref) < file.blocks.count else { return nil }
        return attempt { try NIFBlockDecoders.decode(file.blocks[Int(ref)], header: file.header) }
            .flatMap(\.self)
    }
}

nonisolated extension NIFBlockDecoders {
    enum Bounds {
        static let bounds: [String: Decode] = [
            NIFMultiBound.typeName: { reader, _ in try reader.readNIFRef() },
            NIFMultiBoundBox.alignedType: { reader, _ in
                try NIFMultiBoundBox(reader: &reader, oriented: false)
            },
            NIFMultiBoundBox.orientedType: { reader, _ in
                try NIFMultiBoundBox(reader: &reader, oriented: true)
            }
        ]
    }
}
