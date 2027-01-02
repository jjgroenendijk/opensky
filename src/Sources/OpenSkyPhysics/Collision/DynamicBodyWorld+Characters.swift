// How moving bodies meet a character's capsule, as the game's character controller
// handles a touching body by its layer and mass. See docs/skyrim/physics/dynamic-bodies.md.

public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
import simd

nonisolated extension DynamicBodyDefinition {
    /// SkyrimLayer 19, `L_DEBRIS_SMALL`.
    public static let smallDebrisLayer: UInt8 = 19

    /// Small debris and characters do not touch at all.
    public var meetsCharacters: Bool {
        collisionLayer != Self.smallDebrisLayer
    }

    /// Clutter, weapons, and projectiles under 95 kg neither block nor push a character:
    /// it walks through them and only its own push moves them.
    public var blocksCharacters: Bool {
        let light = (4 ... 6).contains(collisionLayer) && mass < PlayerPushFactor.heaviest
        return !light && meetsCharacters
    }

    /// A blocking body moves the character it touches by its own velocity, except a
    /// prop (layer 10), which only blocks.
    public var carriesCharacters: Bool {
        blocksCharacters && collisionLayer != PlayerPushFactor.propsLayer
    }
}

nonisolated extension DynamicBodyWorld {
    /// The shapes a character's capsule collides with: every body but light clutter.
    public func characterShapes(overlapping bounds: ModelBounds) -> [StaticCollisionShape] {
        bodies.filter { $0.definition.blocksCharacters && $0.worldBounds.overlaps(bounds) }
            .flatMap { $0.placedShapes() }
            .filter { $0.bounds.overlaps(bounds) }
    }

    /// The velocity a carrying body gives a capsule that stands on it or that it walks
    /// into: all of a supporting body's velocity, and the part of another one's that
    /// moves toward the capsule. Zero when nothing carries it.
    public func characterCarry(
        capsule: PlayerCapsule, feetPosition: SIMD3<Float>
    ) -> SIMD3<Float> {
        var carry = SIMD3<Float>.zero
        for body in bodies where body.definition.carriesCharacters && !body.isSleeping {
            guard let contact = Self.contact(of: body, capsule: capsule, feet: feetPosition)
            else { continue }
            let velocity = body.velocity(at: contact.point)
            if contact.normal.z >= Self.walkable {
                carry = velocity
            } else {
                let push = simd_dot(velocity, contact.normal)
                if push > simd_dot(carry, contact.normal) {
                    carry += contact.normal * (push - simd_dot(carry, contact.normal))
                }
            }
        }
        return carry
    }

    /// Whether a capsule stands on the body of `key`, or on one `part` of it, and the body
    /// carries it.
    public func carries(
        capsule: PlayerCapsule, feetPosition: SIMD3<Float>, on key: ReferenceKey,
        part: Int? = nil
    ) -> Bool {
        guard
            let carrier = body(for: key, part: part), carrier.definition.carriesCharacters,
            let contact = Self.contact(of: carrier, capsule: capsule, feet: feetPosition)
        else { return false }
        return contact.normal.z >= Self.walkable
    }

    /// The least upward part of a normal a capsule stands on.
    private static var walkable: Float {
        cosf(MatrixMath.radians(fromDegrees: PhysicsStep.maximumSlopeDegrees))
    }

    /// Where `body` touches a capsule, and the way from the body to it.
    private static func contact(
        of body: DynamicBody, capsule: PlayerCapsule, feet: SIMD3<Float>
    ) -> (point: SIMD3<Float>, normal: SIMD3<Float>)? {
        let reach = capsule.radius + DynamicBody.contactMargin * 2
        let segment = (
            feet + SIMD3<Float>(0, 0, capsule.radius),
            feet + SIMD3<Float>(0, 0, capsule.height - capsule.radius)
        )
        let axis = DynamicCollisionMath.closestPoint(onSegment: segment, to: body.position)
        return body.penetration(of: axis, radius: reach).map {
            (axis - $0.normal * (reach - $0.depth), $0.normal)
        }
    }
}
