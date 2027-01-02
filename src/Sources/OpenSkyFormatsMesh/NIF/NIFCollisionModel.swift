// Engine-facing collision values made from NIF bhk blocks. Disk refs, MOPP
// code, and compressed chunks stay behind this boundary.
// Layout and sources: docs/skyrim/formats/nif-collision.md.

import Foundation
public import OpenSkyFormatsCore
public import simd

nonisolated public struct NIFCollisionFilter: Equatable, Sendable, BitwiseCopyable {
    /// NifTools SkyrimLayer raw value.
    public let layer: UInt8
    /// NifTools CollisionFilterFlags: biped part + MOPP/no-collision/link bits.
    let flags: UInt8
    let group: UInt16

    /// nif.xml `CollisionFilterFlags` is a bitfield over one byte: bits 0-4 are
    /// a `BipedPart`, bit 5 is `MOPP Scaled`, bit 6 is `No Collision`, bit 7 is
    /// `Linked Group`.
    static let bipedPartMask: UInt8 = 0x1F
    static let noCollisionFlag: UInt8 = 0x40
    static let linkedGroupFlag: UInt8 = 0x80

    /// The layers nif.xml says the biped part field is meaningful on: "Used
    /// only if the Layer is 8 (or 32/33 for Skyrim and later)" — `SKYL_BIPED`,
    /// `SKYL_DEADBIP` and `SKYL_BIPED_NO_CC`.
    static let bipedLayers: Set<UInt8> = [8, 32, 33]

    var isPlayerSolid: Bool {
        // SkyrimLayer 12 = trigger, 15 = non-collidable.
        layer != 12 && layer != 15 && !hasNoCollision
    }

    /// The group whose bodies pass through each other; 0 without one, or when the
    /// `Linked Group` bit lets the group collide.
    public var separatingGroup: UInt16 {
        flags & Self.linkedGroupFlag != 0 ? 0 : group
    }

    var hasNoCollision: Bool {
        flags & Self.noCollisionFlag != 0
    }

    /// Which `BipedPart` this body is, or nil on a layer where the bits mean
    /// nothing. Not zero, because zero is `P_OTHER`, the neck.
    var bipedPart: UInt8? {
        Self.bipedLayers.contains(layer) ? flags & Self.bipedPartMask : nil
    }
}

/// Which collision-object class carried the body. Static world geometry hangs
/// off `bhkCollisionObject`; the per-bone bodies of a character skeleton hang
/// off `bhkBlendCollisionObject`, which inherits it and appends two blend-gain
/// floats this decoder does not read.
nonisolated public enum NIFCollisionCarrier: String, Sendable {
    case collisionObject = "bhkCollisionObject"
    case blendCollisionObject = "bhkBlendCollisionObject"
    /// A `bhkSimpleShapePhantom`: never solid and never simulated.
    case shapePhantom = "bhkSPCollisionObject"
}

