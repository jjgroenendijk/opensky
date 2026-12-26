// A key held in a text field: see docs/skyrim/ui/race-menu-done.md.

/// When a held key acts again: after 0.3 s, then every 0.05 s.
nonisolated struct HeldKeyRepeat: Equatable {
    static let delay = 0.3
    static let interval = 0.05

    private(set) var isHeld = false
    private var nextAt: Double?

    init(isHeld: Bool = false) {
        self.isHeld = isHeld
    }

    /// How often the key acts since the last call. The first call starts the delay.
    mutating func due(at now: Double) -> Int {
        guard isHeld else { return 0 }
        guard var next = nextAt else {
            nextAt = now + Self.delay
            return 0
        }
        var count = 0
        while next <= now {
            count += 1
            next += Self.interval
        }
        nextAt = next
        return count
    }
}
