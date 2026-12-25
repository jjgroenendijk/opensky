// Collects particle systems from a parsed NIF, walking the graph like
// NIFModel. Unknown modifier types become `.unsupported`; malformed bytes
// throw `NIFError`. See docs/skyrim/formats/nif-particles.md.

import Foundation
import OpenSkyFormatsCore
public import simd

nonisolated extension NIFFile {
    /// Same depth cap as NIFModel: vanilla nests a handful of levels; deeper
    /// is malformed or hostile.
    static let maxParticleGraphDepth = 64

    private static let particleSystemTypes: Set = [
        "NiParticleSystem", "BSStripParticleSystem", NIFMeshParticleData.systemTypeName
    ]

    /// Flattens the block tree into the particle systems it contains, each in
    /// model space. Non-particle leaves are skipped; a malformed system throws.
    public func particleSystems(keepingRoot: Bool = false) throws -> [ParticleSystemDefinition] {
        var walker = ParticleWalker(file: self, keepingRoot: keepingRoot)
        for root in roots {
            try walker.walk(from: root)
        }
        let parents = nodeParents()
        let followsTarget = AttachTechnique.resolve(attachTechniqueEntries)
            .contains { $0.isNamed(AttachTechnique.particleArrayOnHand) }
        return try walker.found.map { found in
            var system = try walker.decodeSystem(block: found.block, parent: found.parent)
            system.emitters = system.emitters.map {
                withArraySources(
                    $0,
                    system: system.worldTransform,
                    placed: walker.parents,
                    followsTarget: followsTarget
                )
            }
            system.ancestorNodes = nodeNames(above: found.index, parents: parents)
            system.meshPool = meshPool(of: found.block)
            system.isStrip = found.block.typeName == "BSStripParticleSystem"
            return system
        } + lightningSystems()
    }

    /// The mesh pool node of a mesh particle system, or -1.
    private func meshPool(of block: NIFBlock) -> Int32 {
        guard
            block.typeName == NIFMeshParticleData.systemTypeName,
            let system = attempt({ try NIFParticleSystem(data: block.data, header: header) }),
            system.dataRef >= 0, Int(system.dataRef) < blocks.count,
            blocks[Int(system.dataRef)].typeName == NIFMeshParticleData.typeName
        else { return -1 }
        var reader = BinaryReader(blocks[Int(system.dataRef)].data)
        return attempt { try NIFMeshParticleData(reader: &reader, header: header) }?
            .particleMeshesRef ?? -1
    }

    /// The names of the node blocks above `block`, lowercased, nearest first. The step
    /// limit stops a cyclic file.
    func nodeNames(above block: Int, parents: [Int: Int]) -> [String] {
        var names: [String] = []
        var current = parents[block]
        var steps = 0
        while let index = current, steps < Self.maxParticleGraphDepth {
            var reader = BinaryReader(blocks[index].data)
            if let name = attempt({ try NIFObjectPrefix(reader: &reader, header: header).name }) {
                names.append(name.lowercased())
            }
            current = parents[index]
            steps += 1
        }
        return names
    }

    fileprivate struct ParticleWalker {
        let file: NIFFile
        let keepingRoot: Bool
        /// Systems in walk order. They decode after the walk, because a mesh
        /// emitter needs the transform of a shape found later.
        var found: [FoundSystem] = []
        /// The parent transform of every block the walk reached.
        var parents: [Int: float4x4] = [:]
        lazy var visibility = NIFParticleVisibilityFilter(file: file)

        mutating func walk(from root: Int32) throws {
            var stack = NIFGraphStack(
                root: root, parent: file.walkParent(ofRoot: root, keepingRoot: keepingRoot)
            )
            while let visit = stack.next() {
                guard visit.ref >= 0 else { continue } // -1 = null ref
                let index = Int(visit.ref)
                guard index < file.blocks.count else {
                    throw NIFError.malformed(
                        "block ref \(visit.ref) out of range (\(file.blocks.count) blocks)"
                    )
                }
                guard visit.depth <= NIFFile.maxParticleGraphDepth else {
                    throw NIFError.malformed(
                        "scene graph deeper than \(NIFFile.maxParticleGraphDepth)"
                    )
                }
                guard stack.enter(index) else {
                    throw NIFError.malformed("scene graph cycle at block \(index)")
                }

                let block = file.blocks[index]
                parents[index] = parents[index] ?? visit.parent
                if
                    NIFNode.traversedTypes.contains(block.typeName)
                    || block.typeName == NIFSwitchNode.typeName
                {
                    // A switch node shows its active child only, as the mesh walk does.
                    let node = block.typeName == NIFSwitchNode.typeName
                        ? try NIFSwitchNode(data: block.data, header: file.header).activeNode
                        : try NIFNode(data: block.data, header: file.header)
                    guard
                        !visibility.drops(node.object), !file.hidesFlame(node.object.name)
                    else { continue }
                    let world = visit.parent * node.object.localTransform
                    stack.push(
                        children: node.children,
                        parent: world,
                        depth: visit.depth + 1
                    )
                } else if NIFFile.particleSystemTypes.contains(block.typeName) {
                    var reader = BinaryReader(block.data)
                    let object = try NIFObjectPrefix(reader: &reader, header: file.header)
                    guard !visibility.drops(object) else { continue }
                    found.append(FoundSystem(index: index, block: block, parent: visit.parent))
                }
                // Any other type is a leaf we do not collect (geometry, shader
                // properties, controllers…): subtree ends.
            }
        }

        func decodeSystem(
            block: NIFBlock,
            parent: float4x4
        ) throws -> ParticleSystemDefinition {
            let system = try NIFParticleSystem(data: block.data, header: file.header)
            let systemTransform = parent * system.object.localTransform
            let data = try decodeData(ref: system.dataRef)
            var emitters: [ParticleEmitter] = []
            var modifiers: [ParticleModifier] = []
            for ref in system.modifierRefs {
                guard ref >= 0 else { continue } // -1 = empty chain slot
                let modBlock = try self.block(at: Int(ref))
                if NIFParticleModifierDecoder.isEmitter(modBlock.typeName) {
                    let emitter = try NIFParticleModifierDecoder.emitter(
                        typeName: modBlock.typeName,
                        data: modBlock.data,
                        header: file.header
                    )
                    try emitters.append(withMeshGeometry(emitter, systemTransform: systemTransform))
                } else if
                    let placed = try placedModifier(
                        modBlock,
                        systemTransform: systemTransform
                    )
                {
                    modifiers.append(placed)
                } else {
                    try modifiers.append(NIFParticleModifierDecoder.modifier(
                        typeName: modBlock.typeName,
                        data: modBlock.data,
                        header: file.header
                    ))
                }
            }
            var definition = try ParticleSystemDefinition(
                name: system.object.name,
                worldTransform: systemTransform,
                worldSpace: system.worldSpace,
                maxParticles: data?.maxParticles ?? 0,
                emitters: emitters,
                modifiers: modifiers,
                subtextureOffsets: data?.subtextureOffsets ?? [],
                shaderPropertyRef: system.shaderPropertyRef,
                alphaPropertyRef: system.alphaPropertyRef,
                effectShader: effectShader(ref: system.shaderPropertyRef),
                alphaProperty: alphaProperty(ref: system.alphaPropertyRef),
                controllers: NIFFile.ParticleControllerDecoder.controllers(
                    from: system.object.controllerRef, file: file
                )
            )
            definition.trailPointCount = data?.maxPointCount ?? 0
            definition.sequenceControllers = try NIFFile.ParticleControllerDecoder
                .sequenceControllers(from: system.object.controllerRef, file: file)
            return definition
        }

        /// A modifier whose refs need the graph: the bomb, gravity, drag, age death, the
        /// colliders, and the recycle bound. Nil for any other type.
        private func placedModifier(
            _ block: NIFBlock,
            systemTransform: float4x4
        ) throws -> ParticleModifier? {
            var reader = BinaryReader(block.data)
            let place = { try transform(of: $0, systemTransform: systemTransform) }
            switch block.typeName {
            case NIFBombModifier.typeName:
                let bomb = try NIFBombModifier(reader: &reader, header: file.header)
                return try ParticleModifier(
                    bomb.header, kind: .bomb(bomb.bomb(objectTransform: place(bomb.bombObjectRef)))
                )
            case NIFRecycleBoundModifier.typeName:
                let recycle = try NIFRecycleBoundModifier(reader: &reader, header: file.header)
                let origin = try place(recycle.boundObjectRef).columns.3
                return ParticleModifier(
                    recycle.header,
                    kind: .recycleBound(recycle.bound(objectPosition: SIMD3(
                        origin.x,
                        origin.y,
                        origin.z
                    )))
                )
            case NIFGravityModifier.typeName:
                let gravity = try NIFGravityModifier(reader: &reader, header: file.header)
                return try ParticleModifier(gravity.header, kind: .gravity(
                    gravity.gravity.transformed(by: place(gravity.gravityObjectRef))
                ))
            case NIFDragModifier.typeName:
                let drag = try NIFDragModifier(reader: &reader, header: file.header)
                return try ParticleModifier(drag.header, kind: .drag(
                    drag.drag.transformed(by: place(drag.dragObjectRef))
                ))
            case NIFInheritVelocityModifier.typeName:
                let modifier = try NIFInheritVelocityModifier(reader: &reader, header: file.header)
                var inherit = modifier.inherit
                let ref = modifier.inheritObjectRef
                if ref >= 0, Int(ref) < file.blocks.count, parents[Int(ref)] != nil {
                    var prefix = BinaryReader(file.blocks[Int(ref)].data)
                    let name = try NIFObjectPrefix(reader: &prefix, header: file.header).name
                    inherit.objectNodes = (name.map { [$0.lowercased()] } ?? [])
                        + file.nodeNames(above: Int(ref), parents: file.nodeParents())
                    let origin = try place(ref).columns.3
                    inherit.objectOrigin = SIMD3(origin.x, origin.y, origin.z)
                }
                return ParticleModifier(modifier.header, kind: .inheritVelocity(inherit))
            case NIFAgeDeathModifier.typeName:
                let death = try NIFAgeDeathModifier(reader: &reader, header: file.header)
                let spawn = death.spawnsOnDeath ? try spawn(at: death.spawnModifierRef) : nil
                return ParticleModifier(death.header, kind: .ageDeath(spawn: spawn))
            case NIFColliderManager.typeName:
                let manager = try NIFColliderManager(reader: &reader, header: file.header)
                return try ParticleModifier(
                    manager.header, kind: .colliders(colliders(
                        from: manager.colliderRef,
                        place: place
                    ))
                )
            default:
                return nil
            }
        }

        /// The parameters of the spawn modifier at `ref`; nil for no modifier.
        private func spawn(at ref: Int32) throws -> ParticleSpawn? {
            guard ref >= 0 else { return nil }
            let block = try block(at: Int(ref))
            guard block.typeName == NIFSpawnModifier.typeName else {
                throw NIFError.malformed("spawn modifier ref \(ref) is \(block.typeName)")
            }
            var reader = BinaryReader(block.data)
            _ = try NIFParticleModifierHeader(reader: &reader, header: file.header)
            return try NIFSpawnModifier.body(&reader)
        }

        /// The colliders along the next-collider links from `ref`.
        private func colliders(
            from ref: Int32,
            place: (Int32) throws -> float4x4
        ) throws -> [ParticleCollider] {
            var colliders: [ParticleCollider] = []
            var visited: Set<Int32> = []
            var next = ref
            while next >= 0, visited.insert(next).inserted {
                let block = try block(at: Int(next))
                let planar = block.typeName == NIFParticleCollider.planarType
                guard planar || block.typeName == NIFParticleCollider.sphericalType else {
                    throw NIFError.malformed("particle collider ref \(next) is \(block.typeName)")
                }
                var reader = BinaryReader(block.data)
                let collider = try NIFParticleCollider(reader: &reader, planar: planar)
                try colliders
                    .append(collider.collider(objectTransform: place(collider.colliderObjectRef)))
                next = collider.nextColliderRef
            }
            return colliders
        }

        /// The transform of the object at `ref` in the system's space. Identity for
        /// no object, or for one the walk did not reach.
        private func transform(of ref: Int32, systemTransform: float4x4) throws -> float4x4 {
            guard ref >= 0, let parent = parents[Int(ref)] else { return matrix_identity_float4x4 }
            var reader = try BinaryReader(block(at: Int(ref)).data)
            let object = try NIFObjectPrefix(reader: &reader, header: file.header)
            return systemTransform.inverse * parent * object.localTransform
        }

        /// Fills a mesh emitter with its shapes' geometry in the system's space.
        private func withMeshGeometry(
            _ emitter: ParticleEmitter,
            systemTransform: float4x4
        ) throws -> ParticleEmitter {
            guard case var .mesh(source) = emitter.shape else { return emitter }
            let toSystem = systemTransform.inverse
            for ref in source.meshRefs where ref >= 0 {
                let index = Int(ref)
                guard let shape = try NIFMeshEmitterGeometry.shape(block(at: index), file)
                else { continue }
                let local = toSystem * (parents[index] ?? matrix_identity_float4x4)
                    * shape.object.localTransform
                NIFMeshEmitterGeometry.append(shape, transform: local, to: &source)
            }
            return emitter.replacingShape(.mesh(source))
        }

        /// Resolves the NiPSysData ref; nil ref -> no capacity. A ref to a
        /// non-data block is malformed, same discipline as the walk.
        private func decodeData(ref: Int32) throws -> NIFParticleData? {
            guard ref >= 0 else { return nil }
            let dataBlock = try block(at: Int(ref))
            switch dataBlock.typeName {
            case "NiPSysData":
                return try NIFParticleData(data: dataBlock.data, header: file.header)
            case NIFMeshParticleData.typeName:
                var reader = BinaryReader(dataBlock.data)
                return try NIFMeshParticleData(reader: &reader, header: file.header).data
            case "BSStripPSysData":
                return try NIFParticleData(
                    data: dataBlock.data,
                    header: file.header,
                    isStrip: true
                )
            default:
                throw NIFError.malformed(
                    "particle data ref \(ref) is \(dataBlock.typeName), not NiPSysData"
                )
            }
        }

        private func block(at index: Int) throws -> NIFBlock {
            guard index >= 0, index < file.blocks.count else {
                throw NIFError.malformed(
                    "block ref \(index) out of range (\(file.blocks.count) blocks)"
                )
            }
            return file.blocks[index]
        }
    }
}

