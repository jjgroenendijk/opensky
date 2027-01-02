// What a placed object gives a moving body: its shapes, mass, and placement.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyFormatsMesh
import OpenSkyGameData
public import simd

/// The unchanging half of a body: its collider, its inertia, and the material
/// constants the solver reads. One definition per placed reference, shared by
/// every step it lives through.
nonisolated public struct DynamicBodyDefinition: Sendable {
    /// Convex volumes in centre-of-mass-local space. More than one where the
    /// source `bhkRigidBody` carried several shapes.
    public let volumes: [DynamicCollisionVolume]
    /// The points each volume touches the static world with, index-aligned with `volumes`.
    let surfaceSamples: [DynamicSurfaceSamples]
    /// Faces and edges of each hull in `volumes`, index-aligned; nil for a radial volume.
    public let hullTopologies: [DynamicHullTopology?]
    /// The same shapes undigested, for queries that want placed geometry rather
    /// than a convex volume: the player capsule, the interaction ray, and the
    /// shape sweeps.
    public let colliderShapes: [DynamicBodyColliderShape]
    /// Kilograms; always positive and finite.
    public private(set) var mass: Float
    public private(set) var inverseMass: Float
    /// Body-local inverse inertia about the centre of mass, in 1/(kg unit^2).
    public private(set) var inverseInertia: float3x3
    /// Where the centre of mass sits relative to the reference's own origin, in
    /// engine units. Persisting a resting transform needs it, because the store
    /// records the origin and the solver tracks the centre of mass.
    public let centerOfMass: SIMD3<Float>
    /// Fraction of velocity shed per second.
    public private(set) var linearDamping: Float
    public private(set) var angularDamping: Float
    public private(set) var friction: Float
    public let restitution: Float
    public let gravityFactor: Float
    /// Engine units per second.
    public let maximumLinearSpeed: Float
    /// Radians per second.
    public let maximumAngularSpeed: Float
    /// The `MATT` of the first collider shape that names one.
    public var material: FormID? {
        colliderShapes.lazy.compactMap(\.material).first
    }

    /// Farthest surface point from the centre of mass, over every volume.
    public let boundingRadius: Float
    /// The heaviest body's SkyrimLayer, which sets how hard a push moves it.
    public let collisionLayer: UInt8
    /// The collision group the first body names; 0 gives each object a group of its own.
    public var collisionGroup: UInt16 = 0
    /// The motion number of the heaviest body (docs/skyrim/formats/nif-rigid-body.md).
    public var motionNumber = NIFRigidBodyDynamics.boxMotion
    /// The mean `MATT` `BNAM` of the shapes, times the share of a character's body part:
    /// 0 hangs in water, more floats, less sinks.
    public var buoyancy: Float = 0
    /// The bodies that cut the navmesh, in the frame of the reference's origin without its
    /// rotation (docs/skyrim/formats/navmesh.md#obstacle-references).
    public var navigationPieces: [NavigationObstaclePiece] = []

    /// The brake of the solver on this body while it is slow.
    public var slowBodyLevel = NIFSolverDeactivation.low
    /// The model has the "complex" bit, which picks the spring of a magic hold.
    public var isComplex = false
    /// The body keeps its pose behind a loading screen.
    public var skipsSettling = false
    /// False for a body that never comes to rest.
    public var mayRest = true

    /// Vanilla clutter leaves the velocity ceilings at Havok's defaults, which
    /// are large enough that a body accelerating unchecked between two walls
    /// could still tunnel. These are the ceilings a body is held to when its
    /// own are absent or implausible; both are generous next to anything a fall
    /// or a shove produces.
    public static let defaultMaximumLinearSpeed: Float = 8000
    public static let defaultMaximumAngularSpeed: Float = 40
    /// SkyrimLayer 4, `L_CLUTTER`.
    public static let clutterLayer: UInt8 = 4
    /// SkyrimLayer 5, `L_WEAPON`.
    public static let weaponLayer: UInt8 = 5

    private static func centerOfMass(
        of bodies: [NIFCollisionBody], scaling: float4x4, totalMass: Float
    ) -> SIMD3<Float> {
        bodies.reduce(into: .zero) { center, body in
            center += DynamicCollisionMath.transform(
                body.dynamics.centerOfMass, by: scaling * body.transform
            ) * (body.dynamics.mass / totalMass)
        }
    }

    /// One body per placed reference, at its XSCL scale, because a reference has one key,
    /// one placement and one `.transform`. Several `bhkRigidBody` blocks are welded: masses
    /// add, shapes join. Model space; nil when nothing has positive mass and convex volume.
    /// `forcesSimulation` simulates a keyframed or fixed body too, for `SetMotionType`.
    public init?(
        bodies: [NIFCollisionBody],
        referenceScale: Float,
        materials: MaterialTypeIndex? = nil,
        forcesSimulation: Bool = false
    ) {
        guard referenceScale > 0, referenceScale.isFinite else { return nil }
        let simulated = bodies.filter {
            forcesSimulation ? $0.dynamics.canBecomeDynamic : $0.dynamics.isSimulated
        }
        guard !simulated.isEmpty else { return nil }
        let scaling = MatrixMath.scale(uniform: referenceScale)
        let totalMass = simulated.reduce(0) { $0 + $1.dynamics.mass }
        guard totalMass > 0, totalMass.isFinite else { return nil }
        let center = Self.centerOfMass(of: simulated, scaling: scaling, totalMass: totalMass)
        guard center.isFiniteVector else { return nil }
        let collider = Self.collider(
            of: simulated, scaling: scaling, center: center, materials: materials
        )
        let placed = collider.volumes
        guard !placed.isEmpty else { return nil }
        let scale = NIFCollisionModel.havokToEngineScale * referenceScale
        // The heaviest body's material constants speak for the welded whole,
        // which is the least arbitrary choice available and matches the single-
        // body case exactly.
        let dominant = simulated.max { $0.dynamics.mass < $1.dynamics.mass }?.dynamics
            ?? simulated[0].dynamics
        volumes = placed
        surfaceSamples = collider.samples
        hullTopologies = placed.map(\.hullTopology)
        colliderShapes = collider.shapes
        centerOfMass = center
        mass = totalMass
        inverseMass = 1 / totalMass
        // A decoded tensor describes one body about its own centre. Welding
        // several moves that centre, so the union's box stands in instead;
        // a lone body keeps the tensor the file authored.
        inverseInertia = simulated.count == 1
            ? Self.resolvedInverseInertia(
                of: dominant, volumes: placed, mass: totalMass, scale: scale
            )
            : Self.boxInverseInertia(volumes: placed, mass: totalMass)
        linearDamping = Self.clampedDamping(dominant.linearDamping)
        angularDamping = Self.clampedDamping(dominant.angularDamping)
        friction = Self.clamped(dominant.friction, low: 0, high: 4, fallback: 0.5)
        restitution = Self.clamped(dominant.restitution, low: 0, high: 1, fallback: 0.2)
        gravityFactor = Self.clamped(dominant.gravityFactor, low: 0, high: 4, fallback: 1)
        maximumLinearSpeed = Self.clamped(
            dominant.maxLinearVelocity * scale,
            low: 1,
            high: Self.defaultMaximumLinearSpeed,
            fallback: Self.defaultMaximumLinearSpeed
        )
        maximumAngularSpeed = Self.clamped(
            dominant.maxAngularVelocity,
            low: 0.1,
            high: Self.defaultMaximumAngularSpeed,
            fallback: Self.defaultMaximumAngularSpeed
        )
        boundingRadius = placed.reduce(0) { max($0, $1.boundingRadius) }
        let heaviest = simulated.max { $0.dynamics.mass < $1.dynamics.mass } ?? simulated[0]
        collisionLayer = heaviest.rigidBodyFilter.layer
        slowBodyLevel = dominant.solverDeactivation ?? .off
        mayRest = dominant.mayRest
        motionNumber = dominant.movingMotionNumber
        collisionGroup = bodies.first?.rigidBodyFilter.separatingGroup ?? 0
        buoyancy = Self.buoyancy(
            of: collider.shapes, part: heaviest.bipedPart, materials: materials
        )
    }

    private static func buoyancy(
        of shapes: [DynamicBodyColliderShape], part: UInt8?, materials: MaterialTypeIndex?
    ) -> Float {
        guard let materials, !shapes.isEmpty else { return 0 }
        let mean = shapes.reduce(Float.zero) { sum, shape in
            sum + (shape.material.flatMap { materials.material($0)?.buoyancy } ?? 0)
        } / Float(shapes.count)
        return mean > 0 ? mean * WaterBuoyancy.share(ofPart: part) : mean
    }

    private struct Collider {
        let volumes: [DynamicCollisionVolume]
        let samples: [DynamicSurfaceSamples]
        let shapes: [DynamicBodyColliderShape]
    }

    /// Every simulated body's shapes as convex volumes and as placed geometry,
    /// both re-expressed against the welded centre of mass — which is the origin
    /// the solver integrates about. A shape that yields no convex volume is
    /// dropped from both, so the two stay index-aligned.
    private static func collider(
        of bodies: [NIFCollisionBody],
        scaling: float4x4,
        center: SIMD3<Float>,
        materials: MaterialTypeIndex?
    ) -> Collider {
        let recentre = MatrixMath.translation(-center)
        var volumes: [DynamicCollisionVolume] = []
        var shapes: [DynamicBodyColliderShape] = []
        var samples: [DynamicSurfaceSamples] = []
        for body in bodies {
            let transform = scaling * body.transform
            for shape in body.shapes {
                let matrix = recentre * transform * shape.transform
                guard
                    let volume = DynamicCollisionVolume.make(from: shape.geometry)?
                        .transformed(by: matrix)
                else { continue }
                volumes.append(volume)
                samples.append(
                    DynamicSurfaceSamples(core: shape, placedBy: matrix) ?? .init(of: volume)
                )
                shapes.append(DynamicBodyColliderShape(
                    transform: matrix,
                    geometry: shape.geometry,
                    material: shape.material
                        .flatMap { materials?.material(forHavokMaterial: $0) },
                    havokMaterial: shape.material
                ))
            }
        }
        return Collider(volumes: volumes, samples: samples, shapes: shapes)
    }

    /// A definition assembled directly, for tests and for the dropped-item path
    /// that has a shape and a mass but no decoded `bhkRigidBody` behind it.
    public init(
        volumes: [DynamicCollisionVolume],
        mass: Float,
        colliderShapes: [DynamicBodyColliderShape] = [],
        friction: Float = 0.5,
        restitution: Float = 0.2,
        damping: (linear: Float, angular: Float) = (0.1, 0.05),
        collisionLayer: UInt8 = Self.clutterLayer
    ) {
        self.collisionLayer = collisionLayer
        self.volumes = volumes
        surfaceSamples = volumes.map(DynamicSurfaceSamples.init(of:))
        hullTopologies = volumes.map(\.hullTopology)
        self.colliderShapes = colliderShapes
        self.mass = max(mass, .leastNormalMagnitude)
        inverseMass = 1 / self.mass
        inverseInertia = Self.boxInverseInertia(volumes: volumes, mass: self.mass)
        centerOfMass = .zero
        linearDamping = Self.clampedDamping(damping.linear)
        angularDamping = Self.clampedDamping(damping.angular)
        self.friction = friction
        self.restitution = restitution
        gravityFactor = 1
        maximumLinearSpeed = Self.defaultMaximumLinearSpeed
        maximumAngularSpeed = Self.defaultMaximumAngularSpeed
        boundingRadius = volumes.reduce(0) { max($0, $1.boundingRadius) }
    }

    /// The decoded tensor when it inverts cleanly, else the collider's box estimate. A
    /// singular or mis-scaled modded tensor would make a body spin without bound.
    private static func resolvedInverseInertia(
        of dynamics: NIFRigidBodyDynamics,
        volumes: [DynamicCollisionVolume],
        mass: Float,
        scale: Float
    ) -> float3x3 {
        let converted = dynamics.inertiaTensor * (scale * scale)
        let determinant = converted.determinant
        guard determinant.isFinite, abs(determinant) > 1e-6 else {
            return boxInverseInertia(volumes: volumes, mass: mass)
        }
        let inverse = converted.inverse
        let columns = [inverse.columns.0, inverse.columns.1, inverse.columns.2]
        guard columns.allSatisfy(\.isFiniteVector) else {
            return boxInverseInertia(volumes: volumes, mass: mass)
        }
        return inverse
    }

    /// Inverse inertia of a solid box with the collider's own extents, which is
    /// the standard stand-in when a body's authored tensor is unusable.
    private static func boxInverseInertia(
        volumes: [DynamicCollisionVolume],
        mass: Float
    ) -> float3x3 {
        var bounds: ModelBounds?
        for volume in volumes {
            let local = volume.localBounds
            bounds = bounds.map { $0.union(local) } ?? local
        }
        guard let bounds else { return float3x3(diagonal: SIMD3(repeating: 1 / mass)) }
        let extents = simd_max(bounds.max - bounds.min, SIMD3(repeating: 1))
        let squared = extents * extents
        let factor = mass / 12
        let diagonal = SIMD3<Float>(
            factor * (squared.y + squared.z),
            factor * (squared.x + squared.z),
            factor * (squared.x + squared.y)
        )
        return float3x3(diagonal: 1 / simd_max(diagonal, SIMD3(repeating: .leastNormalMagnitude)))
    }

    /// Changes what the game's code changes on a loaded body. The inertia stays.
    mutating func retune(
        mass: Float, friction: Float? = nil, linearDamping: Float? = nil,
        angularDamping: Float? = nil
    ) {
        self.mass = mass
        inverseMass = 1 / mass
        self.friction = friction ?? self.friction
        self.linearDamping = linearDamping ?? self.linearDamping
        self.angularDamping = angularDamping ?? self.angularDamping
    }

    /// Nothing the solver does moves the body any more.
    mutating func becomeImmovable() {
        inverseMass = 1e-12
        inverseInertia *= 1e-12
    }

    private static func clampedDamping(_ value: Float) -> Float {
        clamped(value, low: 0, high: 10, fallback: 0)
    }

    private static func clamped(
        _ value: Float,
        low: Float,
        high: Float,
        fallback: Float
    ) -> Float {
        guard value.isFinite else { return fallback }
        return min(max(value, low), high)
    }
}
