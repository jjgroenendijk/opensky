// The values the capsule narrowphase reports: one contact, one move result, and
// the world-space triangle both capsule and dynamic-body queries test against.

public import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import simd

nonisolated public struct CapsuleCollisionContact: Sendable {
    public let normal: SIMD3<Float>
    public let depth: Float
    /// The MATT material of the shape that produced this contact, so the surface
    /// underfoot can be named. Nil where the shape carries none.
    public let material: FormID?
    /// The placed reference whose shape this is, so a readout can name what blocks a walk.
    public let reference: FormID?
    /// Where the surface is touched, and the triangle when the shape is a triangle mesh. The
    /// step rule probes from them.
    public private(set) var point: SIMD3<Float>?
    private(set) var triangle: CollisionTriangle?
    /// The step rule found a step the body climbs, not a wall.
    public internal(set) var isStep = false

    public init(
        normal: SIMD3<Float>, depth: Float, material: FormID? = nil, reference: FormID? = nil
    ) {
        self.normal = normal
        self.depth = depth
        self.material = material
        self.reference = reference
    }

    /// The same contact with the place it touches.
    func touching(
        _ point: SIMD3<Float>, triangle: CollisionTriangle? = nil
    ) -> CapsuleCollisionContact {
        var copy = self
        copy.point = point
        copy.triangle = triangle
        return copy
    }

    /// The same contact attributed to a shape's material and reference. Narrowphase
    /// works in geometry and has no shape to ask, so both are attached once, where the
    /// shape is still in hand.
    /// A character controller's contact loses its vertical part, so it pushes only sideways.
    func naming(_ shape: StaticCollisionShape) -> CapsuleCollisionContact {
        var named = CapsuleCollisionContact(
            normal: shape.isCharacterController ? Self.flattened(normal) : normal,
            depth: depth, material: shape.material, reference: shape.reference
        )
        named.point = point
        // Only a mesh names the triangle it was touched on.
        if case .triangleSoup = shape.geometry {
            named.triangle = triangle
        }
        return named
    }

    /// `normal` with z set to 0 and made unit length again. A straight up or down normal has
    /// no side of its own, so it pushes along +x: a body on top of another slides off.
    static func flattened(_ normal: SIMD3<Float>) -> SIMD3<Float> {
        let flat = SIMD3(normal.x, normal.y, 0)
        let length = simd_length(flat)
        return length > 1e-4 ? flat / length : SIMD3(1, 0, 0)
    }
}

nonisolated public struct CapsuleMoveResult: Sendable {
    public let position: SIMD3<Float>
    public let contacts: [CapsuleCollisionContact]
    public let hasUnresolvedPenetration: Bool

    public init(
        position: SIMD3<Float>,
        contacts: [CapsuleCollisionContact],
        hasUnresolvedPenetration: Bool
    ) {
        self.position = position
        self.contacts = contacts
        self.hasUnresolvedPenetration = hasUnresolvedPenetration
    }
}

/// Three world-space points. The dynamic-body narrowphase runs the same closest-point
/// query against the same static geometry.
nonisolated public struct CollisionTriangle: Sendable {
    let first: SIMD3<Float>
    let second: SIMD3<Float>
    let third: SIMD3<Float>

    public init(first: SIMD3<Float>, second: SIMD3<Float>, third: SIMD3<Float>) {
        self.first = first
        self.second = second
        self.third = third
    }
}

/// What held a walk back in its last fixed step, for the movement readout.
nonisolated public enum WalkHold: Equatable, Sendable, CustomStringConvertible {
    /// The move left the border regions and was undone.
    case edge
    /// Terrain too steep to climb turned the move aside.
    case steepTerrain
    /// A collision shape stopped the move; the reference is nil for an actor's body.
    case shape(FormID?)

    public var description: String {
        switch self {
        case .edge: "edge"
        case .steepTerrain: "steep terrain"
        case let .shape(reference?): "shape of \(reference)"
        case .shape(nil): "shape without a reference"
        }
    }
}
