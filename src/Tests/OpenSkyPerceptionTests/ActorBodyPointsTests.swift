// The four body points, the nodes they come from, and the sweep over them.
// Rules: docs/skyrim/ai/body-points.md.

@testable import OpenSkyFeaturesTesting
import OpenSkyFormatsESM
import OpenSkyPerception
@testable import OpenSkyPerceptionInterface
import simd
import Testing

@MainActor
struct ActorBodyPointsTests {
    private static let feet = SIMD3<Float>(10, 0, 5)

    private func body(isSneaking: Bool = false) -> ActorBodyPoints.Body {
        var body = ActorBodyPoints.Body(feet: Self.feet, eyeHeight: 120, fullHeight: 128)
        body.isSneaking = isSneaking
        return body
    }

    private func height(_ point: SIMD3<Float>, _ expected: Float) -> Bool {
        point.x == Self.feet.x && abs(point.z - Self.feet.z - expected) < 1e-3
    }

    @Test func withoutBonesThePointsAreSharesOfTheHeight() {
        let points = ActorBodyPoints(body())
        #expect(height(points.eye, 120))
        #expect(height(points.upper, 108.8))
        #expect(height(points.middle, 64))
        #expect(height(points.lower, 19.2))
    }

    /// Only the heights shrink: a crouched skeleton already holds its bones low.
    @Test func sneakingLowersTheHeightsButNotTheBones() {
        var sneaking = body(isSneaking: true)
        #expect(height(ActorBodyPoints(sneaking).eye, 120 * 0.57))
        #expect(height(ActorBodyPoints(sneaking).middle, 64 * 0.57))
        sneaking.headBone = SIMD3(1, 2, 80)
        sneaking.torsoBone = SIMD3(1, 2, 50)
        let points = ActorBodyPoints(sneaking)
        #expect(points.eye == SIMD3(1, 2, 80))
        #expect(points.upper == SIMD3(1, 2, 80))
        #expect(points.middle == SIMD3(1, 2, 50))
        #expect(height(points.lower, 19.2 * 0.57))
    }

    @Test func theHeadAndTorsoPartsNameTheNodes() {
        let nodes = BodyPointNodes(parts: [(nil, "Root"), (1, "Head"), (0, "Spine"), (0, "Hip")])
        #expect(nodes.head == "Head")
        #expect(nodes.torso == "Spine")
        let empty = BodyPointNodes(parts: [(1, ""), (0, nil)])
        #expect(empty == BodyPointNodes())
    }

    @Test func theEyeIsLowerUntilTheFirstPersonSkeletonIsLoaded() {
        #expect(ActorEyeHeight.actor(isFirstPersonLoaded: true) == 120.5)
        #expect(ActorEyeHeight.actor(isFirstPersonLoaded: false) == 118)
    }

    // MARK: - The sweep

    private func sweep(
        target key: ReferenceKey, fights: Bool = false, visible: ActorBodyPoint?
    ) -> (point: ActorBodyPoint?, tried: Int) {
        var observer = PerceptionFixture.observer()
        observer.combatTarget = fights ? key : nil
        let target = PerceptionTarget(key: key, feet: SIMD3(200, 0, 0), name: "Target")
        let open = visible.map { target.body[$0] }
        let world = FakePerceptionWorld(
            observers: [observer], targets: [target], blocked: { _, end in end != open }
        )
        world.actorPairs = [DetectionPairKey(observer: observer.key, target: key)]
        let runtime = PerceptionRuntime(settings: .synthetic, world: world)
        while runtime.pairs.isEmpty || world.lineOfSightQueries.isEmpty {
            runtime.advance(by: PerceptionRuntime.fixedStepSeconds)
        }
        let pair = runtime.state(observer: observer.key, target: key)
        #expect(pair.hasLineOfSight == (pair.sightPoint != nil))
        return (pair.sightPoint, world.lineOfSightQueries.count)
    }

    @Test func thePlayerIsTriedAtTheMiddleThenTheUpperThenTheLowerPoint() {
        #expect(sweep(target: .player, visible: .middle) == (.middle, 1))
        #expect(sweep(target: .player, visible: .upper) == (.upper, 2))
        #expect(sweep(target: .player, visible: .lower) == (.lower, 3))
        #expect(sweep(target: .player, visible: nil) == (nil, 3))
    }

    @Test func anotherActorIsTriedAtTheUpperPointUnlessItIsTheCombatTarget() {
        let npc = ReferenceKey.generated(9)
        #expect(sweep(target: npc, visible: .middle) == (nil, 1))
        #expect(sweep(target: npc, visible: .upper) == (.upper, 1))
        #expect(sweep(target: npc, fights: true, visible: .lower) == (.lower, 3))
    }
}
