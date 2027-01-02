// The crosshair's two tests: a thin ray on the line, and a sphere that finds what the line
// only just misses. See docs/skyrim/world/interaction.md, "Picking a target".

public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyPhysics
public import OpenSkyWorldInterface
import simd

nonisolated public enum ActivationPick {
    /// The radius of the sphere that moves along the line.
    static let sphereRadius: Float = 16
    /// The most sight rays one pick sends.
    static let maximumSightRays = 5
    /// The most bodies, and the most references by their drawn model, the exact test takes.
    static let maximumExactObjects = 10
    /// A blocker this near the touch point is the touched surface itself.
    private static let sightSlop: Float = 0.05

    /// The shapes whose box the moving sphere enters, which are all that a test can meet.
    public static func near(
        _ ray: InteractionRay, shapes: [StaticCollisionShape]
    ) -> [StaticCollisionShape] {
        let segment = RaySegment(
            origin: ray.origin, direction: ray.direction, maximumDistance: ray.maximumDistance
        )
        let margin = SIMD3(repeating: sphereRadius)
        return shapes.filter {
            segment.entry(into: ModelBounds(
                min: $0.bounds.min - margin, max: $0.bounds.max + margin
            )) != nil
        }
    }

    /// The first references of `touches` that the exact test takes, nearest first. A refused
    /// one takes no place.
    public static func firstMet(
        _ touches: [InteractionRayHit], isRefused: (FormID) -> Bool
    ) -> [FormID] {
        var met: [FormID] = []
        for touch in touches where met.count < maximumExactObjects {
            if !met.contains(touch.reference), !isRefused(touch.reference) {
                met.append(touch.reference)
            }
        }
        return met
    }

    /// The nearest hit of the thin ray on the collision of `shapes`. An object it misses blocks
    /// nothing. The sphere's touches are only needed when there are too many objects.
    public static func collisionHit(
        along ray: InteractionRay, shapes: [StaticCollisionShape], isRefused: (FormID) -> Bool
    ) -> InteractionRayHit? {
        var tested = shapes
        if Set(shapes.map(\.reference)).count > maximumExactObjects {
            let met = Set(firstMet(touches(along: ray, shapes: shapes), isRefused: isRefused))
            tested = shapes.filter { met.contains($0.reference) }
        }
        return tested.filter { !$0.holds(ray.origin) }
            .compactMap { InteractionRaycaster.hit(ray: ray, shape: $0) }
            .filter { !isRefused($0.reference) }
            .min { ($0.distance, $0.reference.rawValue) < ($1.distance, $1.reference.rawValue) }
    }

    /// The space the sphere moves through.
    public static func bounds(of ray: InteractionRay) -> ModelBounds {
        let margin = SIMD3(repeating: sphereRadius)
        return ModelBounds(min: ray.bounds.min - margin, max: ray.bounds.max + margin)
    }

    /// Where the sphere touches each of `shapes`, nearest to the ray's start first.
    public static func touches(
        along ray: InteractionRay, shapes: [StaticCollisionShape]
    ) -> [InteractionRayHit] {
        let segment = RaySegment(
            origin: ray.origin, direction: ray.direction, maximumDistance: ray.maximumDistance
        )
        return shapes.compactMap { shape in
            let touch = shape.holds(ray.origin) ? shape.surfacePoint(around: ray.origin)
                : shape.firstTouch(ofSphere: sphereRadius, along: segment)
            return touch.map {
                InteractionRayHit(
                    reference: shape.reference, position: $0,
                    distance: simd_distance(ray.origin, $0)
                )
            }
        }.sorted { ($0.distance, $0.reference.rawValue) < ($1.distance, $1.reference.rawValue) }
    }

    /// The touch nearest to the line that the ray's start can see. `nearestHit` is the
    /// thin ray test against everything. The leading object needs no second sight ray.
    public static func fuzzyWinner(
        of touches: [InteractionRayHit], along ray: InteractionRay,
        nearestHit: (InteractionRay) -> InteractionRayHit?
    ) -> InteractionRayHit? {
        var best: (hit: InteractionRayHit, side: Float)?
        var sightRays = 0
        for touch in touches {
            let side = sideDistance(of: touch.position, to: ray)
            guard side < best?.side ?? .greatestFiniteMagnitude else { continue }
            if best?.hit.reference != touch.reference {
                guard sightRays < maximumSightRays else { continue }
                sightRays += 1
                guard canSee(touch, from: ray.origin, nearestHit: nearestHit) else { continue }
            }
            best = (touch, side)
        }
        return best?.hit
    }

    /// Which of the two valid targets the crosshair takes. The fuzzy one wins without an
    /// exact one, as a nearer point of the same object, or as an item over a fixture.
    public static func winner(
        exact: InteractionTarget?, fuzzy: InteractionTarget?
    ) -> InteractionTarget? {
        guard let exact, let fuzzy else { return exact ?? fuzzy }
        let isNearerPoint = exact.interaction.reference == fuzzy.interaction.reference
            && fuzzy.distance < exact.distance
        let isItemOverFixture = fuzzy.interaction.action == .take
            && exact.interaction.action != .take
        return isNearerPoint || isItemOverFixture ? fuzzy : exact
    }

    private static func sideDistance(of point: SIMD3<Float>, to ray: InteractionRay) -> Float {
        let offset = point - ray.origin
        return simd_length(offset - ray.direction * simd_dot(offset, ray.direction))
    }

    private static func canSee(
        _ touch: InteractionRayHit, from origin: SIMD3<Float>,
        nearestHit: (InteractionRay) -> InteractionRayHit?
    ) -> Bool {
        let sight = InteractionRay(
            origin: origin, direction: touch.position - origin, maximumDistance: touch.distance
        )
        guard let hit = sight.flatMap(nearestHit) else { return true }
        return hit.reference == touch.reference || hit.distance >= touch.distance - sightSlop
    }
}
