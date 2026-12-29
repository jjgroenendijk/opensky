// What an arrow or a bolt shows of its model.
// See docs/skyrim/items/dropped-items.md#arrows-and-bolts-on-the-ground.

import Foundation

nonisolated public enum AmmunitionLook: Hashable, Sendable {
    /// This many on the ground: one loose arrow, or a quiver with the others in it.
    case pile(Int)
    /// A flown arrow that has hit something: no quiver, and no trail.
    case landed

    /// From this count on every arrow of the quiver shows.
    static let fullCount = 20
    static let quiverNode = "ArrowQuiver"
    static let arrowPrefix = "arrow"

    /// Whether the model loses the block `name` with everything below it. The trail hangs on
    /// add-on nodes.
    public func hides(_ name: String?, isAddOnNode: Bool = false) -> Bool {
        let isQuiver = name?.caseInsensitiveCompare(Self.quiverNode) == .orderedSame
        switch self {
        case .landed: return isQuiver || isAddOnNode
        case let .pile(count) where count <= 1: return isQuiver
        case let .pile(count):
            guard
                count < Self.fullCount, let name = name?.lowercased(),
                name.hasPrefix(Self.arrowPrefix),
                let number = Int(name.dropFirst(Self.arrowPrefix.count))
            else { return false }
            return number >= count
        }
    }

    /// A quiver on the ground moves on its own body, not on that of the loose arrow.
    public var dropsRootBody: Bool {
        if case let .pile(count) = self { count > 1 } else { false }
    }

    /// Part of a cache key: two looks that draw alike key alike.
    public var cacheKey: String {
        switch self {
        case .landed: "landed"
        case let .pile(count): "pile\(min(max(count, 1), Self.fullCount))"
        }
    }
}
