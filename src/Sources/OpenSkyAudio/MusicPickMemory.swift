// How a music type picks its next track (docs/skyrim/audio/music.md#playlists).

public import OpenSkyFormatsCore

/// What one music type remembers between its picks, also while it does not play.
nonisolated public struct MusicPickMemory: Equatable, Sendable {
    /// The tracks a cycling type has not used yet, as indices.
    private var order: [Int] = []
    /// In a new session the first track counts as the one that just played.
    private var last = 0

    public init() {}

    /// The type starts from the list: only then does a used-up play order fill again.
    public mutating func start(
        _ selection: MusicSelection, using generator: inout SplitMix64
    ) {
        guard selection.cyclesTracks, order.isEmpty else { return }
        order = Array(selection.tracks.indices)
        guard !selection.maintainsTrackOrder else { return }
        for index in stride(from: order.count - 1, to: 0, by: -1) {
            order.swapAt(index, Int(generator.next(upperBound: UInt64(index + 1))))
        }
    }

    /// The index of the next track among those that pass now; nil leaves the type silent.
    public mutating func pick(
        from selection: MusicSelection, using generator: inout SplitMix64,
        passes: (PlayableMusicTrack) -> Bool
    ) -> Int? {
        let tracks = selection.tracks
        if selection.cyclesTracks {
            return order.firstIndex { passes(tracks[$0]) }.map { order.remove(at: $0) }
        }
        let others = tracks.indices.filter { $0 != last && passes(tracks[$0]) }
        guard !others.isEmpty else {
            return tracks.indices.contains(last) && passes(tracks[last]) ? last : nil
        }
        last = others[Int(generator.next(upperBound: UInt64(others.count)))]
        return last
    }
}
