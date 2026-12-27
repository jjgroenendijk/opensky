// An effect graph plays a NIF sequence by name; the particle controllers that sequence
// feeds take its keys and timing (docs/opensky/rendering/particles.md#sequences).

public import OpenSkyFormatsCore
import OpenSkyFormatsMesh

nonisolated extension ParticleSimulator {
    /// Switches to the controllers `name` feeds and restarts their clock. A sequence that
    /// feeds none of this system's controllers changes nothing; the same name again is a no-op.
    public mutating func play(sequence name: String) {
        play([PlayedSequence(name: name)])
    }

    /// The same for sequences that play at once, whose weights can change at each call.
    public mutating func play(_ played: [PlayedSequence]) {
        let names = played.map { $0.name.lowercased() }
        let parts = zip(names, played).compactMap { name, sequence in
            definition.sequenceControllers[name].map { (set: $0, weight: sequence.weight) }
        }
        let isNew = names != sequences
        sequences = names
        guard !parts.isEmpty else { return }
        mixedParts = parts.count > 1 ? parts : []
        guard isNew else { return }
        setControllers(parts.count > 1 ? .mixed(parts, at: 0) : parts[0].set)
    }

    /// Samples the sequences that play at once for the present moment.
    mutating func mixSequences() {
        guard !mixedParts.isEmpty else { return }
        controllers = .mixed(mixedParts, at: elapsed)
    }
}