nonisolated public struct NIFCollisionBody: Sendable {
    public let targetBlock: Int32
    /// Name of the target `NiAVObject`. On a character skeleton this is the
    /// bone the body belongs to, which is the only mapping the file carries
    /// between ragdoll bodies and the animation skeleton.
    public let targetName: String?
    /// Block index of the `bhkRigidBody`/`bhkRigidBodyT` itself, so a
    /// constraint's entity pointers can name the bodies they bind.
    public let bodyBlock: Int
    public let carrier: NIFCollisionCarrier
    public let collisionObjectFlags: UInt16
    public let worldFilter: NIFCollisionFilter
    public let rigidBodyFilter: NIFCollisionFilter
    /// NifTools hkResponseType raw values from bhkEntity + rigid-body CInfo.
    public let entityResponse: UInt8
    public let rigidBodyResponse: UInt8
    /// Mass, inertia, damping, friction, and motion classification.
    public let dynamics: NIFRigidBodyDynamics
    /// Joints this body names. A joint binds two bodies and both list it, so
    /// the same block appears twice in a model; `NIFCollisionModel.constraints`
    /// is the de-duplicated view.
    public let constraints: [NIFCollisionConstraint]
    /// nif.xml `Body Flags`: bit 1 means the body responds to wind.
    public let bodyFlags: UInt16
    /// Model-local target transform composed with bhkRigidBodyT transform.
    public let transform: float4x4
    public let shapes: [NIFCollisionShape]
    /// The outermost shape is a `bhkMoppBvTreeShape`, the search tree around a triangle mesh.
    public var isMeshTree = false

    public init(
        targetBlock: Int32, targetName: String?, bodyBlock: Int, carrier: NIFCollisionCarrier,
        collisionObjectFlags: UInt16, worldFilter: NIFCollisionFilter,
        rigidBodyFilter: NIFCollisionFilter, entityResponse: UInt8, rigidBodyResponse: UInt8,
        dynamics: NIFRigidBodyDynamics, constraints: [NIFCollisionConstraint], bodyFlags: UInt16,
        transform: float4x4, shapes: [NIFCollisionShape]
    ) {
        self.targetBlock = targetBlock
        self.targetName = targetName
        self.bodyBlock = bodyBlock
        self.carrier = carrier
        self.collisionObjectFlags = collisionObjectFlags
        self.worldFilter = worldFilter
        self.rigidBodyFilter = rigidBodyFilter
        self.entityResponse = entityResponse
        self.rigidBodyResponse = rigidBodyResponse
        self.dynamics = dynamics
        self.constraints = constraints
        self.bodyFlags = bodyFlags
        self.transform = transform
        self.shapes = shapes
    }

    /// Raw `hkMotionType` byte. `dynamics.motionSystem` names it.
    var motionSystem: UInt8 {
        dynamics.rawMotionSystem
    }

    /// Whether the game holds the body fixed, before the reference changes it. The layer
    /// decides for a body without mass
    /// (docs/skyrim/formats/nif-rigid-body.md#fixed-keyframed-or-moving).
    public var isFixed: Bool {
        guard carrier != .shapePhantom else { return false }
        if !dynamics.hasMass {
            if Self.keyframedLayers.contains(collisionLayer) { return false }
            if !Self.animatedLayers.contains(collisionLayer) { return true }
        }
        return dynamics.motionSystem == .fixed || dynamics.motionSystem == nil
    }

    /// `L_ANIMSTATIC` and `L_TRANSPARENT_SMALL_ANIM`, which keep the file's number.
    private static let animatedLayers: Set<UInt8> = [2, 28]
    /// `L_TRAP` and `L_WARD`.
    private static let keyframedLayers: Set<UInt8> = [14, 29]

    /// The Havok layer number of the body's own filter.
    public var collisionLayer: UInt8 {
        rigidBodyFilter.layer & 0x7F
    }

    public var isPlayerSolid: Bool {
        worldFilter.isPlayerSolid
            && rigidBodyFilter.isPlayerSolid
            && entityResponse == 1
            && rigidBodyResponse == 1
    }

    /// The layer of a shape phantom, the only kind of mesh body that sends trigger events.
    public var phantomLayer: UInt32? {
        carrier == .shapePhantom ? UInt32(worldFilter.layer) : nil
    }

    /// Which `BipedPart` this body is, from whichever of the two filters names a
    /// biped layer; nil outside a character. The two copies may disagree.
    public var bipedPart: UInt8? {
        worldFilter.bipedPart ?? rigidBodyFilter.bipedPart
    }

    /// Whether either filter switched this body's collision off outright.
    public var hasNoCollision: Bool {
        worldFilter.hasNoCollision || rigidBodyFilter.hasNoCollision
    }
}

nonisolated public struct NIFCollisionShape: Sendable {
    /// Body-local wrapper/chunk transform. Translation is in engine units.
    public let transform: float4x4
    public let geometry: NIFCollisionGeometry
    /// NifTools `SkyrimHavokMaterial`: the hash of the Creation Kit material
    /// name, left raw because only the plugin can resolve it. A block with
    /// several materials gives one shape per material.
    public let material: UInt32?
    /// The convex radius in engine units: a shell the shape keeps around its stored outline.
    public let convexRadius: Float
    /// The points a convex hull stores, before the shell grows them; empty for other shapes.
    public let storedPoints: [SIMD3<Float>]
    /// One value for each triangle of a compressed mesh; empty for any other shape.
    public var welding: [NIFTriangleWelding] = []

    public init(
        transform: float4x4,
        geometry: NIFCollisionGeometry,
        material: UInt32? = nil,
        convexRadius: Float = 0,
        storedPoints: [SIMD3<Float>] = []
    ) {
        self.transform = transform
        self.geometry = geometry
        self.material = material
        self.convexRadius = convexRadius
        self.storedPoints = storedPoints
    }
}

nonisolated public enum NIFCollisionGeometry: Sendable {
    /// Vertices are engine units; indices are validated triangle triples.
    case triangleSoup(vertices: [SIMD3<Float>], indices: [UInt32])
    /// Original convex points + derived hull connectivity. NIF stores points
    /// and plane normals without triangle faces; faces are clean engine data.
    case convexVertices(vertices: [SIMD3<Float>], hullIndices: [UInt32])
    case box(halfExtents: SIMD3<Float>)
    case sphere(radius: Float)
    case capsule(first: SIMD3<Float>, second: SIMD3<Float>, radius: Float)
}

nonisolated public struct NIFCollisionFailure: Equatable, Sendable {
    public let block: Int
    public let message: String

    public init(block: Int, message: String) {
        self.block = block
        self.message = message
    }
}

/// A hidden `CurrentPlane` shape, where a creek or waterfall current pushes
/// (docs/skyrim/physics/water-physics.md#current-planes).
nonisolated public struct NIFCurrentPlane: Equatable, Sendable {
    /// Model-local.
    public let transform: float4x4
    /// The shape's own bound radius, before `transform` scales it.
    public let boundRadius: Float

    public init(transform: float4x4, boundRadius: Float) {
        self.transform = transform
        self.boundRadius = boundRadius
    }

    /// `CurrentPlane` or `CurrentPlane:0`, in any case.
    public static func isCurrentPlane(_ name: String?) -> Bool {
        guard let name = name?.lowercased() else { return false }
        return name == "currentplane" || name.hasPrefix("currentplane:")
    }
}