/// A particle system the walk reached, decoded once the walk is done.
private struct FoundSystem {
    let index: Int
    let block: NIFBlock
    let parent: float4x4
}

nonisolated extension NIFFile.ParticleWalker {
    /// Resolves the shader ref when it is a BSEffectShaderProperty. Other
    /// shader types (e.g. BSLightingShaderProperty on a lit particle
    /// shape) yield nil — legitimate content, same discipline as
    /// NIFModel.resolveMaterial's fallback. Out-of-range refs throw.
    private func effectShader(ref: Int32) throws -> NIFEffectShaderProperty? {
        guard ref >= 0 else { return nil }
        let shaderBlock = try block(at: Int(ref))
        guard shaderBlock.typeName == "BSEffectShaderProperty" else { return nil }
        return try NIFEffectShaderProperty(
            data: shaderBlock.data,
            header: file.header
        )
    }

    /// Resolves the alpha ref when it is a NiAlphaProperty; nil otherwise.
    private func alphaProperty(ref: Int32) throws -> NIFAlphaProperty? {
        guard ref >= 0 else { return nil }
        let alphaBlock = try block(at: Int(ref))
        guard alphaBlock.typeName == "NiAlphaProperty" else { return nil }
        return try NIFAlphaProperty(data: alphaBlock.data, header: file.header)
    }
}
