// Which look target wins, the script look-away cycle, and the point on its path a
// walking actor looks at. See docs/skyrim/animation/head-tracking.md.

public import OpenSkyFormatsESM
import simd

/// What a script asked of one actor's head.
nonisolated public struct HeadScriptLook: Equatable, Sendable {
    /// The `SetLookAt` target, until `ClearLookAt`.
    public var target: ReferenceKey?
    /// `SetHeadTracking(false)`: the actor's head tracking does not run.
    public var isOff: Bool

    public static let none = HeadScriptLook()

    public init(target: ReferenceKey? = nil, isOff: Bool = false) {
        self.target = target
        self.isOff = isOff
    }
}

/// The path a walking actor follows: where it is, the points still ahead, and its speed.
nonisolated public struct HeadPathAhead: Equatable, Sendable {
    public var speed: Float
    /// The actor's feet first, then each waypoint it has not reached.
    public var points: [SIMD3<Float>]

    public init(speed: Float, points: [SIMD3<Float>]) {
        self.speed = speed
        self.points = points
    }
}

/// The look targets of one actor, strongest first: a warned stranger, dialogue,
/// script, then the default.
nonisolated public struct HeadLookTargets: Equatable, Sendable {
    public var warning: ReferenceKey?
    public var dialogue: ReferenceKey?
    public var script: ReferenceKey?
    public var fallback: ReferenceKey?

    public init(
        warning: ReferenceKey? = nil, dialogue: ReferenceKey? = nil,
        script: ReferenceKey? = nil, fallback: ReferenceKey? = nil
    ) {
        self.warning = warning
        self.dialogue = dialogue
        self.script = script
        self.fallback = fallback
    }

    /// The target that wins. `looksAway` is the script cycle's look-away phase, in which
    /// the default target wins over the script target when there is one.
    public func chosen(looksAway: Bool) -> ReferenceKey? {
        if let stronger = warning ?? dialogue {
            return stronger
        }
        guard let script else { return fallback }
        return looksAway ? fallback ?? script : script
    }
}

nonisolated extension HeadTrackingCore {
    /// Steps the script timer of an actor that looks at a script target. It starts at
    /// `stayOnScript`, counts down, and starts again once below `revertToScript`.
    /// Returns true while the actor looks away from the script target.
    public static func stepScriptTimer(
        _ timer: inout Float?, deltaTime: Float, settings: HeadTrackingSettings
    ) -> Bool {
        var next = (timer ?? settings.stayOnScript) - max(deltaTime, 0)
        if next < settings.revertToScript {
            next = settings.stayOnScript
        }
        timer = next
        return next < 0
    }

    /// How far along its path an actor at `speed` looks: where it is after
    /// `pathLookSeconds`, kept between the two distance settings.
    public static func pathLookDistance(speed: Float, settings: HeadTrackingSettings) -> Float {
        let upper = max(settings.pathLookMinimum, settings.pathLookMaximum)
        return min(max(speed * settings.pathLookSeconds, settings.pathLookMinimum), upper)
    }

    /// The point `path` gives a walking actor to look at, at feet height. A path shorter
    /// than the look distance gives its end, and one shorter than the smallest distance
    /// gives nothing.
    public static func pathLookPoint(
        _ path: HeadPathAhead, settings: HeadTrackingSettings
    ) -> SIMD3<Float>? {
        guard let start = path.points.first, path.points.count > 1 else { return nil }
        let wanted = pathLookDistance(speed: path.speed, settings: settings)
        var walked: Float = 0
        var from = start
        for point in path.points.dropFirst() {
            let leg = simd_distance(from, point)
            if walked + leg >= wanted, leg > 0 {
                return simd_mix(from, point, SIMD3(repeating: (wanted - walked) / leg))
            }
            walked += leg
            from = point
        }
        return walked >= settings.pathLookMinimum ? from : nil
    }
}
