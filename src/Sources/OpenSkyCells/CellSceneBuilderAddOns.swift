// Add-on nodes in a cell build: each `BSValueNode` of a placed mesh names an
// `ADDN` record by its `DATA` index, and the game copies that record's model to
// the node (https://ck.uesp.net/wiki/AddOnNode). Layout: docs/skyrim/formats/nif.md.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
import OpenSkyRendering
import simd

nonisolated extension CellSceneBuilder.CellObjectBuilder {
    /// The add-on models of `instances`, each placed at its node. A placed model without
    /// the add-on bit of its `BSXFlags` gives none.
    func addOnInstances(for instances: [ResolvedInstance]) -> [ResolvedInstance] {
        let plain = ModelSurfaceOverride(diffuseTexture: nil, normalTexture: nil, tint: nil)
        var added: [ResolvedInstance] = []
        for instance in instances {
            let extra = owner.meshes.extraData
            let nodes = extra.addOnNodes(forPath: instance.modelPath)
            guard !nodes.isEmpty, extra.flagsAddOns(forPath: instance.modelPath) else { continue }
            let models = addOnModelIndexBuildingIfNeeded()
            for node in nodes {
                guard
                    let addOn = models[node.index],
                    let model = attempt({ try owner.meshes.model(path: addOn.path) })
                else { continue }
                var addOn1 = ResolvedInstance(
                    sortKey: attempt { try VirtualFileSystem.normalize(addOn.path) } ?? addOn.path,
                    formID: instance.formID,
                    modelPath: addOn.path,
                    model: model,
                    surface: plain,
                    transform: instance.transform * node.transform
                )
                addOn1.masterParticleGroup = addOn.sharesMasterParticles ? node.index : nil
                addOn1.addOnNode = node
                addOn1.fadeCategory = instance.fadeCategory
                addOn1.boundMarker = instance.boundMarker
                addOn1.drawsParticles = !instance.surface.lightIsOff
                added.append(addOn1)
            }
        }
        return added
    }

    func addOnModelIndexBuildingIfNeeded() -> [UInt32: AddOnModel] {
        if let addOnModelIndex = owner.caches.addOnModelIndex {
            return addOnModelIndex
        }
        let records = owner.recordIndex
            .loadOrderRecords(of: "ADDN") { record, _ in try AddonNode(record: record) }
        let index = AddonNodeTable.slots(of: records.sorted { $0.key < $1.key }.map(\.value))
            .compactMapValues(AddOnModel.init(node:))
        owner.caches.addOnModelIndex = index
        return index
    }

    /// Loads the always-loaded add-on models, as the game does when its data loads.
    func loadAlwaysLoadedAddOns() {
        for addOn in addOnModelIndexBuildingIfNeeded().values where addOn.isAlwaysLoaded {
            _ = attempt { try owner.meshes.model(path: addOn.path) }
        }
    }
}

/// One `ADDN` as a cell build uses it. See docs/skyrim/formats/visual-effects.md#addn.
nonisolated struct AddOnModel: Equatable, Sendable {
    let path: String
    /// `DNAM` 0x1: the references' nodes are emitters of one shared particle system.
    let sharesMasterParticles: Bool
    /// `DNAM` 0x2: loaded with the game data, not with the first model that names it.
    let isAlwaysLoaded: Bool

    init?(node: AddonNode) {
        guard let path = node.model?.path else { return nil }
        self.path = path
        sharesMasterParticles = node.sharesMasterParticleSystem
        isAlwaysLoaded = node.isAlwaysLoaded
    }
}
