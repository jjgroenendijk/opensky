// Which landing or take-off clip a dragon uses: the first whose way stays above the stored
// maximum heights, or else the last, untested (docs/skyrim/world/dragon-landing.md).

import Foundation
import simd

nonisolated public struct DragonLandingClearance {
    /// The radius of an actor whose flight radius is unknown.
    public static let defaultRadius: Float = 35
    /// The sampling step of the stored maximum heights.
    static let sampleStep: Float = 128

    public let radius: Float
    /// Nil where nothing is stored, such as in an interior; such a point passes.
    public let maxHeight: (SIMD2<Float>) -> Float?

    public init(radius: Float, maxHeight: @escaping (SIMD2<Float>) -> Float?) {
        self.radius = radius > 0 ? radius : Self.defaultRadius
        self.maxHeight = maxHeight
    }

    /// The landing clip whose way from its approach point to `point` is clear. Nil only
    /// when there is no candidate.
    public func landing(
        _ candidates: [DragonLandingClip], at point: SIMD3<Float>, yaw: Float
    ) -> DragonLandingClip? {
        let tested = candidates.dropLast().first { isClearLanding($0, at: point, yaw: yaw) }
        return tested ?? candidates.last
    }

    /// The take-off clip whose way from `start` to its end is clear. A hover stop cuts back
    /// one radius only (docs/skyrim/world/dragon-landing.md#take-off).
    public func takeOff(
        _ candidates: [DragonLandingClip], from start: SIMD3<Float>, yaw: Float,
        hoverStop: Bool
    ) -> DragonLandingClip? {
        let tested = candidates.dropLast().first { clip in
            let travel = clip.worldTravel(yaw: yaw, of: clip.travel)
            guard simd_length(travel) > 0.0001 else { return true }
            let direction = simd_normalize(travel)
            let cutBack = hoverStop ? radius : cutBack(along: direction)
            return clears(from: start + direction * cutBack, to: start + travel, direction)
        }
        return tested ?? candidates.last
    }

    func isClearLanding(_ clip: DragonLandingClip, at point: SIMD3<Float>, yaw: Float) -> Bool {
        let start = clip.approachPoint(to: point, yaw: yaw)
        let direction = simd_normalize(point - start)
        return clears(from: start, to: point - direction * cutBack(along: direction), direction)
    }

    /// One radius, or two radii over the share of the way that goes up or down.
    private func cutBack(along direction: SIMD3<Float>) -> Float {
        abs(direction.z) > 0.0001 ? 2 * radius / abs(direction.z) : radius
    }

    /// The end point first, then a point every radius from the start.
    private func clears(
        from start: SIMD3<Float>, to end: SIMD3<Float>, _ direction: SIMD3<Float>
    ) -> Bool {
        guard clears(end) else { return false }
        let steps = Int((simd_distance(start, end) / radius).rounded(.down))
        return (0 ... steps).allSatisfy { clears(start + direction * (Float($0) * radius)) }
    }

    private func clears(_ point: SIMD3<Float>) -> Bool {
        point.z >= highest(around: point) + radius
    }

    /// The highest stored height in a square around `point` whose half size is the whole
    /// part of the radius rounded up to the sampling step. The fractions of `point` drop.
    func highest(around point: SIMD3<Float>) -> Float {
        let half = (radius.rounded(.towardZero) / Self.sampleStep).rounded(.up) * Self.sampleStep
        let centre = SIMD2(point.x, point.y).rounded(.towardZero)
        var highest = -Float.infinity
        for dx in stride(from: -half, through: half, by: Self.sampleStep) {
            for dy in stride(from: -half, through: half, by: Self.sampleStep) {
                if let height = maxHeight(centre + SIMD2(dx, dy)) {
                    highest = max(highest, height)
                }
            }
        }
        return highest
    }
}
