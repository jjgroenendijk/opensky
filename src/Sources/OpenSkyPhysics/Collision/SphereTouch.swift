// Where a sphere that moves along a line first touches one placed shape. It steps by the
// free distance, so the touch point is exact, also at the edge of a box or a hull.

import OpenSkyFormatsCore
import OpenSkyFormatsMesh
import simd

nonisolated extension StaticCollisionShape {
    /// The layers the crosshair's fuzzy test leaves out: static, terrain, ground, portal
    /// (docs/skyrim/world/activation-pick.md).
    private static let sceneryLayers: Set<UInt8> = [1, 13, 17, 18]
    /// The layers a path's ground ray hits: no layer, static, moving static, transparent, tree,
    /// water, terrain, ground, large debris, small transparent, invisible wall, small moving
    /// transparent, collision box (docs/skyrim/ai/navigation-off-mesh.md#joining-the-navmesh).
    private static let pathRayLayers: Set<UInt8> = [0, 1, 2, 3, 9, 11, 13, 17, 20, 26, 27, 28, 35]
    /// The layers the search for an ash pile's ground stops at: static, water, terrain, ground,
    /// invisible wall (docs/skyrim/scripting/papyrus-activation.md).
    private static let pileGroundLayers: Set<UInt8> = [1, 11, 13, 17, 27]
    /// The layers that keep a rider in the saddle: static, moving static, transparent, tree,
    /// terrain, ground, small transparent, invisible wall, small moving transparent, stair helper
    /// (docs/skyrim/world/riding.md#the-test-before-the-player-gets-off).
    private static let dismountLayers: Set<UInt8> = [1, 2, 3, 9, 13, 17, 26, 27, 28, 31]
    /// The layers a ray down from a rider of a flying mount stops at.
    private static let flyingDismountGroundLayers: Set<UInt8> = [1, 2, 13, 17]
    /// The layers that stop a ray of a script's sight check: no layer, static, moving
    /// static, clutter, projectile, biped, tree, prop, terrain, ground
    /// (docs/skyrim/scripting/papyrus-registrations.md#the-player-as-viewer).
    private static let sightLayers: Set<UInt8> = [0, 1, 2, 4, 6, 8, 9, 10, 13, 17]
    /// The layers the use key's pick meets, which the game sets before each pick
    /// (docs/skyrim/world/activation-pick.md#the-layers-it-meets).
    private static let pickLayers: Set<UInt8> = [
        1, 2, 3, 4, 5, 6, 8, 9, 10, 13, 14, 15, 17, 18, 19, 28, 30, 32, 33
    ]
    private static let sphereTouchSlop: Float = 0.01
    private static let sphereTouchSteps = 64

    /// Whether the shape is part of the fixed world and not of a usable object. A shape
    /// without a known layer is not.
    public var isFixedScenery: Bool {
        layer.map(Self.sceneryLayers.contains) ?? false
    }

    /// Whether the use key's pick can meet a shape on `layer`. It meets one without a known layer.
    public static func isPicked(layer: UInt8?) -> Bool {
        layer.map(pickLayers.contains) ?? true
    }

    /// Whether the use key's exact test meets this shape and not the drawn model: clutter, a
    /// weapon, and a static mesh in its search tree (docs/skyrim/world/activation-pick.md). So does
    /// a shape without a known layer.
    public var isPickedByCollision: Bool {
        switch layer {
        case nil, 4, 5: true
        case 1: isMeshTree
        default: false
        }
    }

    /// Whether a path's ground ray hits the shape. A shape without a known layer stops it.
    public var stopsPathRays: Bool {
        layer.map(Self.pathRayLayers.contains) ?? true
    }

    /// Whether the shape stops a ray of a script's sight check. A shape without a known layer
    /// does.
    public var stopsSight: Bool {
        layer.map(Self.sightLayers.contains) ?? true
    }

    /// Whether an ash pile can lie on the shape. A shape without a known layer holds it.
    public var holdsAshPiles: Bool {
        layer.map(Self.pileGroundLayers.contains) ?? true
    }

    /// Whether the shape can block the place where a rider gets off. A character's body never
    /// does; a shape without a known layer does.
    public var blocksDismount: Bool {
        !isCharacterController && layer.map(Self.dismountLayers.contains) ?? true
    }

    /// Whether a rider that leaves a flying mount is put on the shape.
    public var catchesFlyingRider: Bool {
        !isCharacterController && layer.map(Self.flyingDismountGroundLayers.contains) ?? true
    }

    /// The point of this shape nearest to `point`, which is `point` itself inside a solid.
    /// Nil for a mesh without a triangle or a flat transform.
    public func closestPoint(to point: SIMD3<Float>) -> SIMD3<Float>? {
        let determinant = simd_determinant(transform)
        guard determinant.isFinite, abs(determinant) > Float.ulpOfOne else { return nil }
        let local = DynamicCollisionMath.transform(point, by: transform.inverse)
        return Self.closestPoint(of: geometry, to: local)
            .map { DynamicCollisionMath.transform($0, by: transform) }
    }

    /// Where a sphere of `radius` first touches this shape as its centre moves along
    /// `segment`, or nil where it passes by.
    public func firstTouch(ofSphere radius: Float, along segment: RaySegment) -> SIMD3<Float>? {
        let grown = ModelBounds(
            min: bounds.min - SIMD3(repeating: radius), max: bounds.max + SIMD3(repeating: radius)
        )
        guard var travel = segment.entry(into: grown) else { return nil }
        for _ in 0 ..< Self.sphereTouchSteps {
            guard travel <= segment.maximumDistance else { return nil }
            let centre = segment.origin + segment.direction * travel
            guard let nearest = closestPoint(to: centre) else { return nil }
            let gap = simd_distance(centre, nearest) - radius
            if gap <= Self.sphereTouchSlop {
                return nearest
            }
            travel += gap
        }
        return nil
    }

    private static func closestPoint(
        of geometry: NIFCollisionGeometry, to point: SIMD3<Float>
    ) -> SIMD3<Float>? {
        switch geometry {
        case let .triangleSoup(vertices, indices), let .convexVertices(vertices, indices):
            closestPoint(vertices: vertices, indices: indices, to: point)
        case let .box(halfExtents):
            simd_clamp(point, -halfExtents, halfExtents)
        case let .sphere(radius):
            closestPoint(core: .zero, radius: radius, to: point)
        case let .capsule(first, second, radius):
            closestPoint(
                core: DynamicCollisionMath.closestPoint(onSegment: (first, second), to: point),
                radius: radius, to: point
            )
        }
    }

    private static func closestPoint(
        core: SIMD3<Float>, radius: Float, to point: SIMD3<Float>
    ) -> SIMD3<Float> {
        let offset = point - core
        let distance = simd_length(offset)
        return distance <= radius ? point : core + offset * (radius / distance)
    }

    private static func closestPoint(
        vertices: [SIMD3<Float>], indices: [UInt32], to point: SIMD3<Float>
    ) -> SIMD3<Float>? {
        var best: SIMD3<Float>?
        for offset in stride(from: 0, to: indices.count - indices.count % 3, by: 3) {
            let corners = (0 ..< 3).map { Int(indices[offset + $0]) }
            guard corners.allSatisfy(vertices.indices.contains) else { continue }
            let nearest = CapsuleWorldCollider.closestPoint(
                on: CollisionTriangle(
                    first: vertices[corners[0]], second: vertices[corners[1]],
                    third: vertices[corners[2]]
                ),
                to: point
            )
            if best.map({ simd_distance_squared(nearest, point)
                    < simd_distance_squared($0, point)
            }) ?? true {
                best = nearest
            }
        }
        return best
    }
}
