// The seconds each mesh sequence of a graph has played, for placed objects and effect models.
// See docs/skyrim/animation/object-animation.md#mesh-sequences.

import OpenSkyFormatsCore
import OpenSkyFormatsMesh

nonisolated struct MeshSequenceClocks: Sendable {
    private var seconds: [String: Float] = [:]

    /// Poses the nodes of `played` on `animator`. A sequence the graph has just reached
    /// stands at 0; one the mesh does not have plays nothing. Returns what plays now.
    @discardableResult
    mutating func play(
        _ played: [PlayedSequence], of nodes: NodeControllerRig?,
        on animator: inout NIFNodeAnimator?, deltaTime: Float
    ) -> [RunningSequence] {
        guard !played.isEmpty || !seconds.isEmpty else { return [] }
        var next: [String: Float] = [:]
        var playing: [NIFNodeAnimator.Playing] = []
        var running: [RunningSequence] = []
        for sequence in played {
            let name = sequence.name.lowercased()
            guard next[name] == nil else { continue }
            let now = seconds[name].map { $0 + max(deltaTime, 0) } ?? 0
            next[name] = now
            running.append(.init(name: name, seconds: now, weight: sequence.weight))
            guard let keys = nodes?.sequence(named: name) else { continue }
            playing.append(.init(sequence: keys, seconds: now, weight: sequence.weight))
        }
        seconds = next
        animator?.play(playing)
        return running
    }
}
