// A package location resolved to a world point, and the reference it follows
// (docs/skyrim/formats/packages.md, docs/skyrim/ai/sandbox.md).

public import OpenSkyFormatsESM
public import OpenSkyGameData

/// The reference a package place is near. The place moves with it.
nonisolated public struct PackagePlaceReference: Equatable, Sendable {
    public enum Kind: UInt8, CaseIterable, Sendable {
        case actor
        case furniture
        /// One of the two plain markers of the game, `XMarker` and `XMarkerHeading`.
        case marker
        case other

        /// The radius of a place near this reference when its own radius is 0
        /// (docs/skyrim/ai/find-procedure.md#where-it-looks).
        public var smallestRadius: Float {
            switch self {
            case .marker: 50
            case .furniture: 150
            case .actor, .other: 100
            }
        }
    }

    public let key: ReferenceKey
    public let kind: Kind
    /// The heading a walk to this reference ends with: that of a heading marker or an idle
    /// marker (docs/skyrim/ai/package-schedules.md#travel-arrival).
    public let endHeading: Float?

    public init(key: ReferenceKey, kind: Kind, endHeading: Float? = nil) {
        self.key = key
        self.kind = kind
        self.endHeading = endHeading
    }
}

nonisolated public struct PackagePlace: Equatable, Sendable {
    public let point: SIMD3<Float>
    public let radius: Int32
    /// Nil for a place that is only a point, such as a cell or a package's start.
    public var reference: PackagePlaceReference?
    /// The cell or worldspace of a place that is only a point, or of a reference outside
    /// the actor's own. Nil when it is not known.
    public var space: SceneSpace?

    public init(
        point: SIMD3<Float>, radius: Int32, reference: PackagePlaceReference? = nil,
        space: SceneSpace? = nil
    ) {
        self.point = point
        self.radius = radius
        self.reference = reference
        self.space = space
    }
}
