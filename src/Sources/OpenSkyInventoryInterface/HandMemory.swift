// What the player held before something filled both hands. The game gives it back when that
// thing goes (docs/skyrim/items/hands.md#what-it-replaces).

public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyWorldState

/// A form a hand can hold. A scroll is a spell of the hand that casts it.
nonisolated public enum HeldForm: Hashable, Sendable {
    case item(FormID)
    case spell(ReferenceKey)
}

/// What each hand holds. `fillsBoth` marks one thing that takes both hands.
nonisolated public struct HeldForms: Hashable, Sendable {
    public var left: HeldForm?
    public var right: HeldForm?
    public var fillsBoth: Bool

    public init(left: HeldForm? = nil, right: HeldForm? = nil, fillsBoth: Bool = false) {
        self.left = left
        self.right = right
        self.fillsBoth = fillsBoth
    }

    public var isEmpty: Bool {
        left == nil && right == nil
    }
}

/// The player's hand memory, and the hands it was last matched to.
nonisolated public struct HandMemoryState: WorldStateComponent, Hashable, Sendable {
    /// The left and right form before the thing for both hands. Never one for both.
    public var remembered: HeldForms
    /// The hands at the last check; nil after a load, when the first check only looks.
    public var seen: HeldForms?
    /// What a bound weapon for one hand replaced. The end of its effect gives it back.
    public var underBound = HeldForms()
    /// What a beast form put aside; nil outside one.
    public var aside: HandsAside?

    public static var componentKind: WorldStateComponentKind {
        .handMemory
    }

    /// Whether anything can come back; else a save needs no entry.
    public var holdsSomething: Bool {
        !remembered.isEmpty || !underBound.isEmpty || aside != nil
    }

    public init(remembered: HeldForms = HeldForms(), seen: HeldForms? = nil) {
        self.remembered = remembered
        self.seen = seen
    }
}

/// The spells in the hands and the memory before a beast form.
nonisolated public struct HandsAside: Hashable, Sendable {
    public let left: ReferenceKey?
    public let right: ReferenceKey?
    public let remembered: HeldForms

    public init(left: ReferenceKey?, right: ReferenceKey?, remembered: HeldForms) {
        self.left = left
        self.right = right
        self.remembered = remembered
    }
}

nonisolated extension WorldStateComponentKind {
    /// Only the menus and the equip rules read it.
    public static let handMemory = Self(rawValue: "handMemory", order: 65, affectsCellBuild: false)
}

nonisolated public enum HandMemoryRule {
    /// The memory after the hands changed to `now`, and the forms that come back.
    /// `leftIsShield` says that the left hand now holds a shield.
    public static func settle(
        _ state: HandMemoryState, now: HeldForms, leftIsShield: Bool
    ) -> (state: HandMemoryState, back: HeldForms) {
        var next = state
        next.seen = now
        guard let before = state.seen, before != now else { return (next, HeldForms()) }
        guard before.fillsBoth else {
            if now.fillsBoth {
                next.remembered = HeldForms(left: before.left, right: before.right)
            }
            return (next, HeldForms())
        }
        guard !now.fillsBoth else { return (next, HeldForms()) }
        next.remembered = HeldForms()
        var back = state.remembered
        // A shield is replaced by the remembered left form, and the right hand stays empty.
        if leftIsShield {
            back.right = nil
            return (next, back)
        }
        if now.left != nil {
            back.left = nil
        }
        if now.right != nil {
            back.right = nil
        }
        return (next, back)
    }
}
