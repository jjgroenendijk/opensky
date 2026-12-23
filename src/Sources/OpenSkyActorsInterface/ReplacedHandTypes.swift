// The hand types an equipment change replaced while the weapon was out, as
// `GetReplacedItemType` reads them. See docs/skyrim/scripting/condition-functions-states.md.

/// One actor's hands: what they hold now, and what the first change replaced.
nonisolated public struct ReplacedHandTypes: Equatable, Sendable {
    private struct Hand: Equatable {
        var held: Int32?
        var replaced = ReplacedHandTypes.nothingReplaced

        mutating func note(_ type: CombatHandType, isOut: Bool) {
            if
                isOut, let held, held != type.rawValue,
                replaced == ReplacedHandTypes.nothingReplaced
            {
                replaced = held
            }
            held = type.rawValue
        }
    }

    public static let nothingReplaced: Int32 = -1

    private var left = Hand()
    private var right = Hand()

    public init() {}

    /// Takes what both hands hold now. Only the first change with the weapon out counts.
    public mutating func note(left: CombatHandType, right: CombatHandType, isOut: Bool) {
        self.left.note(left, isOut: isOut)
        self.right.note(right, isOut: isOut)
    }

    /// The graph was told to play the equip change.
    public mutating func equipChangeSent() {
        left.replaced = Self.nothingReplaced
        right.replaced = Self.nothingReplaced
    }

    /// `GetReplacedItemType` for a casting source: 0 left, 1 right.
    public func itemType(source: Int32) -> Int32 {
        switch source {
        case 0: left.replaced
        case 1: right.replaced
        default: Self.nothingReplaced
        }
    }
}
