// One simulated rigid body: the inertial definition from Havok data and the state the
// integrator advances. Units are the engine's (Skyrim units, seconds, kg); metre fields
// convert once here by `NIFCollisionModel.havokToEngineScale`, inertia by its square.
// See docs/skyrim/physics/dynamic-bodies.md.

public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyFormatsMesh
public import OpenSkyGameData
public import simd

nonisolated extension simd_quatf {
    /// The no-rotation quaternion. `simd` supplies `matrix_identity_float4x4`
    /// but no quaternion equivalent, and a body placed by an unrotated
    /// reference needs one at every construction site.
    public static let identityRotation = simd_quatf(real: 1, imag: .zero)
}

/// One decoded shape kept in its original form, so a moving body can be handed
/// to the player capsule's narrowphase as an ordinary placed collision shape.
/// The transform is centre-of-mass-local; composing it with the body's world
/// pose gives the same matrix a static placement would carry.
nonisolated public struct DynamicBodyColliderShape: Sendable {
    public let transform: float4x4
    public let geometry: NIFCollisionGeometry
    public let material: FormID?
    /// The number `material` came from, which a trap tells its scripts.
    public var havokMaterial: UInt32?
}

/// Where a body last touched something, and that surface's `MATT`. Nil material: the
/// shape names none, such as the land, whose material comes from its texture.
nonisolated public struct DynamicSurfaceTouch: Equatable, Sendable {
    public let material: FormID?
    public let point: SIMD3<Float>

    public init(material: FormID?, point: SIMD3<Float>) {
        self.material = material
        self.point = point
    }
}

/// One thing a body touched in the last step, as a contact event reports it.
nonisolated public struct DynamicBodyTouch: Equatable, Sendable {
    public enum Struck: Hashable, Sendable {
        /// A static shape, by its placed reference.
        case shape(FormID)
        /// Another dynamic body.
        case body(ReferenceKey)
    }

    public let struck: Struck
    /// Which body of an object with several it is.
    public var part: Int?
    /// The fastest the two met along the contact normal in the step, units a second.
    public var speed: Float

    public init(struck: Struck, speed: Float, part: Int? = nil) {
        self.struck = struck
        self.part = part
        self.speed = speed
    }
}

