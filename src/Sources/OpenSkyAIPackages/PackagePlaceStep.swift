// The markers a package place may stand at, and the chain of references a sandbox's centre
// moves along (docs/skyrim/ai/sandbox.md).

public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
public import OpenSkyWorldInterface

extension PackagePlaceReference {
    public static func isPlainMarker(base: FormID) -> Bool {
        InCellPoint.markerKinds[base.rawValue].map { $0 != .cocMarkerHeading } ?? false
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
