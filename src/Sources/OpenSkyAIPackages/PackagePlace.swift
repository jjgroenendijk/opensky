// A package location resolved to a world point, and the reference it follows
// (docs/skyrim/formats/packages.md, docs/skyrim/ai/sandbox.md).

public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyWorldInterface

/// The reference a package place is near. The place moves with it.
nonisolated public struct PackagePlaceReference: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case actor
        case furniture
        /// One of the two plain markers of the game, `XMarker` and `XMarkerHeading`.
        case marker
        case other
    }

    public let key: ReferenceKey
    public let kind: Kind

    public init(key: ReferenceKey, kind: Kind) {
        self.key = key
        self.kind = kind
    }

    public static func isPlainMarker(base: FormID) -> Bool {
        InCellPoint.markerKinds[base.rawValue].map { $0 != .cocMarkerHeading } ?? false
    }
}

nonisolated public struct PackagePlace: Equatable, Sendable {
    public let point: SIMD3<Float>
    public let radius: Int32
    /// Nil for a place that is only a point, such as a cell or a package's start.
    public var reference: PackagePlaceReference?
    /// The cell or worldspace of a place that is only a point. Nil when it is not known.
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

extension PackageWorld {
    public func packageReferenceKind(_: ReferenceKey) -> PackagePlaceReference.Kind {
        .other
    }

    public func packageActorAwareness(
        of _: ReferenceKey, toward _: ReferenceKey
    ) -> AggroAwareness {
        .detected
    }

    public func packageNextPlace(after _: ReferenceKey) -> PackagePlaceStep? {
        nil
    }
}

/// Where a sandbox moves its centre next along the chain of links without a keyword.
nonisolated public struct PackagePlaceStep: Equatable, Sendable {
    public let reference: PackagePlaceReference
    public let point: SIMD3<Float>
    /// The patrol idle time (`XPRD`) of the reference before it, when that has one.
    public let seconds: Float?

    public init(reference: PackagePlaceReference, point: SIMD3<Float>, seconds: Float?) {
        self.reference = reference
        self.point = point
        self.seconds = seconds
    }
}
