// The step rule: whether a contact steeper than the slope limit is a wall or a step the body
// climbs. See docs/skyrim/physics/ground-and-water-contact.md#steps.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import simd

nonisolated public struct CapsuleStepRule: Equatable, Sendable {
    /// The probe's height above the feet, which is the body's step height.
    public let probeHeight: Float
    /// A contact higher than this above the feet is a wall, except on a stair.
    public let reach: Float
    /// The `MATT` materials with the Stair flag, a step at any height.
    public let stairMaterials: Set<FormID>
    /// Whether the underside of a leaning face can be a step. The player's cannot.
    public let climbsUndersides: Bool

    /// The thin capsule cast at the touched triangle of a mesh: its radius, and how far it
    /// goes outward. The ray for any other shape goes as far past the body's radius.
    static let probeRadius: Float = 3.5
    static let probeLength: Float = 33.5
    /// A normal this near to level leans neither up nor down.
    static let level: Float = 1e-3
    /// A contact this near to the probe's origin lies at it.
    static let tipTolerance: Float = 0.02

    public init(
        probeHeight: Float, reach: Float, stairMaterials: Set<FormID> = [],
        climbsUndersides: Bool = false
    ) {
        self.probeHeight = probeHeight
        self.reach = reach
        self.stairMaterials = stairMaterials
        self.climbsUndersides = climbsUndersides
    }

    /// Whether `contact` of a body with its feet at `feet` is a step.
    func isStep(
        _ contact: CapsuleCollisionContact, on shape: StaticCollisionShape,
        feet: SIMD3<Float>, probe: StepProbeOrigin
    ) -> Bool {
        guard
            contact.isSteep, !shape.isCharacterController, let point = contact.point,
            climbsUndersides || contact.normal.z >= -Self.level
        else { return false }
        if let material = shape.material, stairMaterials.contains(material) {
            return true
        }
        guard point.z - feet.z <= reach else { return false }
        return !probeHits(contact, on: shape, feet: feet, probe: probe)
    }

    /// The level probe outward from the probe's origin, against the touched object alone.
    private func probeHits(
        _ contact: CapsuleCollisionContact, on shape: StaticCollisionShape,
        feet: SIMD3<Float>, probe: StepProbeOrigin
    ) -> Bool {
        guard let point = contact.point else { return true }
        let tip = feet + probe.tip(nearest: point - feet)
        var away = SIMD2(point.x - tip.x, point.y - tip.y)
        // A contact at the tip itself has no direction from it, so the probe goes into the
        // surface.
        if simd_length(away) <= Self.tipTolerance {
            away = -SIMD2(contact.normal.x, contact.normal.y)
        }
        let distance = simd_length(away)
        guard distance > .ulpOfOne else { return true }
        let outward = SIMD3(away / distance, 0)
        let height = tip.z - probe.levelHeight + probeHeight
        if let triangle = contact.triangle {
            let start = SIMD3(point.x, point.y, height)
            return CapsuleWorldCollider.touches(
                triangle, from: start, to: start + outward * Self.probeLength,
                radius: Self.probeRadius
            )
        }
        let start = SIMD3(tip.x, tip.y, height)
        return CapsuleWorldCollider.touches(
            shape, from: start, to: start + outward * (probe.radius + Self.probeLength)
        )
    }
}

/// Where the step rule's probe starts: on the axis of an upright body, or at the tip of a long
/// body that is nearer the contact.
nonisolated struct StepProbeOrigin: Equatable, Sendable {
    /// From the feet. The tips of a long body turn and tilt with it.
    let tips: [SIMD3<Float>]
    /// The part of the rule's probe height that a level body's tips hold already.
    let levelHeight: Float
    /// The body's radius, which the ray goes past.
    let radius: Float

    init(tips: [SIMD3<Float>], levelHeight: Float, radius: Float) {
        self.tips = tips
        self.levelHeight = levelHeight
        self.radius = radius
    }

    init(_ capsule: PlayerCapsule) {
        self.init(tips: [.zero], levelHeight: 0, radius: capsule.radius)
    }

    func tip(nearest point: SIMD3<Float>) -> SIMD3<Float> {
        tips.min { simd_distance_squared($0, point) < simd_distance_squared($1, point) } ?? .zero
    }
}

nonisolated extension CapsuleCollisionContact {
    /// Steeper than the slope limit, so the step rule decides what it is.
    public var isSteep: Bool {
        normal.z < cosf(MatrixMath.radians(fromDegrees: PhysicsStep.maximumSlopeDegrees))
    }

    /// The flat direction away from the surface; nil for a straight up or down normal.
    public var flatDirection: SIMD2<Float>? {
        let flat = SIMD2(normal.x, normal.y)
        let length = simd_length(flat)
        return length > 1e-4 ? flat / length : nil
    }

    /// How alike two flat directions of one face are.
    private static let sameFace: Float = 0.99

    /// The step contacts that lift the body and hold it up. A step triangle whose neighbour
    /// in the same face is a wall is a part of that wall.
    public static func steps(among contacts: [CapsuleCollisionContact])
        -> [CapsuleCollisionContact]
    {
        guard contacts.contains(where: \.isStep) else { return [] }
        let walls = contacts.filter { $0.isSteep && !$0.isStep }.compactMap(\.flatDirection)
        return contacts.filter { contact in
            guard contact.isStep, let direction = contact.flatDirection else { return false }
            return !walls.contains { simd_dot($0, direction) > Self.sameFace }
        }
    }
}
