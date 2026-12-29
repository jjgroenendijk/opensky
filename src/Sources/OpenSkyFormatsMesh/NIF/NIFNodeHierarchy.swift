// Resolves NiNode local transforms into one bind-pose hierarchy. Skinned
// shapes reference bone blocks by index; this map supplies each bone's
// current transform relative to the skeleton root parent.
//
// Reference: NifTools nif.xml (NiNode children + NiAVObject transform).
//   https://github.com/niftools/nifxml/blob/develop/nif.xml

import Foundation
public import simd

nonisolated public struct NIFNodeHierarchy: Sendable {
    public let worldTransforms: [Int: float4x4]
    public let names: [Int: String]
    /// Each node block's parent node block, where the walk first met it.
    public var parents: [Int: Int] = [:]
    /// Each node block's child blocks, in file order.
    var children: [Int: [Int]] = [:]

    /// The node of a light's model that holds the light.
    public static let lightNodeName = "AttachLight"

    /// The transform of the first node named `name`, in any case.
    public func transform(ofNode name: String) -> float4x4? {
        node(named: name).flatMap { worldTransforms[$0] }
    }

    /// The first node named `name` and the nodes above it, lowercased, the nearest first.
    public func chain(toNode name: String) -> [String] {
        var chain: [String] = []
        var next = node(named: name)
        while let index = next {
            if let name = names[index] {
                chain.append(name.lowercased())
            }
            next = parents[index]
        }
        return chain
    }

    private func node(named name: String) -> Int? {
        names.filter { $0.value.caseInsensitiveCompare(name) == .orderedSame }.keys.min()
    }
}

nonisolated extension NIFFile {
    /// The bind-pose world transform and name of every node block.
    public func nodeHierarchy(keepingRoot: Bool = false) throws -> NIFNodeHierarchy {
        var builder = HierarchyBuilder(file: self, keepingRoot: keepingRoot)
        for root in roots {
            try builder.walk(from: root)
        }
        var hierarchy = NIFNodeHierarchy(
            worldTransforms: builder.worldTransforms, names: builder.names
        )
        hierarchy.parents = builder.parents
        hierarchy.children = builder.children
        return hierarchy
    }

    /// The bone tree of a skeleton NIF.
    public func skeleton() throws -> NIFSkeleton {
        try NIFSkeleton(hierarchy: nodeHierarchy())
    }

    private struct HierarchyBuilder {
        /// Plausibility limit on how deeply a real skeleton nests. Depth costs
        /// heap rather than call frames, so this stays a policy choice instead
        /// of standing in for the thread's stack budget.
        static let maxDepth = 64

        let file: NIFFile
        let keepingRoot: Bool
        var worldTransforms: [Int: float4x4] = [:]
        var names: [Int: String] = [:]
        var parents: [Int: Int] = [:]
        var children: [Int: [Int]] = [:]

        mutating func walk(from root: Int32) throws {
            var stack = NIFGraphStack(
                root: root, parent: file.walkParent(ofRoot: root, keepingRoot: keepingRoot)
            )
            while let visit = stack.next() {
                guard visit.ref >= 0 else { continue }
                let index = Int(visit.ref)
                guard index < file.blocks.count else {
                    throw NIFError.malformed(
                        "block ref \(visit.ref) out of range (\(file.blocks.count) blocks)"
                    )
                }
                guard visit.depth <= Self.maxDepth else {
                    throw NIFError.malformed("scene graph deeper than \(Self.maxDepth)")
                }
                let block = file.blocks[index]
                guard
                    NIFNode.traversedTypes.contains(block.typeName)
                    || block.typeName == NIFSwitchNode.typeName else { continue }
                guard stack.enter(index) else {
                    throw NIFError.malformed("node hierarchy cycle at block \(index)")
                }

                // A shared node has no unique parent-space bind transform. Keep
                // first occurrence; scene flatten may still draw shared subtrees.
                guard worldTransforms[index] == nil else { continue }
                let node = try Self.decodeNode(block, header: file.header)
                let world = visit.parent * node.object.localTransform
                worldTransforms[index] = world
                if let name = node.object.name {
                    names[index] = name
                }
                children[index] = node.children.filter { $0 >= 0 }.map { Int($0) }
                for child in node.children where child >= 0 && parents[Int(child)] == nil {
                    parents[Int(child)] = index
                }
                stack.push(
                    children: node.children,
                    parent: world,
                    depth: visit.depth + 1
                )
            }
        }

        private static func decodeNode(
            _ block: NIFBlock,
            header: NIFHeader
        ) throws -> NIFNode {
            if block.typeName == NIFSwitchNode.typeName {
                let switchNode = try NIFSwitchNode(data: block.data, header: header)
                return NIFNode(object: switchNode.object, children: switchNode.children)
            }
            if block.typeName == "BSMultiBoundNode" {
                let multi = try NIFMultiBoundNode(data: block.data, header: header)
                return NIFNode(object: multi.object, children: multi.children)
            }
            return try NIFNode(data: block.data, header: header)
        }
    }
}

/// Bind-pose bone tree decoded from a skeleton NIF. Skin instances refer to
/// dummy nodes in their own file; names connect those refs to full skeleton
/// world transforms, including translations omitted by vanilla body dummies.
nonisolated public struct NIFSkeleton: Sendable {
    public let boneTransforms: [String: float4x4]

    /// Direct construction, for tests and for a caller that already has a bone
    /// table (the rigid-attachment bind lookup).
    init(boneTransforms: [String: float4x4]) {
        self.boneTransforms = boneTransforms
    }

    init(hierarchy: NIFNodeHierarchy) {
        var transforms: [String: float4x4] = [:]
        for (index, name) in hierarchy.names where transforms[name] == nil {
            if let transform = hierarchy.worldTransforms[index] {
                transforms[name] = transform
            }
        }
        boneTransforms = transforms
    }

    /// `name`'s bind transform, falling back to a case-insensitive match because
    /// the Havok rig and the NIF disagree on case for attachment nodes, such as
    /// `Weapon` and `WEAPON` (docs/skyrim/actors/actor-resolution.md).
    public func transform(forBoneNamed name: String) -> float4x4? {
        if let exact = boneTransforms[name] {
            return exact
        }
        let folded = name.lowercased()
        return boneTransforms.first { $0.key.lowercased() == folded }?.value
    }
}
