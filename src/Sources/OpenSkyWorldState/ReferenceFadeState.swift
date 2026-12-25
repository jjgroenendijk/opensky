// Marks a reference that `Enable(true)` or `Disable(true)` fades. A cell build then draws it
// under its own FormID, so the renderer can fade it alone. No save keeps the mark, because a
// load shows the object in full (docs/skyrim/scripting/papyrus-activation.md#enable-and-disable).

import Foundation

nonisolated public struct ReferenceFadeState: WorldStateComponent, Hashable, Sendable {
    public static var componentKind: WorldStateComponentKind {
        .fade
    }

    public init() {}
}

nonisolated extension WorldStateComponentKind {
    public static let fade = Self(rawValue: "fade", order: 71)
}
