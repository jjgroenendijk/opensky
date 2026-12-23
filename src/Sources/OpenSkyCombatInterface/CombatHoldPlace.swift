public import OpenSkyFormatsESM
import simd

/// Where a HoldPosition package keeps a fighter
/// (docs/skyrim/ai/hold-and-watch-procedures.md#holdposition).
nonisolated public struct CombatHoldPlace: Equatable, Sendable {
    public let package: FormID
    /// Nil when the reference of the place is gone.
    public let centre: SIMD3<Float>?
    /// The radius of the package's location input.
    public let radius: Float
    /// Nil for a place that is only a point.
    public let reference: ReferenceKey?
    /// Half the longer flat side of the fighter's bounds, scaled.
    public var actorRadius = Self.smallestActorRadius

    public static let smallestActorRadius: Float = 16

    public init(
        package: FormID, centre: SIMD3<Float>?, radius: Float, reference: ReferenceKey? = nil
    ) {
        self.package = package
        self.centre = centre
        self.radius = radius
        self.reference = reference
    }
}
