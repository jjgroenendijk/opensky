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

/// Where a flying actor's package sends it.
nonisolated public enum PackageFlightTarget: Equatable, Sendable {
    case point(SIMD3<Float>)
    /// The marker a patrol heads for, and the radius it counts as reached in.
    case skyMarker(SkyMarker, radius: Float)
    /// The furniture of a sit procedure, which for a dragon is a perch.
    case perch(ReferenceKey)
}
