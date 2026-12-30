// A scripted move that runs when the game saves: its whole path and how far it is
// (docs/skyrim/scripting/papyrus-translation.md#a-move-in-a-save).

import Foundation
public import OpenSkyWorldState

nonisolated public struct SavedTranslation: WorldStateComponent, Sendable {
    /// One end of the path. Angles are Euler angles in radians.
    public struct End: Equatable, Sendable {
        public var position: SIMD3<Float>
        public var tangent: SIMD3<Float>
        public var rotation: SIMD3<Float>

        public init(
            position: SIMD3<Float>, tangent: SIMD3<Float> = .zero, rotation: SIMD3<Float>
        ) {
            self.position = position
            self.tangent = tangent
            self.rotation = rotation
        }
    }

    /// The raw values are the bytes in a save.
    public enum Turning: UInt8, Sendable {
        /// From the start to the target rotation along the move.
        case alongMove = 0
        /// Faces along the path, and takes the target rotation after the arrival.
        case facesPath
    }

    public var start: End
    public var target: End
    public var turning: Turning
    /// Units per second.
    public var speed: Float
    /// Radians per second; zero means no cap.
    public var maxRotationSpeed: Float
    /// The curve parameter from 0 to 1, not a distance.
    public var progress: Float
    /// The rotation the reference has now, which a cap holds back.
    public var rotation: SIMD3<Float>

    public static var componentKind: WorldStateComponentKind {
        .savedTranslation
    }

    /// A move that starts now.
    public init(
        from start: End, to target: End, turning: Turning = .alongMove, speed: Float,
        maxRotationSpeed: Float = 0
    ) {
        self.start = start
        self.target = target
        self.turning = turning
        self.speed = speed
        self.maxRotationSpeed = maxRotationSpeed
        progress = 0
        rotation = start.rotation
    }
}

nonisolated extension WorldStateComponentKind {
    /// A running scripted move. Keyed by the moving reference. A cell build does not
    /// read it: the renderer draws the move from the published poses.
    static let savedTranslation = Self(
        rawValue: "savedTranslation", order: 50, affectsCellBuild: false
    )
}