/// A body's pose and motion. Position is the centre of mass, because that is
/// the point every impulse is measured against; `originPosition` recovers the
/// reference's own origin for rendering and for persistence.
nonisolated public struct DynamicBody: Sendable {
    /// Collision margin every contact sample carries on top of its volume's own
    /// skin. A hull vertex has no skin of its own, so without a margin a resting
    /// box would generate contacts only while already interpenetrating and would
    /// jitter between touching and free. Engine units.
    public static let contactMargin: Float = 1.5

    /// Session-stable identity, and the solver's iteration order: bodies step
    /// in ascending key so that two runs of the same scene produce the same
    /// trajectories.
    public let key: ReferenceKey
    /// The placed reference this body stands for, for query attribution.
    public let reference: FormID
    /// The cell whose record placed this reference. It remains authoritative
    /// for rebuilds and persistence even after the body crosses a boundary.
    public let placingCell: CellSceneLocation
    /// The cell containing the live origin. Exterior integration updates this
    /// at the end of every fixed step; interiors never re-bin.
    public var occupiedCell: CellSceneLocation
    public internal(set) var definition: DynamicBodyDefinition
    /// Which body of an object with joints this is; nil for an object that is one body.
    public internal(set) var part: DynamicBodyPart?
    /// A thrown debris piece, which stands for no reference.
    public internal(set) var isDebris = false
    public var position: SIMD3<Float>
    public var orientation: simd_quatf
    public var linearVelocity: SIMD3<Float> = .zero
    public var angularVelocity: SIMD3<Float> = .zero
    /// Multiplies the gravity of the definition: 0 for a body that Grab Actor holds up.
    public var gravityScale: Float = 1
    /// True once the body has been still long enough to stop being integrated.
    public var isSleeping = false
    /// The checks that say whether the body is still.
    var rest = BodyRest()
    /// The surface of the last contact, for the collision sound.
    public var lastSurface: DynamicSurfaceTouch?
    /// What the body touched in the last step it moved in, for physics damage.
    public var touches: [DynamicBodyTouch] = []
    /// True when the last step it moved in found a contact, with a body or with the world.
    public internal(set) var hasContacts = false
    /// The impulses of the last substep's contacts, to start the next one from.
    var warmImpulses: [DynamicWarmImpulse] = []

    public init(
        key: ReferenceKey,
        reference: FormID,
        cell: CellSceneLocation,
        definition: DynamicBodyDefinition,
        originPosition: SIMD3<Float>,
        orientation: simd_quatf
    ) {
        self.key = key
        self.reference = reference
        placingCell = cell
        occupiedCell = cell
        self.definition = definition
        self.orientation = orientation
        position = originPosition + orientation.act(definition.centerOfMass)
    }

    /// Where the reference's own origin sits, which is what a transform
    /// override records and what a draw call places the mesh by.
    public var originPosition: SIMD3<Float> {
        position - orientation.act(definition.centerOfMass)
    }

    /// The navmesh-cutting pieces where the body stands now.
    public var posedNavigationPieces: [NavigationObstaclePiece] {
        let frame = MatrixMath.translation(originPosition) * simd_float4x4(orientation)
        return definition.navigationPieces.map { piece in
            var posed = piece
            posed.transform = frame * piece.transform
            return posed
        }
    }

    /// World AABB of every volume at the current pose, inflated by the
    /// bounding-sphere radius so it stays valid through one step's rotation, and by
    /// the contact margin, so a sphere resting in its margin keeps its floor.
    public var worldBounds: ModelBounds {
        let extent = SIMD3<Float>(
            repeating: definition.boundingRadius + DynamicBody.contactMargin
        )
        return ModelBounds(min: position - extent, max: position + extent)
    }

    /// The box in world axes that just holds the volumes at the current pose.
    var shapeBounds: ModelBounds {
        definition.volumes
            .map { $0.bounds(at: position, turned: orientation) }
            .reduce(nil as ModelBounds?) { $0?.union($1) ?? $1 }
            ?? ModelBounds(min: position, max: position)
    }

    /// Pose as a matrix: the frame every centre-of-mass-local shape transform
    /// composes with to land in the world.
    public var worldMatrix: float4x4 {
        MatrixMath.translation(position) * float4x4(orientation)
    }

    /// The rigid transform from the built pose to the live one. The build bakes
    /// `T * R * S`, so `delta * baked` is the live matrix for every mesh. Nil when
    /// nothing moved, which keeps the renderer's map empty at rest.
    func instanceDelta(
        fromPlacedPosition placed: SIMD3<Float>,
        orientation placedOrientation: simd_quatf
    ) -> float4x4? {
        let origin = originPosition
        guard origin != placed || orientation != placedOrientation else { return nil }
        let rotation = orientation * placedOrientation.inverse
        return MatrixMath.translation(origin)
            * float4x4(rotation)
            * MatrixMath.translation(-placed)
    }

    /// The body's shapes as ordinary placed collision shapes at the current
    /// pose, so the player capsule, the interaction ray, and the shape sweeps
    /// see moving clutter through exactly the query they already use for the
    /// static world.
    public func placedShapes() -> [StaticCollisionShape] {
        let matrix = worldMatrix
        return definition.colliderShapes.compactMap { shape in
            let transform = matrix * shape.transform
            guard let local = NIFCollisionModel.bounds(of: shape.geometry) else { return nil }
            var placed = StaticCollisionShape(
                reference: reference,
                transform: transform,
                geometry: shape.geometry,
                bounds: local.transformed(by: transform),
                material: shape.material
            )
            placed.layer = definition.collisionLayer
            return placed
        }
    }

    /// Velocity of the material point currently at `worldPoint`.
    public func velocity(at worldPoint: SIMD3<Float>) -> SIMD3<Float> {
        linearVelocity + simd_cross(angularVelocity, worldPoint - position)
    }

    /// World-space inverse inertia, which is the body-local tensor rotated into
    /// the pose the impulse is applied at.
    public var worldInverseInertia: float3x3 {
        let rotation = float3x3(orientation)
        return rotation * definition.inverseInertia * rotation.transpose
    }

    /// Applies an impulse at a world point, waking the body. Kilogram engine
    /// units per second, the same units `linearVelocity` is in times the mass.
    /// `angularScale` scales only the turn, as `fExplosionForceMultAngular` does.
    public mutating func applyImpulse(
        _ impulse: SIMD3<Float>, at worldPoint: SIMD3<Float>, angularScale: Float = 1
    ) {
        guard
            impulse.isFiniteVector, simd_length_squared(impulse) > Float.ulpOfOne,
            !isAnchor else { return }
        wake()
        linearVelocity += impulse * definition.inverseMass
        angularVelocity += worldInverseInertia * simd_cross(worldPoint - position, impulse)
            * angularScale
    }

    /// Adds a turn alone, in kilogram square engine units per second, waking the body.
    public mutating func applyAngularImpulse(_ impulse: SIMD3<Float>) {
        guard impulse.isFiniteVector, simd_length_squared(impulse) > Float.ulpOfOne else {
            return
        }
        wake()
        angularVelocity += worldInverseInertia * impulse
    }

    /// The fixed end of a joint, which never moves.
    var isAnchor: Bool {
        part?.isAnchor == true
    }

    public mutating func wake() {
        guard !isAnchor else { return }
        isSleeping = false
        rest = BodyRest()
    }

    /// Contact samples of every volume, paired with the skin each carries.
    func contactSamples() -> [(point: SIMD3<Float>, radius: Float)] {
        definition.surfaceSamples.flatMap { samples in
            samples.points.map { (position + orientation.act($0), samples.radius) }
        }
    }

    /// How deep a world-space sphere sits inside this body, taking the deepest
    /// of its volumes. The normal points out of the body.
    public func penetration(of worldPoint: SIMD3<Float>, radius: Float) -> DynamicPenetration? {
        let inverse = orientation.inverse
        let local = inverse.act(worldPoint - position)
        var deepest: DynamicPenetration?
        for volume in definition.volumes {
            guard let hit = volume.penetration(of: local, radius: radius) else { continue }
            if hit.depth > (deepest?.depth ?? -.greatestFiniteMagnitude) {
                deepest = hit
            }
        }
        return deepest.map {
            DynamicPenetration(normal: orientation.act($0.normal), depth: $0.depth)
        }
    }
}
