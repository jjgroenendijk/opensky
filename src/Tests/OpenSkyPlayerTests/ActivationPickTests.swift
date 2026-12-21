// The crosshair's fuzzy test and the choice between it and the thin ray.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyPhysics
@testable import OpenSkyPlayer
import OpenSkyWorldInterface
import simd
import Testing

struct ActivationPickTests {
    private static func ray() throws -> InteractionRay {
        try #require(InteractionRay(origin: .zero, direction: SIMD3(1, 0, 0)))
    }

    private static func box(_ id: UInt32, at centre: SIMD3<Float>) -> StaticCollisionShape {
        let half = SIMD3<Float>(repeating: 2)
        return StaticCollisionShape(
            reference: FormID(id), transform: MatrixMath.translation(centre),
            geometry: .box(halfExtents: half),
            bounds: ModelBounds(min: centre - half, max: centre + half)
        )
    }

    /// The fuzzy winner among `shapes`, with the thin ray over the same shapes.
    private static func winner(_ shapes: [StaticCollisionShape]) throws -> UInt32? {
        let ray = try ray()
        return ActivationPick.fuzzyWinner(
            of: ActivationPick.touches(along: ray, shapes: shapes), along: ray
        ) { InteractionRaycaster.nearestHit(ray: $0, shapes: shapes) }?.reference.rawValue
    }

    private static func target(
        _ id: UInt32, _ action: InteractionAction, distance: Float
    ) -> InteractionTarget {
        InteractionTarget(
            interaction: PlacedInteraction(
                reference: FormID(id), base: FormID(0x100), position: .zero, name: "Thing",
                action: action, actionLabel: "Use", sounds: nil
            ),
            hitPosition: .zero, distance: distance
        )
    }

    @Test func theSphereFindsWhatIsWithinSixteenUnitsOfTheLine() throws {
        #expect(try Self.winner([Self.box(1, at: SIMD3(100, 17, 0))]) == 1)
        #expect(try Self.winner([Self.box(1, at: SIMD3(100, 19, 0))]) == nil)
        #expect(try Self.winner([Self.box(1, at: SIMD3(200, 0, 0))]) == nil)
        let ray = try Self.ray()
        #expect(ActivationPick.bounds(of: ray).max.y >= 16)
    }

    @Test func theTouchNearestToTheLineWinsAlsoBehindANearerOne() throws {
        let near = Self.box(1, at: SIMD3(50, 14, 0))
        let far = Self.box(2, at: SIMD3(120, 6, 0))
        #expect(try Self.winner([near, far]) == 2)
        #expect(try Self.winner([near, Self.box(2, at: SIMD3(120, 16, 0))]) == 1)
    }

    @Test func aTouchBehindAnotherObjectIsNotSeen() throws {
        let ray = try Self.ray()
        let behind = Self.box(2, at: SIMD3(100, 4, 0))
        let touches = ActivationPick.touches(along: ray, shapes: [behind])
        func winner(sight shapes: [StaticCollisionShape]) -> FormID? {
            ActivationPick.fuzzyWinner(of: touches, along: ray) {
                InteractionRaycaster.nearestHit(ray: $0, shapes: shapes)
            }?.reference
        }
        #expect(winner(sight: [behind]) == FormID(2))
        #expect(winner(sight: [Self.box(1, at: SIMD3(50, 1, 0)), behind]) == nil)
    }

    @Test func atMostFiveSightRaysAreSent() throws {
        let ray = try Self.ray()
        let touches: [InteractionRayHit] = (0 ..< 8).map { index in
            let distance = Float(index + 1) * 10
            let side = Float(12 - index)
            return InteractionRayHit(
                reference: FormID(UInt32(index + 1)),
                position: SIMD3<Float>(distance, side, 0),
                distance: distance
            )
        }
        var sent = 0
        let blocked = ActivationPick.fuzzyWinner(of: touches, along: ray) { _ in
            sent += 1
            return InteractionRayHit(reference: FormID(0x99), position: .zero, distance: 1)
        }
        #expect(blocked == nil && sent == 5)
        // A further, nearer touch on the leading object needs none.
        sent = 0
        let same = touches.map {
            InteractionRayHit(reference: FormID(7), position: $0.position, distance: $0.distance)
        }
        let leader = ActivationPick.fuzzyWinner(of: same, along: ray) { _ in
            sent += 1
            return nil
        }
        #expect(leader?.position == same.last?.position && sent == 1)
    }

    @Test func theExactTargetStaysUnlessOneOfThreeCasesHolds() {
        let exact = Self.target(1, .open, distance: 100)
        #expect(ActivationPick.winner(exact: nil, fuzzy: exact) == exact)
        #expect(ActivationPick.winner(exact: exact, fuzzy: nil) == exact)
        let other = Self.target(2, .activate, distance: 50)
        #expect(ActivationPick.winner(exact: exact, fuzzy: other) == exact)
        let nearer = Self.target(1, .open, distance: 90)
        #expect(ActivationPick.winner(exact: exact, fuzzy: nearer) == nearer)
        #expect(ActivationPick.winner(exact: nearer, fuzzy: exact) == nearer)
        let item = Self.target(3, .take, distance: 120)
        #expect(ActivationPick.winner(exact: exact, fuzzy: item) == item)
        let otherItem = Self.target(4, .take, distance: 60)
        #expect(ActivationPick.winner(exact: item, fuzzy: otherItem) == item)
    }
}
