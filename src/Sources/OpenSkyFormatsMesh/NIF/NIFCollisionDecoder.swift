// Decodes collision graphs rooted at bhkCollisionObject blocks. MOPP code is
// skipped in favor of its child shape. A malformed root is recorded in
// `failures` and never discards its decoded siblings.
// Reference: NifTools nif.xml. Layout documented in docs/skyrim/formats/nif-collision.md.

import Foundation
import OpenSkyFormatsCore
public import simd

nonisolated extension NIFFile {
    public func collisionModel() -> NIFCollisionModel {
        var decoder = NIFFile.CollisionDecoder(file: self)
        return decoder.decode()
    }
}

nonisolated extension NIFFile {
    public struct CollisionDecoder: Sendable {
        static let maxShapeDepth = 64

        public let file: NIFFile
        public var unsupported: [String: Int] = [:]
        public var failures: [NIFCollisionFailure] = []

        public mutating func decode() -> NIFCollisionModel {
            let scene = sceneTargets()
            var bodies: [NIFCollisionBody] = []
            let roots = file.blocks.enumerated().compactMap { index, block in
                NIFCollisionCarrier(rawValue: block.typeName).map { (index, $0) }
            }
            for (index, carrier) in roots {
                do {
                    let decoded = try decodeCollisionObject(
                        index: index,
                        carrier: carrier,
                        scene: scene
                    )
                    if let body = decoded {
                        bodies.append(body)
                    }
                } catch {
                    failures.append(NIFCollisionFailure(
                        block: index,
                        message: String(describing: error)
                    ))
                }
            }
            var model = NIFCollisionModel(
                bodies: bodies.filter { isKept($0, in: scene) },
                unsupportedReachableBlocks: unsupported,
                decodeFailures: failures
            )
            model.currentPlanes = scene.currentPlanes
            model.hasHavokFlag = file.bsxFlags.contains(.havok)
            model.isComplex = file.bsxFlags.contains(.complex)
            model.firstBody = scene.treeTargets.lazy.compactMap { block in
                bodies.first { $0.targetBlock == block }?.bodyBlock
            }.first
            model.leadingBody = scene.leadingTargets.lazy.compactMap { block in
                bodies.first { $0.targetBlock == block }?.bodyBlock
            }.first
            return model
        }

        /// An arrow loses the bodies of the branches it does not show.
        private func isKept(_ body: NIFCollisionBody, in scene: SceneTargets) -> Bool {
            guard let look = file.ammunition else { return true }
            let isOnRoot = file.roots.contains(body.targetBlock)
            return look.dropsRootBody && isOnRoot
                ? false : scene.transforms[Int(body.targetBlock)] != nil
        }

        private mutating func decodeCollisionObject(
            index: Int,
            carrier: NIFCollisionCarrier,
            scene: SceneTargets
        ) throws -> NIFCollisionBody? {
            var objectReader = BinaryReader(file.blocks[index].data)
            let object = try NIFCollisionObjectBlock(reader: &objectReader)
            let targetRef = object.targetRef
            let objectFlags = object.flags
            guard let (bodyIndex, bodyBlock) = try resolvedBlock(object.bodyRef) else {
                throw NIFError.malformed("collision object \(index) has no rigid body")
            }
            if carrier == .shapePhantom {
                return try phantomBody(object, phantom: (bodyIndex, bodyBlock), scene: scene)
            }
            guard NIFRigidBodyRecord.bodyTypeNames.contains(bodyBlock.typeName) else {
                unsupported[bodyBlock.typeName, default: 0] += 1
                return nil
            }

            let record = try NIFRigidBodyRecord(data: bodyBlock.data)
            let targetTransform = targetRef >= 0
                ? scene.transforms[Int(targetRef)] ?? matrix_identity_float4x4
                : matrix_identity_float4x4
            // Only the "T" subclass applies its serialized translation and
            // rotation; a plain bhkRigidBody stores the same fields and ignores
            // them (nif.xml bhkRigidBodyT).
            let bodyTransform = bodyBlock.typeName == "bhkRigidBodyT"
                ? targetTransform * record.localTransform
                : targetTransform
            let shapes = try decodeShapeGraph(root: record.shapeRef)
            var body = NIFCollisionBody(
                targetBlock: targetRef,
                targetName: targetRef >= 0 ? scene.names[Int(targetRef)] : nil,
                bodyBlock: bodyIndex,
                carrier: carrier,
                collisionObjectFlags: objectFlags,
                worldFilter: record.worldFilter,
                rigidBodyFilter: record.rigidBodyFilter,
                entityResponse: record.entityResponse,
                rigidBodyResponse: record.rigidBodyResponse,
                dynamics: record.dynamics,
                constraints: decodeConstraints(record.constraintRefs),
                bodyFlags: record.bodyFlags,
                transform: bodyTransform,
                shapes: shapes
            )
            body.isMeshTree = try resolvedBlock(record.shapeRef)?.1.typeName
                == "bhkMoppBvTreeShape"
            return body
        }

        /// A shape phantom as a body that is never solid or simulated: both filter
        /// copies are the phantom's one filter, and both responses are `RESPONSE_NONE`.
        private mutating func phantomBody(
            _ object: NIFCollisionObjectBlock,
            phantom: (index: Int, block: NIFBlock),
            scene: SceneTargets
        ) throws -> NIFCollisionBody? {
            guard phantom.block.typeName == NIFShapePhantom.typeName else {
                unsupported[phantom.block.typeName, default: 0] += 1
                return nil
            }
            var reader = BinaryReader(phantom.block.data)
            let record = try NIFShapePhantom(reader: &reader)
            let target = object.targetRef >= 0
                ? scene.transforms[Int(object.targetRef)] ?? matrix_identity_float4x4
                : matrix_identity_float4x4
            return try NIFCollisionBody(
                targetBlock: object.targetRef,
                targetName: object.targetRef >= 0 ? scene.names[Int(object.targetRef)] : nil,
                bodyBlock: phantom.index, carrier: .shapePhantom,
                collisionObjectFlags: object.flags,
                worldFilter: record.filter, rigidBodyFilter: record.filter,
                entityResponse: Self.noResponse, rigidBodyResponse: Self.noResponse,
                dynamics: .phantom, constraints: [], bodyFlags: 0,
                transform: target * record.transform,
                shapes: decodeShapeGraph(root: record.shapeRef)
            )
        }

        /// nif.xml `hkResponseType` `RESPONSE_NONE`.
        static let noResponse: UInt8 = 3

        /// A joint that fails to decode is tallied and dropped; the body and its
        /// sibling joints survive, because a ragdoll missing one limb is more
        /// useful than no ragdoll.
        private mutating func decodeConstraints(_ refs: [Int32]) -> [NIFCollisionConstraint] {
            var constraints: [NIFCollisionConstraint] = []
            for ref in refs {
                guard let (index, block) = attempt({ try resolvedBlock(ref) }) else {
                    failures.append(NIFCollisionFailure(
                        block: Int(ref),
                        message: "constraint ref \(ref) out of range"
                    ))
                    continue
                }
                do {
                    try constraints.append(
                        contentsOf: NIFConstraintDecoder.decodeAll(block: block, index: index)
                    )
                } catch let NIFError.unsupported(message) {
                    // A constraint class this decoder does not read at all, which
                    // is coverage the census should surface. Malformed bytes in a
                    // class it does read are a failure, not missing coverage, so
                    // they fall to the catch below and leave the tally alone.
                    unsupported[block.typeName, default: 0] += 1
                    failures.append(NIFCollisionFailure(block: index, message: message))
                } catch {
                    failures.append(NIFCollisionFailure(
                        block: index,
                        message: String(describing: error)
                    ))
                }
            }
            return constraints
        }

        /// Walks one rigid body's shape graph into a flat list of leaf shapes, in
        /// the pre-order a recursive descent would produce.
        private mutating func decodeShapeGraph(root: Int32) throws -> [NIFCollisionShape] {
            var shapes: [NIFCollisionShape] = []
            var stack = NIFGraphStack(root: root)
            while let visit = stack.next() {
                guard let (index, block) = try resolvedBlock(visit.ref) else { continue }
                guard visit.depth <= Self.maxShapeDepth else {
                    throw NIFError.malformed(
                        "collision shape graph exceeds \(Self.maxShapeDepth)"
                    )
                }
                guard stack.enter(index) else {
                    throw NIFError.malformed("collision shape cycle at block \(index)")
                }
                do {
                    try shapes.append(contentsOf: expandShape(
                        block: block,
                        visit: visit,
                        stack: &stack
                    ))
                } catch let NIFError.unsupported(message) {
                    unsupported[block.typeName, default: 0] += 1
                    failures.append(NIFCollisionFailure(block: index, message: message))
                }
            }
            return shapes
        }

        /// Decodes one shape block: a leaf yields geometry, a container queues its
        /// children on `stack` and yields nothing itself.
        private mutating func expandShape(
            block: NIFBlock,
            visit: NIFGraphStack.Pending,
            stack: inout NIFGraphStack
        ) throws -> [NIFCollisionShape] {
            let childDepth = visit.depth + 1
            switch block.typeName {
            case "bhkMoppBvTreeShape":
                var reader = BinaryReader(block.data)
                let child = try reader.readNIFRef()
                stack.push(children: [child], parent: visit.parent, depth: childDepth)
            case "bhkTransformShape", "bhkConvexTransformShape":
                var reader = BinaryReader(block.data)
                let child = try reader.readNIFRef()
                reader.skip(16) // material, radius, eight padding bytes
                let transform = try reader.readCollisionMatrix()
                stack.push(
                    children: [child],
                    parent: visit.parent * transform,
                    depth: childDepth
                )
            case "bhkListShape":
                let children = try listShapeRefs(block)
                stack.push(children: children, parent: visit.parent, depth: childDepth)
            default:
                return try decodeLeafShape(block: block, parent: visit.parent)
            }
            return []
        }

        private func listShapeRefs(_ block: NIFBlock) throws -> [Int32] {
            var reader = BinaryReader(block.data)
            let count = try Int(reader.readUInt32())
            guard count <= 256, count <= reader.bytesRemaining / 4 else {
                throw NIFError.malformed("bhkListShape count \(count) exceeds block size")
            }
            var refs: [Int32] = []
            refs.reserveCapacity(count)
            for _ in 0 ..< count {
                try refs.append(reader.readNIFRef())
            }
            return refs
        }

        func resolvedBlock(_ ref: Int32) throws -> (Int, NIFBlock)? {
            guard ref >= 0 else { return nil }
            let index = Int(ref)
            guard index < file.blocks.count else {
                throw NIFError.malformed(
                    "collision block ref \(ref) out of range (\(file.blocks.count) blocks)"
                )
            }
            return (index, file.blocks[index])
        }

        /// A root whose walk throws keeps the transforms found before the error.
        private mutating func sceneTargets() -> SceneTargets {
            var visitor = CollisionTargetTransformVisitor(file: file)
            for root in file.roots {
                do {
                    try visitor.walk(from: root)
                } catch {
                    failures.append(NIFCollisionFailure(
                        block: Int(root),
                        message: "scene walk failed: \(error)"
                    ))
                }
            }
            return SceneTargets(
                transforms: visitor.transforms, names: visitor.names,
                currentPlanes: visitor.currentPlanes, leadingTargets: visitor.leadingTargets,
                treeTargets: visitor.treeTargets
            )
        }
    }
}

