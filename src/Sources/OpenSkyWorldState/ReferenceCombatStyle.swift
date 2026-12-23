// The combat style set on one placed actor. It comes before the style of its package and of
// its base. See docs/skyrim/formats/combat-style.md#actors.

public import OpenSkyFormatsESM

nonisolated public struct ReferenceCombatStyle: WorldStateComponent, Hashable, Sendable {
    public let style: ReferenceKey

    public static var componentKind: WorldStateComponentKind {
        .combatStyle
    }

    public init(style: ReferenceKey) {
        self.style = style
    }
}

nonisolated extension WorldStateComponentKind {
    public static let combatStyle = Self(
        rawValue: "combatStyle", order: 61, affectsCellBuild: false
    )
}
