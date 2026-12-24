// A character longer than it is tall, such as a horse: a body capsule and two end capsules,
// sized from the skeleton's `BBX` bound. See docs/skyrim/physics/character-shapes.md.

import OpenSkyFormatsCore
import simd

nonisolated extension PlayerCapsule {
    /// The game's capsule for an upright body, from its skeleton's `BBX` half size; nil
    /// for a long body. The eye keeps the standard capsule's share of the height.
    public static func upright(halfExtents: SIMD3<Float>, scale: Float = 1) -> PlayerCapsule? {
        let size = halfExtents * (scale > 0 && scale.isFinite ? scale : 1)
        guard size.min() > 0, size.z >= max(size.x, size.y) else { return nil }
        let height = size.z * 2
        return PlayerCapsule(
            radius: (size.x + size.y) / 2, height: height,
            eyeHeight: height * standard.eyeHeight / standard.height
        )
    }
}

nonisolated public struct LongBodyShape: Equatable, Sendable {
    /// Along the model's long axis: true for +Y (forward), false for +X (right).
    public let isForwardLong: Bool
    /// From the centre to each end capsule's axis, along the long axis.
    public let endOffset: Float
    public let endRadius: Float
    /// The body capsule along the long axis: its radius, the height of its axis above the
    /// feet, and the half length of its segment.
    public let bodyRadius: Float
    public let bodyHeight: Float
    public let bodyHalfLength: Float
    /// The height of the step probe above the feet
    /// (docs/skyrim/physics/ground-and-water-contact.md#steps).
    public let stepProbeHeight: Float
    /// An edge higher than this above the feet is a wall: the step height plus a third,
    /// and the body radius.
    public var stepReach: Float {
        bodyRadius + (stepProbeHeight - bodyRadius) * 4 / 3
    }

    /// The half size the game uses for a skeleton without a `BBX` bound.
    public static let missingBoundHalfExtents = SIMD3<Float>(repeating: 25)

    /// Ends sit this far inside the long capsule's segment ends.
    public static let endInset: Float = 8
    /// Half the segment of an upright end capsule, which is nearly a sphere.
    static let endHalfSegment: Float = 1

    /// The game's step height at scale 1.
    public static let gameStepHeight: Float = 31

    /// Nil for an upright body, and for a long one thick enough for one capsule.
    /// `stepScale` scales the step height alone; nil uses `scale`.
    public init?(halfExtents: SIMD3<Float>, scale: Float = 1, stepScale: Float? = nil) {
        let factor: Float = scale > 0 && scale.isFinite ? scale : 1
        let size = halfExtents * factor
        let long = max(size.x, size.y)
        guard long > size.z, size.min() > 0 else { return nil }
        let other = min(size.x, size.y)
        let radius = min(other, size.z)
        let thickest = max(other, size.z)
        guard radius < 0.75 * thickest else { return nil }
        isForwardLong = size.y >= size.x
        endRadius = thickest - radius
        endOffset = max(long - radius - Self.endInset, 0)
        bodyRadius = radius
        bodyHeight = thickest - radius + thickest
        bodyHalfLength = max(long - radius, 0)
        stepProbeHeight = radius + Self.gameStepHeight * (stepScale ?? factor)
    }

    /// The size of the whole body, for a rule that asks for one height or radius.
    public var measures: PlayerCapsule {
        let standard = PlayerCapsule.standard
        let height = bodyHeight + bodyRadius
        return PlayerCapsule(
            radius: bodyRadius, height: height,
            eyeHeight: height * standard.eyeHeight / standard.height
        )
    }

    /// The two end capsules, front first, and the body capsule, turned and tilted to `axes`
    /// about the feet.
    func capsules(axes: BodyAxes) -> [BodyCapsule] {
        let along = isForwardLong ? axes.forward : axes.right
        let up = axes.up
        let ends = [endOffset, -endOffset].map { offset in
            let centre = up * endRadius + along * offset
            let half = up * Self.endHalfSegment
            return BodyCapsule(first: centre - half, second: centre + half, radius: endRadius)
        }
        let half = along * bodyHalfLength
        let middle = up * bodyHeight
        return ends + [
            BodyCapsule(first: middle + half, second: middle - half, radius: bodyRadius)
        ]
    }

    /// From the centre to the outer end of the body capsule, where the step probe starts.
    var tipOffset: Float {
        bodyHalfLength + bodyRadius
    }

    /// The step probe's origins: both tips, a body radius above the feet.
    func probe(axes: BodyAxes) -> StepProbeOrigin {
        let along = (isForwardLong ? axes.forward : axes.right) * tipOffset
        let raised = axes.up * bodyRadius
        return StepProbeOrigin(
            tips: [raised + along, raised - along], levelHeight: bodyRadius, radius: bodyRadius
        )
    }

    private func axis(yaw: Float) -> SIMD2<Float> {
        let forward = SIMD2<Float>(cosf(yaw), sinf(yaw))
        return isForwardLong ? forward : SIMD2(forward.y, -forward.x)
    }

    /// The feet of each end sphere's short capsule. `yaw` is counter-clockwise from +X.
    public func endFeet(at feet: SIMD3<Float>, yaw: Float, lift: Float) -> [SIMD3<Float>] {
        let axis = axis(yaw: yaw)
        return [1, -1].map { (side: Float) in
            let point = SIMD2(feet.x, feet.y) + axis * endOffset * side
            return SIMD3(point.x, point.y, feet.z + lift)
        }
    }

    /// The body capsule as a row of balls along its segment, no more than one radius apart,
    /// so a beam that passes between two of them still meets one.
    public func bodyBallFeet(at feet: SIMD3<Float>, yaw: Float) -> [SIMD3<Float>] {
        let axis = axis(yaw: yaw)
        let gaps = max(1, Int(ceilf(2 * bodyHalfLength / max(bodyRadius, 1))))
        return (0 ... gaps).map { index in
            let along = -bodyHalfLength + 2 * bodyHalfLength * Float(index) / Float(gaps)
            let point = SIMD2(feet.x, feet.y) + axis * along
            return SIMD3(point.x, point.y, feet.z + bodyHeight - bodyRadius)
        }
    }
}
