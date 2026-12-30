// Folds placements into instanced draw groups: one group for each mesh, material, and flag set.

import OpenSkyRenderCore
import OpenSkyRenderResources

/// Ordered mesh+material grouping: first appearance fixes group order so
/// composed scenes stay deterministic across recompositions.
nonisolated struct GroupAccumulator {
    /// The instance flags a group shares, so one draw can hold all its instances.
    private struct Flags: Hashable {
        let castsShadows: Bool
        let castsFromLights: Bool
        let receivesPointLights: Bool
        let receivesShadows: Bool
        let layer: RenderLayer
        let isSkyStatic: Bool
        let fadesByAlpha: Bool
        let treeIgnoresFadeOptions: Bool
        let isDistantLand: Bool

        init(_ instance: DrawInstance) {
            castsShadows = instance.castsShadows
            castsFromLights = instance.castsFromLights
            receivesPointLights = instance.receivesPointLights
            receivesShadows = instance.receivesShadows
            layer = instance.layer
            isSkyStatic = instance.skyStatic != 0
            fadesByAlpha = instance.alphaFade > 0
            isDistantLand = instance.isDistantLand
            treeIgnoresFadeOptions = instance.treeMotion?.ignoresFadeOptions ?? false
        }
    }

    private struct Key: Hashable {
        let mesh: ObjectIdentifier
        let diffuse: ObjectIdentifier
        let faceMorph: ObjectIdentifier?
        let alphaBlend: Bool
        let isEffect: Bool
        let flags: Flags

        init(
            mesh: RenderMesh, material: RenderMaterial, faceMorph: FaceMorphBuffer?,
            instance: DrawInstance
        ) {
            self.mesh = ObjectIdentifier(mesh)
            diffuse = ObjectIdentifier(material.diffuse)
            self.faceMorph = faceMorph.map(ObjectIdentifier.init)
            alphaBlend = material.alphaBlend
            isEffect = material.effect != nil
            flags = Flags(instance)
        }
    }

    private var indexByKey: [Key: Int] = [:]
    private(set) var groups: [DrawGroup] = []

    mutating func add(
        mesh: RenderMesh,
        material: RenderMaterial,
        faceMorph: FaceMorphBuffer?,
        instance: DrawInstance
    ) {
        let key = Key(mesh: mesh, material: material, faceMorph: faceMorph, instance: instance)
        if let index = indexByKey[key] {
            groups[index].append(instance)
        } else {
            indexByKey[key] = groups.count
            groups.append(DrawGroup(
                mesh: mesh, material: material, faceMorph: faceMorph, instances: [instance]
            ))
        }
    }

    /// A group built by an accumulator shares one key, so it is looked up once. A
    /// group that mixes flags falls back to one lookup per instance.
    mutating func add(group: DrawGroup) {
        guard let first = group.instances.first else { return }
        let flags = Flags(first)
        guard group.instances.allSatisfy({ Flags($0) == flags }) else {
            for instance in group.instances {
                add(
                    mesh: group.mesh,
                    material: group.material,
                    faceMorph: group.faceMorph,
                    instance: instance
                )
            }
            return
        }
        let key = Key(
            mesh: group.mesh, material: group.material, faceMorph: group.faceMorph,
            instance: first
        )
        if let index = indexByKey[key] {
            groups[index].append(contentsOf: group.instances)
        } else {
            indexByKey[key] = groups.count
            groups.append(group)
        }
    }
}
