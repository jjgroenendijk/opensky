// The shader values that a mesh's sequences move while an animation graph plays them.
// Rules: docs/skyrim/animation/object-animation.md#blended-sequences.

import simd

/// The keys one sequence has for one shader value of one material.
nonisolated public struct SequenceMaterialTrack: Hashable, Sendable {
    /// Lowercased.
    public let sequence: String
    /// The material's index in its model.
    public var slot: Int
    public let track: MaterialAnimation.Track

    public init(sequence: String, slot: Int, track: MaterialAnimation.Track) {
        self.sequence = sequence.lowercased()
        self.slot = slot
        self.track = track
    }
}

/// A sequence that plays now and the seconds since it started.
nonisolated public struct RunningSequence: Equatable, Sendable {
    /// Lowercased.
    public let name: String
    public let seconds: Float
    public let weight: Float

    public init(name: String, seconds: Float, weight: Float = 1) {
        self.name = name.lowercased()
        self.seconds = seconds
        self.weight = weight
    }
}

/// The shader values of each material that sequences last wrote. A value that no running
/// sequence writes keeps its last one.
nonisolated public struct SequenceMaterialValues: Sendable {
    public typealias Values = [MaterialAnimation.Target: SIMD3<Float>]

    private struct Key: Hashable {
        let slot: Int
        let target: MaterialAnimation.Target
    }

    private let tracks: [Key: [SequenceMaterialTrack]]
    public private(set) var values: [Int: Values] = [:]

    public init(tracks: [SequenceMaterialTrack]) {
        self.tracks = Dictionary(grouping: tracks) { Key(slot: $0.slot, target: $0.track.target) }
    }

    public mutating func play(_ running: [RunningSequence]) {
        guard !running.isEmpty else { return }
        for (key, writers) in tracks {
            let parts = running.compactMap { sequence in
                writers.first { $0.sequence == sequence.name }?
                    .track.value(at: sequence.seconds).map { ($0, sequence.weight) }
            }
            guard !parts.isEmpty, let shares = SequenceMix.shares(parts.map(\.1)) else { continue }
            values[key.slot, default: [:]][key.target] = zip(parts, shares)
                .reduce(.zero) { $0 + $1.0.0 * $1.1 }
        }
    }

    /// Back to the values of the file, for a model copy that starts again.
    public mutating func reset() {
        values = [:]
    }
}

nonisolated extension [SequenceMaterialTrack] {
    /// A shape with a material of its own keeps the keys of the material it had.
    mutating func copy(slot: Int, to other: Int) {
        self += filter { $0.slot == slot }.map { track in
            var copy = track
            copy.slot = other
            return copy
        }
    }
}
