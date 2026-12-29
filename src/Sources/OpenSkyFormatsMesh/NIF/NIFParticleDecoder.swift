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
        let shaderTracks = walker.found.isEmpty ? [] : try sequenceShaderTracks()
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
            system.sequenceTracks = shaderTracks
                .filter { $0.block == Int(system.shaderPropertyRef) }
                .map { SequenceMaterialTrack(sequence: $0.sequence, slot: 0, track: $0.track) }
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

    struct ParticleWalker {
        let file: NIFFile
        let keepingRoot: Bool
        /// Systems in walk order. They decode after the walk, because a mesh
        /// emitter needs the transform of a shape found later.
        fileprivate var found: [FoundSystem] = []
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
                        !visibility.drops(node.object), !file.hides(block, named: node.object.name)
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
                    var emitter = try NIFParticleModifierDecoder.emitter(
                        typeName: modBlock.typeName,
                        data: modBlock.data,
                        header: file.header
                    )
                    emitter.objectTransform = try transform(
                        of: emitter.objectRef, systemTransform: systemTransform
                    )
                    emitter.objectNodes = objectNodes(of: emitter.objectRef)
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
            definition.cameraFade = system.cameraFade
            definition.hasRotationAngles = data?.hasRotationAngles ?? true
            definition.trailPointCount = data?.maxPointCount ?? 0
            definition.sequenceControllers = try NIFFile.ParticleControllerDecoder
                .sequenceControllers(from: system.object.controllerRef, file: file)
            return definition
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

        func block(at index: Int) throws -> NIFBlock {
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
