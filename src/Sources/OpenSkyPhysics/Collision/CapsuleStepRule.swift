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
        feet: SIMD3<Float>, radius: Float
    ) -> Bool {
        guard
            contact.isSteep, !shape.isCharacterController, let point = contact.point,
            climbsUndersides || contact.normal.z >= -Self.level
        else { return false }
        if let material = shape.material, stairMaterials.contains(material) {
            return true
        }
        guard point.z - feet.z <= reach else { return false }
        return !probeHits(contact, on: shape, feet: feet, radius: radius)
    }

    /// The level probe outward from the body's axis, against the touched object alone.
    private func probeHits(
        _ contact: CapsuleCollisionContact, on shape: StaticCollisionShape,
        feet: SIMD3<Float>, radius: Float
    ) -> Bool {
        guard let point = contact.point else { return true }
        let away = SIMD3(point.x - feet.x, point.y - feet.y, 0)
        let distance = simd_length(away)
        guard distance > .ulpOfOne else { return true }
        let outward = away / distance
        let height = feet.z + probeHeight
        if let triangle = contact.triangle {
            let start = SIMD3(point.x, point.y, height)
            return CapsuleWorldCollider.touches(
                triangle, from: start, to: start + outward * Self.probeLength,
                radius: Self.probeRadius
            )
        }
        let start = SIMD3(feet.x, feet.y, height)
        return CapsuleWorldCollider.touches(
            shape, from: start, to: start + outward * (radius + Self.probeLength)
        )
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
