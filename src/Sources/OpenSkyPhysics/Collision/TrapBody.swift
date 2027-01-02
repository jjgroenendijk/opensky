// One body of a trap as it stands this frame, and where a character touches it.
// See docs/skyrim/physics/traps.md#trap-contact.

import OpenSkyFormatsMesh
import simd

/// One shape part of a trap body, with the Havok material number a script gets; 0 is none.
nonisolated public struct TrapBodyShape: Sendable {
    public let shape: StaticCollisionShape
    public let material: Int32

    public init(shape: StaticCollisionShape, material: Int32) {
        self.shape = shape
        self.material = material
    }
}

nonisolated public struct TrapBody: Sendable {
    public struct Touch: Equatable, Sendable {
        public let position: SIMD3<Float>
        public let material: Int32
    }

    /// The motion number of a volume without a solid body.
    public static let volumeMotion: Int32 = 0
    /// `L_TRAP` and the gas and cloud layer, the only ones that hit.
    public static let layers: Set<UInt8> = [14, 16]

    /// The shapes where the body is now.
    public let shapes: [TrapBodyShape]
    public let centerOfMass: SIMD3<Float>
    /// Units per second. Nil for a held body: its centre of mass tells its speed.
    public let velocity: SIMD3<Float>?
    public let motionNumber: Int32

    public init(
        shapes: [TrapBodyShape], centerOfMass: SIMD3<Float>, velocity: SIMD3<Float>? = nil,
        motionNumber: Int32
    ) {
        self.shapes = shapes
        self.centerOfMass = centerOfMass
        self.velocity = velocity
        self.motionNumber = motionNumber
    }

    /// The deepest point at which a character that stands at `feet` touches the body.
    public func touch(by capsule: PlayerCapsule, feet: SIMD3<Float>) -> Touch? {
        let collider = CapsuleWorldCollider(capsule: capsule)
        let reach = collider.contactBounds(at: feet)
        var deepest: (depth: Float, touch: Touch)?
        for part in shapes where part.shape.bounds.overlaps(reach) {
            let contacts = collider.contacts(at: feet, motion: .zero, shapes: [part.shape])
            for contact in contacts where contact.depth > deepest?.depth ?? -.infinity {
                guard let point = contact.point else { continue }
                deepest = (contact.depth, Touch(position: point, material: part.material))
            }
        }
        return deepest?.touch
    }
}

nonisolated extension DynamicBody {
    /// The simulated body as a trap, or nil on a layer that never hits.
    public var trapBody: TrapBody? {
        guard TrapBody.layers.contains(definition.collisionLayer & 0x7F) else { return nil }
        let matrix = worldMatrix
        let shapes = definition.colliderShapes.flatMap { shape in
            StaticCollisionShape.placed(
                reference: reference, transform: matrix * shape.transform,
                geometry: shape.geometry
            ).map {
                TrapBodyShape(
                    shape: $0, material: Int32(bitPattern: shape.havokMaterial ?? 0)
                )
            }
        }
        return TrapBody(
            shapes: shapes, centerOfMass: position, velocity: linearVelocity,
            motionNumber: definition.motionNumber
        )
    }
}
