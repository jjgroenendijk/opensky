// The script look-away cycle, and the point on its path a walking actor looks at. See
// docs/skyrim/animation/head-tracking.md.

import OpenSkyGameData
import simd

/// The path a walking actor follows: where it is, and the points still ahead.
nonisolated public struct HeadPathAhead: Equatable, Sendable {
    /// The actor's feet first, then each waypoint it has not reached.
    public var points: [SIMD3<Float>]

    public init(points: [SIMD3<Float>]) {
        self.points = points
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

    /// A short body counts as this long.
    static let smallestBodyLength: Float = 32

    /// The point `path` gives an actor that really moves at `speed`, at feet height. A path
    /// shorter than the look distance gives its end, and one shorter than the smallest
    /// distance gives nothing.
    static func pathLookPoint(
        _ path: HeadPathAhead, speed: Float, bodyLength: Float, settings: HeadTrackingSettings
    ) -> SIMD3<Float>? {
        guard let start = path.points.first, path.points.count > 1 else { return nil }
        let smallest = settings.ini.pathLookMinimum + max(bodyLength, smallestBodyLength)
        let wanted = min(
            max(speed * settings.ini.pathLookSeconds, smallest),
            max(smallest, settings.ini.pathLookMaximum)
        )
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
        return walked >= smallest ? from : nil
    }
}
