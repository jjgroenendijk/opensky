// One rigid body of a corpse or an object while its model is not loaded, and in a save.

/// The pose of a body in world space, and its speeds while it is awake.
nonisolated public struct SavedBody: Equatable, Sendable {
    public struct Speeds: Equatable, Sendable {
        public var linear: SIMD3<Float>
        public var angular: SIMD3<Float>

        public init(linear: SIMD3<Float>, angular: SIMD3<Float>) {
            self.linear = linear
            self.angular = angular
        }
    }

    public var position: SIMD3<Float>
    /// A quaternion: the imaginary part, then the real one.
    public var rotation: SIMD4<Float>
    /// Nil at rest.
    public var speeds: Speeds?

    public init(position: SIMD3<Float>, rotation: SIMD4<Float>, speeds: Speeds?) {
        self.position = position
        self.rotation = rotation
        self.speeds = speeds
    }
}
