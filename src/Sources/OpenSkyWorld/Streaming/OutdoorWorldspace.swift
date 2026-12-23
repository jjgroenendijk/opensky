// The worldspace the player was last outdoors in, which an interior with sky lighting follows
// (docs/skyrim/sky/modes.md). A save does not keep it.

nonisolated struct OutdoorWorldspace: Equatable {
    /// Nil before the player is outdoors in this game.
    private(set) var last: String?
    /// A loaded game puts the player indoors soon, so where the player still is does not count.
    private var awaitsInterior = false

    mutating func note(_ worldspace: String) {
        guard !awaitsInterior else { return }
        last = worldspace
    }

    mutating func forget(untilInterior: Bool) {
        last = nil
        awaitsInterior = untilInterior
    }

    mutating func enteredInterior() {
        awaitsInterior = false
    }
}