/// What scene traversal knows about every block a collision object can target:
/// where it is, and what it is called.
nonisolated public struct SceneTargets: Sendable {
    let transforms: [Int: float4x4]
    let names: [Int: String]
    public var currentPlanes: [NIFCurrentPlane] = []
    /// The root node, then its direct children in the order of the file.
    var leadingTargets: [Int32] = []
    /// Every node in the order of the walk down the tree.
    var treeTargets: [Int32] = []
}

nonisolated extension NIFFile {
    private struct CollisionTargetTransformVisitor {
        let file: NIFFile
        var transforms: [Int: float4x4] = [:]
        /// Block index -> node name. The bone name on a character skeleton.
        var names: [Int: String] = [:]
        var currentPlanes: [NIFCurrentPlane] = []
        var leadingTargets: [Int32] = []
        var treeTargets: [Int32] = []
        /// A node named `CurrentPlane` makes its first child the plane shape.
        private var planeChildren: Set<Int> = []

        mutating func walk(from root: Int32) throws {
            var stack = NIFGraphStack(root: root, parent: file.walkParent(ofRoot: root))
            while let visit = stack.next() {
                try step(visit, stack: &stack)
            }
        }

        private mutating func step(
            _ visit: NIFGraphStack.Pending,
            stack: inout NIFGraphStack
        ) throws {
            guard visit.ref >= 0 else { return }
            let index = Int(visit.ref)
            guard index < file.blocks.count, visit.depth <= 64, stack.enter(index) else {
                return
            }
            let parent = visit.parent
            let block = file.blocks[index]
            if let node = try Self.placingNode(block, header: file.header) {
                guard !file.hides(block, named: node.object.name) else { return }
                let world = parent * node.object.localTransform
                if transforms.isEmpty {
                    leadingTargets = [visit.ref] + node.children
                }
                treeTargets.append(visit.ref)
                transforms[index] = world
                names[index] = node.object.name
                if
                    NIFCurrentPlane.isCurrentPlane(node.object.name),
                    let first = node.children.first
                {
                    planeChildren.insert(Int(first))
                }
                stack.push(
                    children: node.children,
                    parent: world,
                    depth: visit.depth + 1
                )
            } else if block.typeName == "BSTriShape" {
                let shape = try NIFTriShape(data: block.data, header: file.header)
                visitShape(shape, index: index, parent: parent)
            } else if block.typeName == "BSSubIndexTriShape" {
                let shape = try NIFSubIndexTriShape(data: block.data, header: file.header).shape
                visitShape(shape, index: index, parent: parent)
            }
        }

        /// A switch node places every child, not only the active one: every body
        /// in the file is decoded, and a trunk bone below a tree's switch node
        /// stands its capsule up.
        private static func placingNode(_ block: NIFBlock, header: NIFHeader) throws -> NIFNode? {
            if NIFNode.traversedTypes.contains(block.typeName) {
                return try NIFNode(data: block.data, header: header)
            }
            guard block.typeName == NIFSwitchNode.typeName else { return nil }
            let switchNode = try NIFSwitchNode(data: block.data, header: header)
            return NIFNode(object: switchNode.object, children: switchNode.children)
        }

        private mutating func visitShape(_ shape: NIFTriShape, index: Int, parent: float4x4) {
            let world = parent * shape.object.localTransform
            transforms[index] = world
            names[index] = shape.object.name
            if NIFCurrentPlane.isCurrentPlane(shape.object.name) || planeChildren.contains(index) {
                currentPlanes.append(NIFCurrentPlane(
                    transform: world, boundRadius: shape.boundingSphereRadius
                ))
            }
        }
    }
}
