// Perception test inputs: a fake `PerceptionWorld` whose line of sight is a
// caller predicate, plus observer and target literals.

@testable public import OpenSkyFormatsESM
@testable public import OpenSkyPerceptionInterface
@testable public import OpenSkyPhysics
import simd

/// A world whose geometry is one closure. `blocked` returns true for a segment
/// something stands in the way of, which is how "a target behind a wall" is
/// expressed without building a wall.
@MainActor
public final class FakePerceptionWorld: PerceptionWorld {
    public var observers: [PerceptionObserver]
    public var targets: [PerceptionTarget]
    /// The pairs with an NPC target the world asks to be tracked.
    public var actorPairs: [DetectionPairKey] = []
    public var groups: [PerceptionGroup] = []
    public var distantPairs: [PerceptionDistantPair] = []
    /// Segments this predicate answers true for are blocked.
    public var blocked: (SIMD3<Float>, SIMD3<Float>) -> Bool
    /// Every line-of-sight query asked of this world, in order.
    public private(set) var lineOfSightQueries: [
        (origin: SIMD3<Float>, destination: SIMD3<Float>)
    ] =
        []

    public init(
        observers: [PerceptionObserver] = [],
        targets: [PerceptionTarget] = [],
        blocked: @escaping (SIMD3<Float>, SIMD3<Float>) -> Bool = { _, _ in false }
    ) {
        self.observers = observers
        self.targets = targets
        self.blocked = blocked
    }

    public func perceptionObservers() -> [PerceptionObserver] {
        observers
    }

    public func perceptionTargets() -> [PerceptionTarget] {
        targets
    }

    public func perceptionActorPairs() -> [DetectionPairKey] {
        actorPairs
    }

    public func perceptionGroups() -> [PerceptionGroup] {
        groups
    }

    public func perceptionDistantPairs() -> [PerceptionDistantPair] {
        distantPairs
    }

    public func perceptionHasLineOfSight(
        from origin: SIMD3<Float>,
        to destination: SIMD3<Float>
    ) -> Bool {
        lineOfSightQueries.append((origin, destination))
        return !blocked(origin, destination)
    }
}

public enum PerceptionFixture {
    /// The answer of a session with no perception running.
    public static let nobodyDetects = DetectionResolution.empty

    public static let guardKey = ReferenceKey.plugin(name: "perception.esm", objectID: 1)
    public static let secondGuardKey = ReferenceKey.plugin(name: "perception.esm", objectID: 2)

    /// An observer standing at `feet` facing +X.
    public static func observer(
        key: ReferenceKey = guardKey,
        feet: SIMD3<Float> = SIMD3(0, 0, 0),
        facing: Float = 0,
        isExterior: Bool = false,
        name: String = "Guard"
    ) -> PerceptionObserver {
        PerceptionObserver(
            key: key, feet: feet, facing: facing, isExterior: isExterior, name: name
        )
    }

    /// The player, at `feet`, moving at `gait`.
    public static func target(
        feet: SIMD3<Float>,
        gait: LocomotionGait? = .walk,
        isSneaking: Bool = false
    ) -> PerceptionTarget {
        PerceptionTarget(
            key: .player,
            feet: feet,
            gait: gait,
            isSneaking: isSneaking,
            name: "Player"
        )
    }

    /// A vertical plane at `x`: any segment crossing it is blocked. The
    /// simplest thing that is genuinely a wall, and one whose behaviour a
    /// reader can check by eye.
    public static func wall(atX x: Float) -> (SIMD3<Float>, SIMD3<Float>) -> Bool {
        { origin, destination in (origin.x - x) * (destination.x - x) < 0 }
    }
}

nonisolated extension ReferenceStanding {
    /// The interior of an actor that is not loaded, for tests that do not import its types.
    public var unloadedInterior: FormID? {
        guard isUnloadedActor, case let .interior(cell) = space else { return nil }
        return cell
    }
}
