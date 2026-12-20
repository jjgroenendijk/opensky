// One collision body of an obstacle reference, which cuts the navmesh under it
// (docs/skyrim/formats/navmesh.md#obstacle-references).

public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import simd

nonisolated public struct NavigationObstaclePiece: Equatable, Sendable {
    /// A piece is cut again once it moved this far, in game units, or turned this far.
    public static let recutDistance: Float = 5
    public static let recutAngle: Float = 5 * .pi / 180
    /// And at least this long after its last cut, in seconds.
    public static let recutSeconds: Float = 1
    /// Cuts reach the navmesh in batches at most this often, in seconds.
    public static let batchSeconds: Float = 0.5

    public let reference: FormID
    /// The body's shapes' bounds in the body's own frame, in game units.
    public let bounds: ModelBounds
    /// From the body's frame to the world.
    public var transform: simd_float4x4
    /// The NIF block the body is attached to, so a moving part can carry it.
    public let block: Int32

    public init(
        reference: FormID, bounds: ModelBounds, transform: simd_float4x4, block: Int32 = -1
    ) {
        self.reference = reference
        self.bounds = bounds
        self.transform = transform
        self.block = block
    }

    /// True when this piece moved or turned enough since `earlier` to be cut again.
    public func needsRecut(since earlier: NavigationObstaclePiece) -> Bool {
        let moved = transform.columns.3 - earlier.transform.columns.3
        guard simd_length(SIMD3(moved.x, moved.y, moved.z)) <= Self.recutDistance else {
            return true
        }
        let limit = cos(Self.recutAngle)
        let now = [transform.columns.0, transform.columns.1, transform.columns.2]
        let before = [
            earlier.transform.columns.0, earlier.transform.columns.1, earlier.transform.columns.2
        ]
        return zip(now, before).contains { current, old in
            let a = SIMD3(current.x, current.y, current.z)
            let b = SIMD3(old.x, old.y, old.z)
            guard simd_length(a) > 0, simd_length(b) > 0 else { return false }
            return simd_dot(simd_normalize(a), simd_normalize(b)) < limit
        }
    }
}
