// The On Hit sounds of Effects Persist effects: each keeps playing on its target until the
// effect ends, and a new hit of the same sound on the same target starts it again
// (docs/skyrim/formats/magic-records.md).

public import OpenSkyFormatsESM

nonisolated public struct LastingHitSounds: Equatable, Sendable {
    public struct Entry: Equatable, Sendable {
        public let sound: FormID
        public let target: ReferenceKey
        public var remaining: Float
    }

    public private(set) var entries: [Entry] = []

    public init() {}

    /// Starts `sound` on `target` for `seconds`. True when it already played there, so the
    /// caller stops the old one before it plays again.
    @discardableResult
    public mutating func start(_ sound: FormID, on target: ReferenceKey, seconds: Float) -> Bool {
        let restarted = entries.contains { $0.sound == sound && $0.target == target }
        entries.removeAll { $0.sound == sound && $0.target == target }
        guard seconds.isFinite, seconds > 0 else { return restarted }
        entries.append(Entry(sound: sound, target: target, remaining: seconds))
        return restarted
    }

    /// Ages every sound and returns those whose effect ended, to stop.
    public mutating func advance(_ seconds: Float) -> [Entry] {
        guard seconds.isFinite, seconds > 0 else { return [] }
        for index in entries.indices {
            entries[index].remaining -= seconds
        }
        let ended = entries.filter { $0.remaining <= 0 }
        entries.removeAll { $0.remaining <= 0 }
        return ended
    }
}
