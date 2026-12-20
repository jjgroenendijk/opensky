// Where the player stood just before they last moved from outside into an interior. The
// world map puts the player marker there indoors (docs/skyrim/ui/world-map.md#the-player-marker).

public import OpenSkyWorldState

nonisolated public struct LastExteriorPlace: WorldStateComponent, Sendable {
    /// The editor ID of the worldspace the player left, such as `WhiterunWorld`.
    public var worldspace: String
    public var position: SIMD3<Float>

    public static var componentKind: WorldStateComponentKind {
        .lastExteriorPlace
    }

    public init(worldspace: String, position: SIMD3<Float>) {
        self.worldspace = worldspace
        self.position = position
    }
}

nonisolated extension WorldStateComponentKind {
    public static let lastExteriorPlace = Self(
        rawValue: "lastExteriorPlace", order: 55, affectsCellBuild: false
    )
}
