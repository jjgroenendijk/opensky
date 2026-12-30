// Ray casts that walk each resident collision tree along the ray, instead of testing
// every shape in the ray's bounding box. The result is the one `nearestHit(ray:shapes:)`
// gives for the same shapes in the same order.

public import OpenSkyFormatsESM
public import OpenSkyPhysics
public import OpenSkyWorldInterface

nonisolated extension InteractionRaycaster {
    /// The nearest hit over the trees in `sets`, then the loose `shapes`, which are
    /// tested one by one. Ties break as in `nearestHit(ray:shapes:)`. The ray passes
    /// through a hit on a reference that `skipping` names.
    public static func nearestHit(
        ray: InteractionRay,
        sets: [StaticCollisionSet],
        shapes: [StaticCollisionShape],
        skipping: (FormID) -> Bool = { _ in false }
    ) -> InteractionRayHit? {
        nearestHit(ray: ray, sets: sets, shapes: shapes) { !skipping($0.reference) }
    }

    /// The nearest hit on a shape that `stops` the ray.
    public static func nearestHit(
        ray: InteractionRay,
        sets: [StaticCollisionSet],
        shapes: [StaticCollisionShape],
        stops: (StaticCollisionShape) -> Bool
    ) -> InteractionRayHit? {
        var found: [OrderedHit] = []
        var nearest = Float.infinity
        for (setIndex, set) in sets.enumerated() {
            set.walk(along: segment(ray)) { shape, element in
                if stops(shape), let hit = hit(ray: ray, shape: shape) {
                    found.append(OrderedHit(set: setIndex, element: element, hit: hit))
                    nearest = min(nearest, hit.distance)
                }
                // A shape just past the nearest hit can still win the tie-break.
                return nearest + epsilon
            }
        }
        found.sort { ($0.set, $0.element) < ($1.set, $1.element) }
        let loose = shapes.filter(stops).compactMap { hit(ray: ray, shape: $0) }
        return Self.nearest(of: found.map(\.hit) + loose)
    }

    /// Whether anything in `sets` or `shapes` blocks the ray. Stops at the first hit.
    public static func hasHit(
        ray: InteractionRay,
        sets: [StaticCollisionSet],
        shapes: [StaticCollisionShape],
        stops: (StaticCollisionShape) -> Bool = { _ in true }
    ) -> Bool {
        var blocked = false
        for set in sets where !blocked {
            set.walk(along: segment(ray)) { shape, _ in
                blocked = stops(shape) && hit(ray: ray, shape: shape) != nil
                return blocked ? -1 : .infinity
            }
        }
        return blocked || shapes.contains { stops($0) && hit(ray: ray, shape: $0) != nil }
    }

    private static func segment(_ ray: InteractionRay) -> RaySegment {
        RaySegment(
            origin: ray.origin, direction: ray.direction, maximumDistance: ray.maximumDistance
        )
    }
}

/// A tree hit with where its shape sits, so hits fold in the box query's order.
nonisolated private struct OrderedHit {
    let set: Int
    let element: Int
    let hit: InteractionRayHit
}

nonisolated extension InteractionRaycaster {
    /// Above every surface a worldspace places; heights in Skyrim stay well inside it.
    public static let surfaceCeiling: Float = 65536

    /// The first collision a ray straight down from `surfaceCeiling` meets at `position`:
    /// the top surface there, such as a city street where the terrain is hidden.
    public static func topSurface(
        at position: SIMD2<Float>,
        sets: [StaticCollisionSet],
        shapes: [StaticCollisionShape],
        stops: (StaticCollisionShape) -> Bool = { _ in true }
    ) -> SIMD3<Float>? {
        func castDown(from top: Float, distance: Float) -> SIMD3<Float>? {
            let ray = InteractionRay(
                origin: SIMD3(position, top), direction: SIMD3(0, 0, -1), maximumDistance: distance
            )
            return ray.flatMap {
                nearestHit(ray: $0, sets: sets, shapes: shapes, stops: stops)?.position
            }
        }
        guard let rough = castDown(from: surfaceCeiling, distance: surfaceCeiling * 2) else {
            return nil
        }
        // A hit far down a long ray is off by units, so a short cast from just above refines it.
        return castDown(from: rough.z + refineLift, distance: refineLift * 2) ?? rough
    }

    private static let refineLift: Float = 64
}
