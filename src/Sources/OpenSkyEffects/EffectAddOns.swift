// The births that the add-on nodes of an effect model give the shared particle systems.
// See docs/skyrim/formats/nif-extra-data.md#add-on-nodes.

import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
import OpenSkyRendering
import simd

/// The model of each `ADDN` that shares its particles, by node index.
struct SharedAddOnModels {
    let paths: [UInt32: String]

    init(records: EffectRecordStore) {
        paths = AddonNodeTable.slots(of: records.addonNodes.records.map(\.record))
            .compactMapValues { $0.sharesMasterParticleSystem ? $0.model?.path : nil }
    }
}

/// The particle systems born at one add-on node.
struct AddOnParticles {
    let node: NIFAddOnNode
    let playbacks: [ParticlePlayback]

    /// Puts the births where the node is now.
    func move(with model: float4x4, nodeDeltas: [String: float4x4]) {
        let place = Self.place(of: node, in: model, nodeDeltas: nodeDeltas)
        playbacks.forEach { $0.move(to: place) }
    }

    nonisolated static func place(
        of node: NIFAddOnNode, in model: float4x4, nodeDeltas: [String: float4x4]
    ) -> float4x4 {
        model * ParticleSimulator.delta(of: node.nodeNames, in: nodeDeltas) * node.transform
    }
}
