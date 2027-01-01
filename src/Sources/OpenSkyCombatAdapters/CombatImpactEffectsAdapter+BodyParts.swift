// The body part a hit struck: the part of the race's `BPTD` whose node holds the struck hit
// body, or a parent of it. See docs/skyrim/formats/body-parts.md#in-the-game.

import Foundation
import OpenSkyActorPresentation
import OpenSkyCombat
public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkySessionInterface
import simd

extension CombatImpactEffectsAdapter {
    /// The part on the hit body of `target` closest to `point`.
    public func struckBodyPart(
        of target: ReferenceKey, closestTo point: SIMD3<Float>
    ) -> StruckBodyPart? {
        BodyPartHits(owner: self).struckBodyPart(of: target, closestTo: point)
    }

    public func bodyPartNode(of actor: ReferenceKey, type: UInt8) -> String? {
        BodyPartHits(owner: self).bodyParts(of: actor)?.record.parts
            .first { $0.nodeData?.partType == type }?.nodeName
    }

    /// Where the posed node `name` of the actor's 3D is, matched in any case; nil without it.
    public func launchNodePoint(of key: ReferenceKey, named name: String) -> SIMD3<Float>? {
        let bones = game.effectsWorld.effectBones(of: key)
        guard
            let node = bones[name]
            ?? bones.first(where: { $0.key.caseInsensitiveCompare(name) == .orderedSame })?.value
        else { return nil }
        return SIMD3(node.columns.3.x, node.columns.3.y, node.columns.3.z)
    }
}

extension CombatImpactEffectsAdapter {
    /// The body part a hit struck, from the race's body part data and the pose.
    struct BodyPartHits {
        let owner: CombatImpactEffectsAdapter
    }
}

extension CombatImpactEffectsAdapter.BodyPartHits {
    func struckBodyPart(
        of target: ReferenceKey, closestTo point: SIMD3<Float>
    ) -> StruckBodyPart? {
        guard let resolved = bodyParts(of: target) else { return nil }
        let placed = placements(of: target, parts: resolved.record)
        guard
            let hit = BodyPartHitRules.struckPart(
                placed.map(\.placement),
                along: owner.game.ragdoll.closestHitNodes(of: target, to: point)
            ),
            let part = placed.first(where: { $0.placement.partType == hit.partType })?.part,
            let node = part.nodeName, let data = part.nodeData
        else { return nil }
        let records = owner.game.effects.records
        let bloodSet = records.resolve(
            data.severableImpactDataSet,
            fromPlugin: resolved.sourcePlugin
        )
        .flatMap { records.loadOrderFormID($0) }
        return StruckBodyPart(
            partType: data.partType, node: node, position: hit.position,
            healthPercent: data.healthPercent,
            actorValue: data.actorValue < 0 ? nil : Int32(data.actorValue),
            bloodImpactDataSet: bloodSet
        )
    }

    /// The first part of each type, where its node stands now. A body holds at most one
    /// part of a type, so a later one is never struck.
    private func placements(
        of key: ReferenceKey, parts: BodyPartData
    ) -> [(placement: BodyPartPlacement, part: BodyPart)] {
        let bones = Dictionary(
            owner.game.effectsWorld.effectBones(of: key).map { ($0.key.lowercased(), $0.value) },
            uniquingKeysWith: { first, _ in first }
        )
        var seen: Set<UInt8> = []
        return parts.parts.compactMap { part in
            guard
                let data = part.nodeData, let node = part.nodeName,
                let bone = bones[node.lowercased()], seen.insert(data.partType).inserted
            else { return nil }
            let position = SIMD3(bone.columns.3.x, bone.columns.3.y, bone.columns.3.z)
            return (
                BodyPartPlacement(
                    partType: data.partType, node: node, position: position,
                    toHitChance: data.toHitChance
                ),
                part
            )
        }
    }

    func bodyParts(of key: ReferenceKey) -> ResolvedRecord<BodyPartData>? {
        guard
            let race = owner.game.menuWorld.race(of: key),
            let resolver = owner.game.combatRecords?.actorValueBaselines?.resolver,
            let record = resolver.races[race.rawValue]
        else { return nil }
        let plugin = resolver.pluginName
        return owner.game.combatRecords?.presentationRecords?.bodyParts
            .resolve(record.details.bodyPartData, fromPlugin: plugin)
    }
}
