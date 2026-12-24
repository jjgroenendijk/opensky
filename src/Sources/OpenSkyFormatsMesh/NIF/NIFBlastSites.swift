// Where a destruction stage sets its explosions off in the model of its object: the
// `BSBlastNode` blocks, or the model's bounding sphere when it has none. See
// docs/skyrim/scripting/papyrus-destruction.md#blast-nodes.

import Foundation
public import OpenSkyFormatsCore
public import simd

nonisolated public struct NIFBlastSites: Sendable {
    /// One `BSBlastNode`, with the first and the last model damage stage it is active at.
    nonisolated public struct Node: Sendable {
        public let minimumStage: Int
        public let maximumStage: Int
        /// The node's place in the model.
        public let transform: float4x4
    }

    /// Hidden nodes and every child of a switch count.
    public internal(set) var nodes: [Node] = []
    /// Nil for a model without a shape.
    public internal(set) var bound: BoundingSphere?
}

nonisolated extension NIFFile {
    public func blastSites() throws -> NIFBlastSites {
        var walk = BlastSiteWalk(file: self)
        var bound: BoundingSphere?
        for root in roots {
            bound = try BlastSiteWalk.merge(
                bound, walk.visit(root, parent: walkParent(ofRoot: root), depth: 0)
            )
        }
        walk.sites.bound = bound
        return walk.sites
    }
}

/// A node's sphere holds the spheres of all its children, so the walk goes down to the shapes
/// first (docs/skyrim/rendering/actor-culling.md#bounding-spheres).
nonisolated private struct BlastSiteWalk {
    static let maximumDepth = 64

    let file: NIFFile
    var sites = NIFBlastSites()
    private var visited: Set<Int32> = []

    init(file: NIFFile) {
        self.file = file
    }

    /// The bounding sphere of the subtree, in the model's space.
    mutating func visit(_ index: Int32, parent: float4x4, depth: Int) throws -> BoundingSphere? {
        guard
            index >= 0, Int(index) < file.blocks.count, depth <= Self.maximumDepth,
            visited.insert(index).inserted
        else { return nil }
        let block = file.blocks[Int(index)]
        let isNode = NIFNode.traversedTypes.contains(block.typeName)
            || block.typeName == NIFSwitchNode.typeName
        guard isNode else {
            return try file.triShape(of: block).map { shape in
                BoundingSphere(
                    center: shape.boundingSphereCenter, radius: shape.boundingSphereRadius
                ).transformed(by: parent * shape.object.localTransform)
            }
        }
        let node = try NIFNode(data: block.data, header: file.header)
        let world = parent * node.object.localTransform
        if block.typeName == NIFRangeNode.blastType {
            var reader = BinaryReader(block.data)
            let range = try NIFRangeNode(reader: &reader, header: file.header)
            sites.nodes.append(NIFBlastSites.Node(
                minimumStage: Int(range.min), maximumStage: Int(range.max), transform: world
            ))
        }
        var bound: BoundingSphere?
        for child in node.children {
            bound = try Self.merge(bound, visit(child, parent: world, depth: depth + 1))
        }
        return bound
    }

    /// A sphere with radius 0 is left out.
    static func merge(_ bound: BoundingSphere?, _ next: BoundingSphere?) -> BoundingSphere? {
        guard let next, next.radius > 0 else { return bound }
        return bound?.merged(with: next) ?? next
    }
}
