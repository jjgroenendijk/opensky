// The presses of the attack button that ended lately, one of which gives a shot its draw
// power. See docs/skyrim/combat/archery.md.

nonisolated struct DrawPresses: Equatable, Sendable {
    /// A press released longer ago than this gives a shot no power.
    static let memorySeconds: Float = 0.867

    private struct Press: Equatable {
        let heldSeconds: Float
        var age: Float = 0
    }

    private var released: [Press] = []

    mutating func advance(by seconds: Float) {
        for index in released.indices {
            released[index].age += seconds
        }
        released.removeAll { $0.age > Self.memorySeconds }
    }

    mutating func release(heldSeconds: Float) {
        released.append(Press(heldSeconds: heldSeconds))
    }

    /// The hold time of the oldest press still remembered, or 0 without one.
    mutating func take() -> Float {
        released.isEmpty ? 0 : released.removeFirst().heldSeconds
    }
}
