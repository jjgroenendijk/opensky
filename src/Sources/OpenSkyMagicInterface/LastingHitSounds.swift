// The On Hit sounds of Effects Persist effects: each keeps playing on its target until the
// effect ends, and a new hit of the same sound on the same target starts it again
// (docs/skyrim/magic/held-spells.md#what-each-hit-sends).

public import OpenSkyFormatsESM

nonisolated public struct LastingHitSounds: Equatable, Sendable {
    /// What ends a sound: the active effect it belongs to, or a time when none runs.
    public enum End: Equatable, Sendable {
        case effect(ReferenceKey)
        case seconds(Float)
    }

    public struct Entry: Equatable, Sendable {
        public let sound: FormID
        public let target: ReferenceKey
        public var end: End
    }

    public private(set) var entries: [Entry] = []

    public init() {}

    /// Starts `sound` on `target`. True when it already played there, so the caller stops
    /// the old one before it plays again.
    @discardableResult
    public mutating func start(_ sound: FormID, on target: ReferenceKey, until end: End) -> Bool {
        let restarted = entries.contains { $0.sound == sound && $0.target == target }
        entries.removeAll { $0.sound == sound && $0.target == target }
        entries.append(Entry(sound: sound, target: target, end: end))
        return restarted
    }

    /// Ages every sound and returns those whose effect ended, to stop. `isActive` answers
    /// for a magic effect on an actor.
    public mutating func advance(
        _ seconds: Float, isActive: (ReferenceKey, ReferenceKey) -> Bool
    ) -> [Entry] {
        guard seconds.isFinite, seconds > 0 else { return [] }
        var ended: [Entry] = []
        entries = entries.compactMap { entry in
            var entry = entry
            switch entry.end {
            case let .effect(effect):
                guard !isActive(effect, entry.target) else { return entry }
            case let .seconds(left):
                entry.end = .seconds(left - seconds)
                guard left <= seconds else { return entry }
            }
            ended.append(entry)
            return nil
        }
        return ended
    }
}