nonisolated public struct NIFCollisionModel: Sendable {
    /// 64 Skyrim units/yard converted to units/metre. Community constant;
    /// verified against vanilla Whiterun render/collision bounds in 4.2 probe.
    public static let havokToEngineScale: Float = 69.99125

    public let bodies: [NIFCollisionBody]
    /// Reachable shape/data variants omitted from output, grouped by block type.
    public let unsupportedReachableBlocks: [String: Int]
    /// Per-root decode failures; other roots remain available.
    public let decodeFailures: [NIFCollisionFailure]
    public var currentPlanes: [NIFCurrentPlane] = []
    /// The root's `BSXFlags` 0x2, with which a static holds every body fixed.
    public var hasHavokFlag = false
    /// The block of the body on the root node, else on its first direct child that has one.
    /// When it moves, it moves the reference
    /// (docs/skyrim/physics/objects-with-several-bodies.md).
    public var leadingBody: Int?
    /// The block of the first body going down the node tree, whose mass limits a grab.
    public var firstBody: Int?
    /// The root's `BSXFlags` 0x8, which picks the spring of a magic hold.
    public var isComplex = false

    public init(
        bodies: [NIFCollisionBody], unsupportedReachableBlocks: [String: Int],
        decodeFailures: [NIFCollisionFailure]
    ) {
        self.bodies = bodies
        self.unsupportedReachableBlocks = unsupportedReachableBlocks
        self.decodeFailures = decodeFailures
        leadingBody = (bodies.first { $0.targetBlock == 0 } ?? bodies.first)?.bodyBlock
        firstBody = leadingBody
    }

    public var shapeCount: Int {
        bodies.reduce(0) { $0 + $1.shapes.count }
    }

    public var triangleCount: Int {
        bodies.reduce(0) { total, body in
            total + body.shapes.reduce(0) { shapeTotal, shape in
                guard case let .triangleSoup(_, indices) = shape.geometry else {
                    return shapeTotal
                }
                return shapeTotal + indices.count / 3
            }
        }
    }

    /// Havok material value -> how many decoded shapes name it. The probe's
    /// evidence that meshes carry materials at all, and that the values they
    /// carry are ones a MATT hashes to.
    public var shapeMaterials: [UInt32: Int] {
        bodies.reduce(into: [:]) { counts, body in
            for shape in body.shapes {
                guard let material = shape.material else { continue }
                counts[material, default: 0] += 1
            }
        }
    }

    public var filteredBodyCount: Int {
        bodies.count(where: { !$0.isPlayerSolid })
    }

    /// Every joint in the model, once. A joint binds two bodies and both of
    /// them list it, so the per-body arrays double-count.
    public var constraints: [NIFCollisionConstraint] {
        var seen: Set<SIMD2<Int>> = []
        return bodies.flatMap(\.constraints)
            .filter { seen.insert(SIMD2($0.block, $0.link)).inserted }
    }

    /// Rigid-body block index -> the name of the scene object it hangs off.
    /// On a character skeleton that is the bone name.
    var bodyNamesByBlock: [Int: String] {
        bodies.reduce(into: [:]) { names, body in
            names[body.bodyBlock] = body.targetName
        }
    }

    /// The two bone names a joint binds, nil where the end points outside the
    /// decoded bodies or at an unnamed node.
    func boneNames(
        of constraint: NIFCollisionConstraint
    ) -> (a: String?, b: String?) {
        let names = bodyNamesByBlock
        return (names[Int(constraint.entityA)], names[Int(constraint.entityB)])
    }

    /// Model-space AABB after composing scene-target, rigid-body, wrapper,
    /// and chunk transforms. Primitive bounds are exact before rotation and
    /// conservative after the final affine transform.
    public var bounds: ModelBounds? {
        var result: ModelBounds?
        for body in bodies {
            for shape in body.shapes {
                guard let local = Self.bounds(of: shape.geometry) else { continue }
                let transformed = local.transformed(by: body.transform * shape.transform)
                result = result.map { $0.union(transformed) } ?? transformed
            }
        }
        return result
    }

    /// Local-space AABB of one decoded shape. Internal because the dynamic body
    /// world needs the same box for a shape it moves every step.
    public static func bounds(of geometry: NIFCollisionGeometry) -> ModelBounds? {
        switch geometry {
        case let .triangleSoup(vertices, _), let .convexVertices(vertices, _):
            return ModelBounds.containing(vertices)
        case let .box(halfExtents):
            return ModelBounds(min: -halfExtents, max: halfExtents)
        case let .sphere(radius):
            return ModelBounds(
                min: SIMD3(repeating: -radius),
                max: SIMD3(repeating: radius)
            )
        case let .capsule(first, second, radius):
            let extent = SIMD3<Float>(repeating: radius)
            return ModelBounds(
                min: simd_min(first, second) - extent,
                max: simd_max(first, second) + extent
            )
        }
    }
}
