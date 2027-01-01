// What the compass and the floating quest markers show, and what they need of one frame
// (docs/skyrim/ui/compass-markers.md).

/// Where everything the compass marks stands in one frame, but for the map markers.
nonisolated public struct CompassFrame: Equatable, Sendable {
    /// The player's feet, from which each heading and distance counts.
    public var player: SIMD3<Float>
    public var quests: [CompassQuestPoint]
    /// The members of the combat groups that fight the player, in group and member order.
    public var enemies: [SIMD3<Float>]
    /// `fHUDCompassLocationMaxDist`.
    public var locationReach: Float
    /// `iMapMarkerFadeStartDistance`.
    public var fadeDistance: Float

    public init(
        player: SIMD3<Float>, quests: [CompassQuestPoint] = [], enemies: [SIMD3<Float>] = [],
        locationReach: Float = 20000, fadeDistance: Float = 10000
    ) {
        self.player = player
        self.quests = quests
        self.enemies = enemies
        self.locationReach = locationReach
        self.fadeDistance = fadeDistance
    }
}

nonisolated public struct CompassQuestPoint: Equatable, Sendable {
    public let position: SIMD3<Float>
    public let isDoor: Bool
    /// The point of the floating marker; nil while the target is not loaded.
    public let floating: SIMD3<Float>?

    public init(position: SIMD3<Float>, isDoor: Bool = false, floating: SIMD3<Float>? = nil) {
        self.position = position
        self.isDoor = isDoor
        self.floating = floating
    }
}

nonisolated public enum HUDCompassMarkerKind: Equatable, Sendable {
    /// A map marker that is a travel target, with its `TNAM` type.
    case location(icon: UInt8)
    case quest
    case questDoor
    case enemy
    /// Any other map marker, with its `TNAM` type.
    case undiscovered(icon: UInt8)
    case playerSet
}

nonisolated public struct HUDCompassMarker: Equatable, Sendable {
    public let headingDegrees: Float
    public let opacityPercent: Float
    public let kind: HUDCompassMarkerKind
    public let scalePercent: Float

    public init(
        headingDegrees: Float,
        opacityPercent: Float = 100,
        kind: HUDCompassMarkerKind,
        scalePercent: Float = 100
    ) {
        self.headingDegrees = headingDegrees
        self.opacityPercent = opacityPercent
        self.kind = kind
        self.scalePercent = scalePercent
    }
}

/// One floating quest marker, at a point of the movie's stage in pixels.
nonisolated public struct HUDFloatingMarker: Equatable, Sendable {
    public let stagePoint: SIMD2<Float>
    public let opacityPercent: Float
    public let isDoor: Bool

    public init(stagePoint: SIMD2<Float>, opacityPercent: Float, isDoor: Bool) {
        self.stagePoint = stagePoint
        self.opacityPercent = opacityPercent
        self.isDoor = isDoor
    }
}
