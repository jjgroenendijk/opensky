// How a loose body floats and drifts in water. Rules from the game's behaviour;
// see docs/skyrim/physics/water-physics.md#floating-bodies.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsMesh
import simd

nonisolated enum WaterBuoyancy {
    /// Bodies farther than this from the player do not float.
    static let playerRange: Float = 3213
    /// Bodies whose bottom is this far above the surface do not float.
    static let surfaceGate: Float = 48
    static let havokScale = NIFCollisionModel.havokToEngineScale
    /// Below this horizontal speed the water does not slow a body.
    static let horizontalDampingFloor: Float = 2 * havokScale
    /// Up to this fill, water that lifts a body does not slow it up and down while it moves
    /// slower than `verticalDampingFloor`, so it bobs at the surface.
    static let bobbingFill: Float = 1.2
    static let verticalDampingFloor: Float = havokScale
    /// A body this many times longer than it is thin is pushed away from its centre.
    static let longBodyRatio: Float = 1.5

    /// How deep a box is in water: 0 with a quarter of it under the surface, 1 at 85%.
    static func fill(bounds: ModelBounds, surface: Float) -> Float {
        let height = bounds.max.z - bounds.min.z
        guard height > 0 else { return surface >= bounds.min.z ? 1 : 0 }
        return (surface - (bounds.min.z + 0.25 * height)) / (0.6 * height)
    }

    /// The share of `buoyancy` that acts at `fill`: none up to half, then a ramp to full.
    static func lift(fill: Float, buoyancy: Float) -> Float {
        if fill <= 0.5 {
            return 0
        }
        if fill < 0.75 {
            return buoyancy * (fill - 0.5) * 4
        }
        return buoyancy
    }

    /// The share of its material's buoyancy that a character's body part has: the trunk
    /// floats, and the hands and feet sink. Nil is a body outside a character.
    static func share(ofPart part: UInt8?) -> Float {
        switch part {
        case 6, 7, 9, 10, 12, 13, 15, 16, 22: -0.3
        case 17, 18, 19, 20, 21: 0
        default: 1
        }
    }

    /// Whether the water slows the body's vertical speed. A body that floats at the surface
    /// and moves slowly keeps it.
    static func dampsVertically(fill: Float, buoyancy: Float, verticalSpeed: Float) -> Bool {
        !(fill > 0 && fill < bobbingFill && buoyancy > 0
            && abs(verticalSpeed) < verticalDampingFloor)
    }

    /// Where the push of a long body acts, from its centre of mass, or nil at the centre.
    /// It lies along the body's own axis with the number of the shortest world side.
    /// `size` holds the sides of the body's box in world axes.
    static func pushOffset(size: SIMD3<Float>, orientation: simd_quatf) -> SIMD3<Float>? {
        let shortest = size.min()
        guard shortest > 0, size.max() > longBodyRatio * shortest else { return nil }
        let number = (0 ..< 3).first { size[$0] == shortest } ?? 0
        var axis = SIMD3<Float>.zero
        axis[number] = -0.1 * size.max() / shortest * havokScale
        return orientation.act(axis)
    }

    /// One step of water on a body's velocity. The body already took the step's gravity.
    static func apply(
        to body: inout DynamicBody, immersion: WaterImmersion, step: WaterBodyStep, dt: Float
    ) {
        let fill = immersion.fill, current = immersion.current
        let buoyancy = body.definition.buoyancy
        guard fill > 0 else { return }
        let push = -step.gravity * lift(fill: fill, buoyancy: buoyancy) * dt
        body.linearVelocity += push - step.gravity * dt
        if
            step.isFree, buoyancy > 0, fill > 0.5, fill <= 0.75,
            let offset = pushOffset(size: immersion.size, orientation: body.orientation)
        {
            body.angularVelocity += body.worldInverseInertia
                * simd_cross(offset, push * body.definition.mass)
        }
        if dampsVertically(fill: fill, buoyancy: buoyancy, verticalSpeed: step.verticalSpeed) {
            body.linearVelocity.z *= exp(-4 * dt)
        }
        let flat = SIMD2(body.linearVelocity.x, body.linearVelocity.y)
        if simd_length(flat) > horizontalDampingFloor {
            let damped = flat * exp(-2 * dt)
            body.linearVelocity.x = damped.x
            body.linearVelocity.y = damped.y
        }
        body.angularVelocity *= exp(-0.75 * dt)
        for axis in 0 ..< 3 where current[axis] != 0 {
            body.linearVelocity[axis] += (current[axis] - body.linearVelocity[axis]) * dt
        }
    }
}

/// How deep a body sits, and the current there in game units per second.
nonisolated struct WaterImmersion: Equatable, Sendable {
    var fill: Float
    var current: SIMD3<Float>
    /// The sides of the body's box in world axes.
    var size: SIMD3<Float> = .one
}

/// What else decides the water's push on one body in one step.
nonisolated struct WaterBodyStep: Equatable, Sendable {
    /// The acceleration the body already took this step.
    var gravity: SIMD3<Float>
    /// The vertical speed before this step's forces.
    var verticalSpeed: Float
    /// No joint holds the body and it touches nothing.
    var isFree: Bool
}

/// What the body solver needs to float bodies.
nonisolated public struct DynamicWaterWorld {
    public let sample: (SIMD3<Float>) -> WaterReading?
    /// Where the player is; bodies far from it do not float.
    public let player: SIMD3<Float>?

    public init(sample: @escaping (SIMD3<Float>) -> WaterReading?, player: SIMD3<Float>?) {
        self.sample = sample
        self.player = player
    }

    /// The fill and current a body is in, or nil when it does not float now.
    func immersion(of body: DynamicBody) -> WaterImmersion? {
        if let player, simd_distance(player, body.position) > WaterBuoyancy.playerRange {
            return nil
        }
        let bounds = body.shapeBounds
        let probe = SIMD3(body.position.x, body.position.y, bounds.min.z)
        guard
            let water = sample(probe),
            bounds.min.z <= water.surface + WaterBuoyancy.surfaceGate
        else { return nil }
        let fill = WaterBuoyancy.fill(bounds: bounds, surface: water.surface)
        return fill > 0 ? WaterImmersion(
            fill: fill, current: water.current, size: bounds.max - bounds.min
        ) : nil
    }
}
