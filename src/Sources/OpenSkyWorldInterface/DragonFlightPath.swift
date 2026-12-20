// The curve a flying dragon follows, and the clip that ends a flight. Pure.
// See docs/skyrim/world/dragon-flight.md#the-flight-path.

import Foundation
import simd

/// One Bezier curve over all of its control points, with a table of lengths along it.
nonisolated public struct DragonFlightPath: Equatable, Sendable {
    /// The most control points one curve takes.
    static let maximumPoints = 8
    /// The curve is measured at this many steps.
    static let sampleCount = 256

    public let controlPoints: [SIMD3<Float>]
    let samples: [SIMD3<Float>]
    /// The length of the curve up to each sample.
    let lengths: [Float]
    /// How far along the curve the dragon has flown.
    public var travelled: Float = 0

    /// A curve from `start` through a lead point `lead` units along `forward`, then
    /// through `waypoints`. The lead point makes the curve leave along the heading.
    public init(
        from start: SIMD3<Float>, forward: SIMD3<Float>, lead: Float,
        through waypoints: [SIMD3<Float>]
    ) {
        let ahead = start + Self.normalized(forward, or: SIMD3(1, 0, 0)) * max(lead, 0)
        controlPoints = Array(([start, ahead] + waypoints).prefix(Self.maximumPoints))
        var samples: [SIMD3<Float>] = []
        var lengths: [Float] = []
        samples.reserveCapacity(Self.sampleCount + 1)
        lengths.reserveCapacity(Self.sampleCount + 1)
        for index in 0 ... Self.sampleCount {
            let point = Self.point(
                on: controlPoints, at: Float(index) / Float(Self.sampleCount)
            )
            lengths
                .append((lengths.last ?? 0) + (samples.last.map { simd_distance($0, point) } ?? 0))
            samples.append(point)
        }
        self.samples = samples
        self.lengths = lengths
    }

    public var length: Float {
        lengths.last ?? 0
    }

    public var end: SIMD3<Float> {
        controlPoints.last ?? .zero
    }

    public var remaining: Float {
        max(length - travelled, 0)
    }

    /// The whole curve is flown: a path ends here, and an endless one takes new points.
    public var isUsedUp: Bool {
        travelled >= length
    }

    /// The point `distance` along the curve, held at its two ends.
    public func point(at distance: Float) -> SIMD3<Float> {
        let (index, share) = segment(at: distance)
        return simd_mix(samples[index], samples[index + 1], SIMD3(repeating: share))
    }

    /// The direction of the curve `distance` along it: the chord of its sample step.
    public func direction(at distance: Float) -> SIMD3<Float>? {
        let (index, _) = segment(at: distance)
        let chord = samples[index + 1] - samples[index]
        return simd_length(chord) > 0.0001 ? simd_normalize(chord) : nil
    }

    /// The sample step that holds `distance`, and the share of the step before it.
    private func segment(at distance: Float) -> (index: Int, share: Float) {
        let wanted = min(max(distance, 0), length)
        var low = 0
        var high = Self.sampleCount - 1
        while low < high {
            let middle = (low + high) / 2
            if lengths[middle + 1] < wanted {
                low = middle + 1
            } else {
                high = middle
            }
        }
        let span = lengths[low + 1] - lengths[low]
        return (low, span > 0.0001 ? (wanted - lengths[low]) / span : 0)
    }

    /// De Casteljau: the Bernstein-weighted point of a Bezier curve of any degree.
    static func point(on control: [SIMD3<Float>], at parameter: Float) -> SIMD3<Float> {
        var points = control
        while points.count > 1 {
            for index in 0 ..< points.count - 1 {
                points[index] = simd_mix(
                    points[index], points[index + 1], SIMD3(repeating: parameter)
                )
            }
            points.removeLast()
        }
        return points.first ?? .zero
    }

    static func normalized(_ vector: SIMD3<Float>, or fallback: SIMD3<Float>) -> SIMD3<Float> {
        simd_length(vector) > 0.0001 ? simd_normalize(vector) : fallback
    }
}

/// The clip the `ActionFlyStop` idle tree picks for a landing, and how far it carries
/// the dragon.
nonisolated public struct DragonLandingClip: Equatable, Sendable {
    /// The graph event that starts the clip.
    public let event: String
    /// The clip's whole root travel in its own frame: x right, y forward, z up.
    public let travel: SIMD3<Float>
    public let seconds: Float

    public init(event: String, travel: SIMD3<Float> = .zero, seconds: Float = 0) {
        self.event = event
        self.travel = travel
        self.seconds = seconds
    }

    /// Units per second over the ground: the flat travel divided by the clip length.
    public var flatSpeed: Float {
        seconds > 0.0001 ? simd_length(SIMD2(travel.x, travel.y)) / seconds : 0
    }

    /// Only a perch's own landing ends in a perch state of the graph, which seats the dragon;
    /// a hasty or default landing ends on the ground
    /// (docs/skyrim/world/dragon-flight.md#the-flight-path).
    public var endsOnPerch: Bool {
        event.lowercased().hasPrefix("flystopperch")
    }

    /// The travel of the vertical approach clips (right, forward, up).
    public static let verticalApproachTravel = SIMD3<Float>(0, 0, -2048)

    /// The travel the approach starts from. A touchdown clip with no travel, such as the
    /// tower touchdown, has no approach clip of its own, so the vertical approach applies.
    public var approachTravel: SIMD3<Float> {
        simd_length(travel) < 1 ? Self.verticalApproachTravel : travel
    }

    /// Where the clip must start so that it ends at `point` facing `yaw`, a walk yaw
    /// counter-clockwise from +X.
    public func approachPoint(to point: SIMD3<Float>, yaw: Float) -> SIMD3<Float> {
        point - worldTravel(yaw: yaw, of: approachTravel)
    }

    /// `travel` (right, forward, up) in the world for a body facing `yaw`.
    func worldTravel(yaw: Float, of travel: SIMD3<Float>) -> SIMD3<Float> {
        let forward = SIMD2(cos(yaw), sin(yaw))
        let right = SIMD2(sin(yaw), -cos(yaw))
        let flat = forward * travel.y + right * travel.x
        return SIMD3(flat.x, flat.y, travel.z)
    }
}
