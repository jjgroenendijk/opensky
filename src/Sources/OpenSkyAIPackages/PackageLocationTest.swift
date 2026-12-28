// Whether an actor stands in a location input of its package, for `GetWithinPackageLocation`
// (docs/skyrim/scripting/condition-functions-world.md#packages).

public import OpenSkyFormatsESM
public import OpenSkyWorldInterface
import simd

nonisolated public enum PackageLocationTest {
    /// The smallest radius for an actor near a reference, and the smallest height limit.
    private static let smallestReach: Float = 100

    /// `place` is what `location` resolves to, in the space of the actor at `feet`.
    public static func holds(
        _ feet: SIMD3<Float>, location: Package.Location, place: PackagePlace
    ) -> Bool {
        let radius = Float(max(0, location.radius))
        let reach = switch location.kind {
        case .nearPackageStart, .nearEditorLocation: radius
        default: max(radius, smallestReach)
        }
        let offset = feet - place.point
        return simd_length(SIMD2(offset.x, offset.y)) <= reach
            && abs(offset.z) <= max(radius, smallestReach)
    }
}
