// A placed mesh whose node controllers play on their own clock, such as a forge's
// bellows or a moth on a path, or whose billboard nodes turn to the camera. Each moved
// node is a root bone at its model-frame transform, as a sequence door's leaf is.
// See docs/skyrim/animation/object-animation.md#node-controllers.

import Foundation
import OpenSkyActorPresentation
import OpenSkyBehavior
public import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
public import OpenSkyFormatsMesh
public import OpenSkyRenderCore
public import OpenSkyRendering
public import OpenSkyRenderResources
public import OpenSkyWorldInterface
public import simd

nonisolated public struct NodeControllerRig: Sendable {
    public let animation: NIFNodeAnimation
    /// One root bone per moved node, at its rest transform in the model frame.
    public let skeleton: HKASkeleton
    /// The node each bone poses, in bone order.
    public let boneNodes: [Int]
    /// The mesh's controller sequences, which a behaviour graph's sequence generators play.
    public let sequences: [NIFSequence]
    /// The nodes of a graph mesh that a controller outside every sequence moves. The graph's
    /// own pose of such a node wins over the controller.
    public let freeControllerNodes: Set<Int>
    /// The node a placed light of this mesh hangs on; nil when nothing moves that node.
    public let lightNode: MovingLightNode?

    /// Nil for a mesh without an active controller or a billboard on a named node.
    /// `lagOnly` is for a mesh whose behaviour graph plays its sequences: it keeps the lag
    /// bones, the billboards, and the controllers on nodes that no sequence moves, and also
    /// poses the nodes the sequences move.
    /// A full rig also keeps the mesh's named sequences other than "Idle", which a script
    /// plays with `PlayGamebryoAnimation`; they never make a rig on their own.
    public init?(file: NIFFile, lagOnly: Bool = false) throws {
        let animation = try NIFNodeAnimationDecoder.animation(of: file)
        guard !lagOnly else {
            try self.init(animation: animation, lagOnly: true, sequences: file.sequences())
            return
        }
        guard let bare = Self(animation: animation) else { return nil }
        let named = attempt { try file.sequences() }?.filter {
            $0.name.caseInsensitiveCompare(Self.idleSequence) != .orderedSame
        } ?? []
        self = named.isEmpty ? bare : Self(animation: animation, sequences: named) ?? bare
    }

    /// The sequence a mesh plays at rest; `PlayGamebryoAnimation` never stops it.
    public static let idleSequence = "Idle"

    public init?(
        animation full: NIFNodeAnimation, lagOnly: Bool = false, sequences: [NIFSequence] = []
    ) {
        let sequenceNodes = Self.sequenceNodes(sequences, in: full)
        let animation = lagOnly ? NIFNodeAnimation(
            nodes: full.nodes,
            controllers: full.controllers.filter {
                $0.isLagBone || !sequenceNodes.contains($0.node)
            },
            boneLOD: full.boneLOD
        ) : full
        freeControllerNodes = lagOnly ? Set(
            animation.playingControllers.filter { !$0.isLagBone }.map(\.node)
        ) : []
        var names = Set<String>()
        var boneNodes: [Int] = []
        let moved = animation.playingControllers.map(\.node) + animation.billboardNodes
            + sequenceNodes
        for node in moved {
            guard
                let name = animation.nodes[node].name?.lowercased(),
                names.insert(name).inserted
            else { continue }
            boneNodes.append(node)
        }
        guard !boneNodes.isEmpty else { return nil }
        self.animation = animation
        self.boneNodes = boneNodes
        self.sequences = sequences
        lightNode = MovingLightNode(animation: animation, moved: Set(moved))
        let rest = NIFNodeAnimator(animation: animation)
        skeleton = HKASkeleton(
            name: nil,
            bones: boneNodes.map {
                HKABone(name: animation.nodes[$0].name ?? "", lockTranslation: false)
            },
            parentIndices: boneNodes.map { _ in -1 },
            referencePose: boneNodes
                .map { HKABonePose(transform: rest.modelTransform(of: $0).matrix) }
        )
    }

    /// True when the rig moves only billboards that the static vertex shader can turn
    /// instead, so the mesh needs no posed copy: no controller or sequence plays, no
    /// billboard sits below another, and no particle system, given by the names of its
    /// ancestor nodes, sits below one.
    public func movesOnlyShaderBillboards(particleAncestors: [[String]]) -> Bool {
        let billboards = Set(animation.billboardNodes)
        guard
            animation.playingControllers.isEmpty, sequences.isEmpty,
            boneNodes.allSatisfy(billboards.contains)
        else { return false }
        let nested = billboards.contains { node in
            var parent = animation.nodes[node].parent
            var steps = 0
            while let current = parent, steps < 64 {
                if billboards.contains(current) {
                    return true
                }
                parent = animation.nodes[current].parent
                steps += 1
            }
            return false
        }
        let names = Set(billboards.compactMap { animation.nodes[$0].name?.lowercased() })
        return !nested && particleAncestors.allSatisfy { names.isDisjoint(with: $0) }
    }

    func sequence(named name: String) -> NIFSequence? {
        sequences.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    private static func sequenceNodes(
        _ sequences: [NIFSequence], in animation: NIFNodeAnimation
    ) -> [Int] {
        sequences.flatMap(\.tracks).compactMap { track in
            guard case let .node(name) = track.target, case .transform = track.channel
            else { return nil }
            return animation.nodes.firstIndex {
                $0.name?.caseInsensitiveCompare(name) == .orderedSame
            }
        }
    }

    /// Each bone's model-frame pose from the animator's current node transforms.
    public func bonePoses(_ animator: NIFNodeAnimator) -> [HKABonePose] {
        boneNodes.map { HKABonePose(transform: animator.modelTransform(of: $0).matrix) }
    }
}

/// One mesh with node controllers that a cell drew, posed through its buffer.
nonisolated public struct CellNodeAnimation: Sendable {
    public let reference: UInt32
    public let rig: NodeControllerRig
    public let pose: SkinnedPoseBuffer
    /// Where the cell placed the mesh; lag bones trail it and bone LOD measures from it.
    public let placement: float4x4
    /// The mesh's particle systems; an emitter on a moved node moves with it.
    public var particles: [MountedParticles] = []
    /// What the mesh's sequences write into its materials.
    public var materials: SequenceMaterialDrive?
    /// Tells the reference's light where its node is; nil when nothing moves the node.
    public let lightMount: LightMount?

    public init(
        reference: UInt32,
        rig: NodeControllerRig,
        pose: SkinnedPoseBuffer,
        placement: float4x4
    ) {
        self.reference = reference
        self.rig = rig
        self.pose = pose
        self.placement = placement
        lightMount = rig.lightNode == nil ? nil : LightMount()
    }
}
