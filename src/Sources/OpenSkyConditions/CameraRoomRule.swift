// The rays of the free-room and target-visible functions (515 to 518, 522, 523). See
// docs/skyrim/scripting/condition-functions.md#free-room-and-kill-cameras.

import simd

nonisolated public enum CameraRoomRule {
    /// `fVATSSmartCameraCheckHeight`: the rays start this far above the actor's position.
    public static let checkHeight: Float = 48
    public static let rayLength: Float = 10000
    /// The answer when the ray hits nothing.
    public static let noHit = Float.greatestFiniteMagnitude
    /// `fVATSSmartCameraCheckStepDistance`.
    static let stepDistance: Float = 64
    static let stepCount = 5
    /// A thing that blocks only the last part of the way to the target does not count.
    static let blockingShare: Float = 0.85
    /// How near an actor must stand to block the view.
    static let actorReach: Float = 256

    /// What a look from a spot along a unit direction meets first, in units.
    public struct Look: Sendable {
        public var world: Float?
        public var actor: Float?

        public init(world: Float? = nil, actor: Float? = nil) {
            self.world = world
            self.actor = actor
        }
    }

    /// `yaw` in radians, counter-clockwise from +X.
    public static func direction(
        of side: CameraRoomResolution.Side, yaw: Float
    ) -> SIMD3<Float> {
        let forward = SIMD3<Float>(cos(yaw), sin(yaw), 0)
        let right = SIMD3<Float>(sin(yaw), -cos(yaw), 0)
        return switch side {
        case .front: forward
        case .back: -forward
        case .right: right
        case .left: -right
        }
    }

    /// Steps to one side until a spot does not see `target`, and answers the last clear
    /// distance: 0, 64, 128, 192, 256, or 320.
    public static func visibleRoom(
        from eye: SIMD3<Float>, to target: SIMD3<Float>, along side: SIMD3<Float>,
        look: (_ spot: SIMD3<Float>, _ direction: SIMD3<Float>, _ length: Float) -> Look
    ) -> Float {
        var clear: Float = 0
        for step in 1 ... stepCount {
            let distance = Float(step) * stepDistance
            let spot = eye + side * distance
            let length = simd_distance(spot, target)
            guard length > 0 else { return distance }
            let found = look(spot, (target - spot) / length, length)
            let isBlocked = found.world.map { $0 < length * blockingShare } ?? false
                || found.actor.map { $0 < min(length * blockingShare, actorReach) } ?? false
            guard !isBlocked else { return clear }
            clear = distance
        }
        return clear
    }
}
