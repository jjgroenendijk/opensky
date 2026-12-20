// The references a cell holds that hang from another one (`REFR XATR`). See
// docs/skyrim/formats/placed-references.md#attached-references.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
import OpenSkyObjectAnimation
import OpenSkyPhysics
import OpenSkyRendering
public import OpenSkyWorldInterface
import simd

nonisolated extension CellSceneBuilder.CellDoorCollisionBuilder {
    /// Each reference of `refs` whose attach parent is among them too and whose parent's
    /// model has the attach node. Without the node the child stays where it was placed.
    public func attachedReferences(in refs: [PlacedReference]) -> [CellAttachedReference] {
        let attached = refs.filter { $0.details.links["XATR"] != nil }
        guard !attached.isEmpty else { return [] }
        let byID = Dictionary(refs.map { ($0.formID, $0) }) { first, _ in first }
        let bases = owner.modelIndex.modelBaseIndexBuildingIfNeeded()
        let node = attachNodeName()
        return attached.sorted { $0.formID.rawValue < $1.formID.rawValue }.compactMap { child in
            guard
                let parentID = child.details.links["XATR"], let parent = byID[parentID],
                let path = bases[parent.base.rawValue]?.modelPath,
                let rest = attachNodeRest(modelPath: path, name: node)
            else { return nil }
            return CellAttachedReference(
                child: child.formID.rawValue,
                parent: parentID.rawValue,
                node: node,
                parentPlacement: MatrixMath.placement(
                    position: parent.placement.position, rotation: parent.placement.rotation,
                    scale: parent.scale
                ),
                nodeRest: rest
            )
        }
    }

    func attachNodeName() -> String {
        if let settings = owner.caches.attachNodeSettings {
            return settings.nodeName
        }
        let strings = owner.localizedStrings
        let settings = AttachNodeSettings.resolve(
            store: GameSettingStore(plugins: owner.loadOrderPlugins)
        ) { strings?.scoped(to: $0.sourcePlugin).resolve($0.text) }
        owner.caches.attachNodeSettings = settings
        return settings.nodeName
    }

    /// The first node named `name` (any case) in the mesh, in the model frame at rest.
    func attachNodeRest(modelPath: String, name: String) -> float4x4? {
        guard
            let fileSystem = owner.fileSystem,
            let key = attempt({ try owner.meshes.meshKey(for: modelPath) }) else { return nil }
        let cacheKey = key + "|" + name.lowercased()
        if let known = owner.caches.attachNodeRests[cacheKey] {
            return known
        }
        let hierarchy = attempt { try NIFFile(data: fileSystem.contents(forPath: key)) }
            .flatMap { file in attempt { try file.nodeHierarchy() } }
        let rest = hierarchy.flatMap { hierarchy in
            hierarchy.names.keys.sorted()
                .first { hierarchy.names[$0]?.caseInsensitiveCompare(name) == .orderedSame }
                .flatMap { hierarchy.worldTransforms[$0] }
        }
        owner.caches.attachNodeRests[cacheKey] = .some(rest)
        return rest
    }

    /// The attached children whose collision moves with their parent's attach node: the
    /// parent is a graph object whose rig moves that node. Keyed by child, with the
    /// parent and the rig part.
    func attachedCollision(
        refs: [PlacedReference], sources: [FormID: MovingCollisionSource]
    ) -> [FormID: (parent: FormID, part: Int)] {
        attachedReferences(in: refs).reduce(into: [:]) { result, attachment in
            let parent = FormID(attachment.parent)
            guard let part = sources[parent]?.movingParts?.part(named: attachment.node) else {
                return
            }
            result[FormID(attachment.child)] = (parent, part)
        }
    }
}
