// The shader values that running sequences give one copy of a model.

public import OpenSkyFormatsCore
import Synchronization

/// Written by the world's update and read by the draw; one per posed model copy.
nonisolated public final class SequenceMaterialDrive: Sendable {
    private let state: Mutex<SequenceMaterialValues>

    /// Nil when no sequence moves a shader value.
    public init?(tracks: [SequenceMaterialTrack]) {
        guard !tracks.isEmpty else { return nil }
        state = Mutex(SequenceMaterialValues(tracks: tracks))
    }

    public func play(_ running: [RunningSequence]) {
        state.withLock { $0.play(running) }
    }

    public func reset() {
        state.withLock { $0.reset() }
    }

    public func values(ofSlot slot: Int) -> SequenceMaterialValues.Values {
        state.withLock { $0.values[slot] ?? [:] }
    }
}
