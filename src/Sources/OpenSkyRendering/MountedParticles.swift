// A particle system on a placed mesh whose nodes move.

public import OpenSkyFormatsCore
public import OpenSkyFormatsMesh
public import simd

/// The mesh's own system, or a system of the model at one of its add-on nodes
/// (docs/skyrim/formats/nif-extra-data.md#add-on-nodes).
nonisolated public struct MountedParticles: Sendable {
    public let playback: ParticlePlayback
    /// Nil for the mesh's own system.
    public let addOn: NIFAddOnNode?

    public init(playback: ParticlePlayback, addOn: NIFAddOnNode? = nil) {
        self.playback = playback
        self.addOn = addOn
    }

    /// Puts the births where the nodes of the mesh at `model` are now.
    public func move(with model: float4x4, nodeDeltas: [String: float4x4]) {
        guard let addOn else { return playback.move(to: model, nodeDeltas: nodeDeltas) }
        playback.move(to: Self.place(of: addOn, in: model, nodeDeltas: nodeDeltas))
    }

    /// Plays sequences of the mesh. An add-on model has its own, which these do not name.
    public func play(_ sequences: [PlayedSequence]) {
        guard addOn == nil else { return }
        playback.play(sequences)
    }

    public static func place(
        of node: NIFAddOnNode, in model: float4x4, nodeDeltas: [String: float4x4]
    ) -> float4x4 {
        model * ParticleSimulator.delta(of: node.nodeNames, in: nodeDeltas) * node.transform
    }
}
