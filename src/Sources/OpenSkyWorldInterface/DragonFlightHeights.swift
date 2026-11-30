// The heights a dragon's flight reads under a point.

/// The ground height under a point, or nil where no ground is known.
public typealias DragonGroundHeight = (SIMD2<Float>) -> Float?

/// The heights a flight reads: the ground, and the worldspace's stored maximum heights.
nonisolated public struct DragonFlightHeights {
    public let ground: DragonGroundHeight
    /// Nil where nothing is stored, such as in an interior.
    public let maxHeight: DragonGroundHeight?

    public init(ground: @escaping DragonGroundHeight, maxHeight: DragonGroundHeight? = nil) {
        self.ground = ground
        self.maxHeight = maxHeight
    }
}
