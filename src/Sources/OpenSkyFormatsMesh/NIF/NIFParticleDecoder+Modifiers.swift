// The particle modifiers and emitters that need another block of the file: an object that
// places them, a spawn modifier, colliders, or shapes.

import OpenSkyFormatsCore
import simd

nonisolated extension NIFFile.ParticleWalker {
    /// A modifier whose refs need the graph: the bomb, gravity, drag, age death, the
    /// colliders, and the recycle bound. Nil for any other type.
    func placedModifier(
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
            ).standing(at: objectNodes(of: bomb.bombObjectRef))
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
                placed(gravity, by: place(gravity.gravityObjectRef))
            )).standing(at: objectNodes(of: gravity.gravityObjectRef))
        case NIFDragModifier.typeName:
            let drag = try NIFDragModifier(reader: &reader, header: file.header)
            var placed = try drag.drag.transformed(by: place(drag.dragObjectRef))
            if drag.dragObjectRef < 0 {
                placed.percentage = 0
            }
            return ParticleModifier(drag.header, kind: .drag(placed))
                .standing(at: objectNodes(of: drag.dragObjectRef))
        case NIFInheritVelocityModifier.typeName:
            let modifier = try NIFInheritVelocityModifier(reader: &reader, header: file.header)
            var inherit = modifier.inherit
            let ref = modifier.inheritObjectRef
            if ref >= 0, Int(ref) < file.blocks.count, parents[Int(ref)] != nil {
                inherit.objectNodes = objectNodes(of: ref)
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

    /// A world aligned axis turns only by the object's own rotation.
    private func placed(
        _ modifier: NIFGravityModifier, by transform: float4x4
    ) throws -> ParticleGravity {
        var gravity = modifier.gravity
        let ref = modifier.gravityObjectRef
        gravity.hasObject = ref >= 0
        if gravity.worldAligned, ref >= 0 {
            var reader = try BinaryReader(block(at: Int(ref)).data)
            let object = try NIFObjectPrefix(reader: &reader, header: file.header)
            gravity.worldAligned = false
            gravity = gravity.transformed(by: object.localTransform)
            gravity.position = .zero
            gravity.worldAligned = true
        }
        return gravity.transformed(by: transform)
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
            let stored = try NIFParticleCollider(reader: &reader, planar: planar)
            var collider = try stored.collider(objectTransform: place(stored.colliderObjectRef))
            collider.objectNodes = objectNodes(of: stored.colliderObjectRef)
            colliders.append(collider)
            next = stored.nextColliderRef
        }
        return colliders
    }

    /// The transform of the object at `ref` in the system's space. Identity for
    /// no object, or for one the walk did not reach.
    func transform(of ref: Int32, systemTransform: float4x4) throws -> float4x4 {
        guard ref >= 0, let parent = parents[Int(ref)] else { return matrix_identity_float4x4 }
        var reader = try BinaryReader(block(at: Int(ref)).data)
        let object = try NIFObjectPrefix(reader: &reader, header: file.header)
        return systemTransform.inverse * parent * object.localTransform
    }

    /// The names of the object at `ref` and of the nodes above it, lowercased, nearest first.
    func objectNodes(of ref: Int32) -> [String] {
        guard ref >= 0, Int(ref) < file.blocks.count, parents[Int(ref)] != nil else { return [] }
        var reader = BinaryReader(file.blocks[Int(ref)].data)
        let name = attempt { try NIFObjectPrefix(reader: &reader, header: file.header).name }
            .flatMap(\.self)
        return (name.map { [$0.lowercased()] } ?? [])
            + file.nodeNames(above: Int(ref), parents: file.nodeParents())
    }

    /// Fills a mesh emitter with its shapes' geometry in the system's space.
    func withMeshGeometry(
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
            guard var part = NIFMeshEmitterGeometry.part(shape, transform: local) else { continue }
            part.objectNodes = objectNodes(of: ref)
            source.parts.append(part)
        }
        return emitter.replacingShape(.mesh(source))
    }
}

nonisolated extension ParticleModifier {
    fileprivate func standing(at objectNodes: [String]) -> ParticleModifier {
        var modifier = self
        modifier.objectNodes = objectNodes
        return modifier
    }
}
