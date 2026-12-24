public import OpenSkyFormatsESM
import OpenSkyWorldState
import simd

/// A Sky Marker: a point in the air, and its heading as a walk yaw, counter-clockwise
/// from +X (docs/skyrim/world/dragon-package-flight.md#in-the-air).
nonisolated public struct SkyMarker: Equatable, Sendable {
    public let point: SIMD3<Float>
    public let yaw: Float

    public init(point: SIMD3<Float>, yaw: Float) {
        self.point = point
        self.yaw = yaw
    }
}

/// What one marker of a patrol asks of the walk to it
/// (docs/skyrim/ai/velocity-obstacles.md#the-goal-circle).
nonisolated public struct PatrolMarker: Equatable, Sendable {
    public let point: SIMD3<Float>
    /// The marker's own radius; 0 uses the actor's default.
    public let radius: Float
    /// A heading marker or an idle marker.
    public let asksFacing: Bool
    /// The place of the earlier marker that the last one of a closed chain links to.
    public var leadsBackTo: SIMD3<Float>?

    public init(point: SIMD3<Float>, radius: Float, asksFacing: Bool) {
        self.point = point
        self.radius = radius
        self.asksFacing = asksFacing
    }
}

/// Where a flying actor's package sends it.
nonisolated public enum PackageFlightTarget: Equatable, Sendable {
    case point(SIMD3<Float>)
    /// Down: it lands, or leaves its perch, and then its package walks it.
    case ground
    /// The marker a patrol heads for, and the radius it counts as reached in.
    case skyMarker(SkyMarker, radius: Float)
    /// The furniture of a sit procedure, which for a dragon is a perch.
    case perch(ReferenceKey)
}
