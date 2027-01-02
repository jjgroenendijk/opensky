// A towed cart's wheels, front bar, and shafts as a rig of its own mesh nodes, so the drawn parts
// follow the simulated ones. See docs/opensky/world/vehicles.md.

import OpenSkyBehavior
public import OpenSkyFormatsAnimation
public import OpenSkyFormatsMesh
import OpenSkyPhysics
public import OpenSkyWorldInterface
public import simd

nonisolated public struct VehicleWheelRig: Sendable {
    /// One root bone per wheel node, then the front bar and the shafts, at their model-frame
    /// transforms.
    public let skeleton: HKASkeleton
    /// The same transforms as matrices.
    private let rest: [float4x4]

    /// Nil for a model without wheel nodes.
    public init?(file: NIFFile) throws {
        let wheels = try Self.nodes(in: file, prefix: CartRigDefinition.wheelPrefix)
            .filter { $0.transform.columns.3.z > 1 }
        guard !wheels.isEmpty else { return nil }
        let front = try [CartRigDefinition.frontBarName, CartShafts.nodeName]
            .compactMap { try Self.nodes(in: file, prefix: $0).first }
        self.init(wheels + front)
    }

    /// The named nodes of an object with joints, lowercased. Nil when it has none of them.
    public init?(file: NIFFile, nodes wanted: Set<String>) throws {
        let nodes = try Self.nodes(in: file, prefix: "")
            .filter { wanted.contains($0.name.lowercased()) }
        guard !nodes.isEmpty else { return nil }
        self.init(nodes)
    }

    private init(_ nodes: [(name: String, transform: float4x4)]) {
        rest = nodes.map(\.transform)
        skeleton = HKASkeleton(
            name: nil,
            bones: nodes.map { HKABone(name: $0.name, lockTranslation: false) },
            parentIndices: nodes.map { _ in -1 },
            referencePose: nodes.map { HKABonePose(transform: $0.transform) }
        )
    }

    /// The parts after each one in `moves`, by lowercased node name, moved in the model frame.
    public func pose(_ moves: [String: float4x4]) -> [HKABonePose] {
        skeleton.bones.indices.map { index in
            moves[skeleton.bones[index].name.lowercased()]
                .map { HKABonePose(transform: $0 * rest[index]) }
                ?? skeleton.referencePose[index]
        }
    }

    /// Each node whose name starts with `prefix`, such as the prisoner carriage's
    /// `WheelBackLeft`, with its model-frame transform, in file order.
    private static func nodes(
        in file: NIFFile, prefix: String
    ) throws -> [(name: String, transform: float4x4)] {
        let hierarchy = try file.nodeHierarchy()
        return hierarchy.names.sorted { $0.key < $1.key }.compactMap { index, name in
            guard
                name.lowercased().hasPrefix(prefix),
                let transform = hierarchy.worldTransforms[index]
            else { return nil }
            return (name, transform)
        }
    }
}

/// One cart a cell drew with turning wheels, posed through its buffer.
nonisolated public struct CellAnimatedVehicle: Sendable {
    public let reference: UInt32
    public let rig: VehicleWheelRig
    public let pose: SkinnedPoseBuffer

    public init(reference: UInt32, rig: VehicleWheelRig, pose: SkinnedPoseBuffer) {
        self.reference = reference
        self.rig = rig
        self.pose = pose
    }
}
