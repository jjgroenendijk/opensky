// Where a dragon starts the approach of a grab, and the land tests of its way.
// See docs/skyrim/world/dragon-grab.md#the-approach.

import Foundation
public import OpenSkyFormatsESM
import simd

/// What a FlightGrab procedure asks of its dragon.
nonisolated public struct PackageGrab: Equatable, Sendable {
    public let target: ReferenceKey
    /// The procedure's second input: no land test runs.
    public let skipsLandTests: Bool
    /// Tells one order from a later one for the same target.
    public let serial: Int

    public init(target: ReferenceKey, skipsLandTests: Bool = false, serial: Int = 0) {
        self.target = target
        self.skipsLandTests = skipsLandTests
        self.serial = serial
    }
}

/// Where the target of a grab is now.
nonisolated public struct DragonGrabTarget: Equatable, Sendable {
    public let feet: SIMD3<Float>
    /// The "fly grab" part of its body, or else its position.
    public let aim: SIMD3<Float>
    /// Dead, or in the essential down state.
    public let isDown: Bool

    public init(feet: SIMD3<Float>, aim: SIMD3<Float>, isDown: Bool = false) {
        self.feet = feet
        self.aim = aim
        self.isDown = isDown
    }
}

/// One clip of a flight sequence and its idle, whose conditions run again at the clip's turn.
nonisolated public struct DragonSequenceClip: Equatable, Sendable {
    public let clip: DragonLandingClip
    public let idle: ResolvedFormID

    public init(clip: DragonLandingClip, idle: ResolvedFormID) {
        self.clip = clip
        self.idle = idle
    }
}

/// The three clips of a grab. Their order in the idle tree gives each its role.
nonisolated public struct DragonGrabClips: Equatable, Sendable {
    public let approach: DragonSequenceClip
    public let action: DragonSequenceClip
    public let exit: DragonSequenceClip

    /// Nil with any other number of clips.
    public init?(_ clips: [DragonSequenceClip]) {
        guard clips.count == 3 else { return nil }
        approach = clips[0]
        action = clips[1]
        exit = clips[2]
    }

    /// A clip that still loads has no travel yet.
    var areLoaded: Bool {
        [approach, action].allSatisfy { simd_length($0.clip.travel) >= 1 }
    }
}

/// The path of a grab. It stays as it was planned, also when the target moves.
nonisolated public struct DragonGrabPlan: Equatable, Sendable {
    /// Where the approach clip starts, so that its own movement ends on the target.
    public let start: SIMD3<Float>
    public let aim: SIMD3<Float>
    /// The flat speed of the approach clip, which the dragon has at the end of the path.
    public let clipSpeed: Float

    public init(start: SIMD3<Float>, aim: SIMD3<Float>, clipSpeed: Float) {
        self.start = start
        self.aim = aim
        self.clipSpeed = clipSpeed
    }
}

/// A place and a walk yaw for the tweener of a grab's clips.
nonisolated public struct DragonGrabPlace: Equatable, Sendable {
    public let point: SIMD3<Float>
    public let yaw: Float

    /// The heading is the flat direction from the dragon, or its own when it is at the place.
    public init(point: SIMD3<Float>, from dragon: DragonFlightState) {
        self.point = point
        let flat = SIMD2(point.x - dragon.feet.x, point.y - dragon.feet.y)
        yaw = simd_length(flat) > DragonGrabRules.samePlace ? atan2(flat.y, flat.x) : dragon.yaw
    }

    public init(point: SIMD3<Float>, yaw: Float) {
        self.point = point
        self.yaw = yaw
    }
}

nonisolated public enum DragonGrabRules {
    static let samePlace: Float = 0.1

    static let directionCount = 6
    /// Ground this far above the aim or more stops the grab.
    static let groundAboveAim: Float = 35

    /// The nearest start point, measured flat, with a clear way; nil without one.
    public static func plan(
        from dragon: SIMD3<Float>, to aim: SIMD3<Float>, clips: DragonGrabClips,
        clearance: DragonLandingClearance, skipsLandTests: Bool = false
    ) -> DragonGrabPlan? {
        guard
            clips.areLoaded,
            skipsLandTests || clearance.highest(around: aim) < aim.z + groundAboveAim
        else { return nil }
        let straight = atan2(aim.y - dragon.y, aim.x - dragon.x)
        func flatDistance(_ start: SIMD3<Float>) -> Float {
            simd_distance(SIMD2(start.x, start.y), SIMD2(dragon.x, dragon.y))
        }
        let approach = clips.approach.clip
        let starts = (0 ..< directionCount).compactMap { index -> SIMD3<Float>? in
            let yaw = straight + Float(index) * 2 * .pi / Float(directionCount)
            let start = aim - approach.worldTravel(yaw: yaw, of: approach.travel)
            guard flatDistance(start) > 2 * clearance.radius else { return nil }
            let isClear = skipsLandTests || clearance.isClearGrab(
                from: start, aim: aim,
                end: aim + clips.action.clip.worldTravel(yaw: yaw, of: clips.action.clip.travel)
            )
            return isClear ? start : nil
        }
        return starts.min { flatDistance($0) < flatDistance($1) }
            .map { DragonGrabPlan(start: $0, aim: aim, clipSpeed: approach.flatSpeed) }
    }
}

nonisolated extension DragonLandingClearance {
    /// The way in ends two radii before the aim, and the way out starts two radii after it.
    func isClearGrab(from start: SIMD3<Float>, aim: SIMD3<Float>, end: SIMD3<Float>) -> Bool {
        let ways = [(start, aim, Float(0), 2 * radius), (aim, end, 2 * radius, 0)]
        return ways.allSatisfy { from, to, cutFront, cutBack in
            let length = simd_distance(from, to)
            guard length > cutFront + cutBack else { return true }
            let direction = (to - from) / length
            return clears(
                from: from + direction * cutFront, to: to - direction * cutBack, direction
            )
        }
    }
}
