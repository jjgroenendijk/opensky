// The sun direction the shadow views use: a copy that holds still for a moment while the camera
// does, so a still view's shadow edges do not creep (docs/skyrim/rendering/shadows.md#the-slices).

import simd

nonisolated public struct ShadowSunDirection: Sendable {
    /// Seconds of real time a copy lasts while the camera stands still.
    static let hold: Float = 0.1
    /// The camera stands still while it moves no more than this in a frame.
    static let stillDistance: Float = 0.01

    /// The copy the shadow views look along.
    public private(set) var current = SIMD3<Float>(0, 0, -1)
    private var camera = SIMD3<Float>(repeating: .infinity)
    private var age: Float = 0

    public init() {}

    public mutating func advance(seconds: Float) {
        age += max(seconds, 0)
    }

    /// The direction for this frame. Without a call to `advance` since the last copy no time
    /// has passed, so a render outside the frame loop always gets the true direction.
    @discardableResult
    public mutating func direction(
        of sun: SIMD3<Float>, camera position: SIMD3<Float>
    ) -> SIMD3<Float> {
        let isStill = simd_distance(position, camera) <= Self.stillDistance
        camera = position
        if isStill, age > 0, age <= Self.hold {
            return current
        }
        current = sun
        age = 0
        return sun
    }
}
