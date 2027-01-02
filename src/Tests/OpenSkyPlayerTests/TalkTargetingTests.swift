// Talk targeting: which actors are near enough, and the shapes the crosshair tests.

import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyPhysics
@testable import OpenSkyPlayer
@testable import OpenSkyWorldInterface
import simd
import Testing

struct TalkTargetingTests {
    /// One actor standing at `position`, with the standard player capsule.
    private func candidate(_ id: UInt32, at position: SIMD3<Float>) -> TalkCandidate {
        TalkCandidate(
            key: ReferenceKey(resolved: ResolvedFormID(plugin: "Skyrim.esm", objectID: id)),
            reference: FormID(id),
            base: FormID(id + 0x1000),
            feet: position,
            name: "Actor \(id)"
        )
    }

    /// A ray from the origin looking down +X at roughly eye height.
    private func ray(distance: Float = InteractionRay.defaultMaximumDistance) -> InteractionRay? {
        InteractionRay(
            origin: SIMD3(0, 0, 64),
            direction: SIMD3(1, 0, 0),
            maximumDistance: distance
        )
    }

    private func hit(_ candidate: TalkCandidate, by view: InteractionRay) -> InteractionRayHit? {
        InteractionRaycaster.nearestHit(ray: view, shapes: candidate.exactShapes)
    }

    @Test
    func onlyActorsWithinTheRaysReachAreWorthBuilding() throws {
        let view = try #require(ray())
        #expect(TalkTargetPicker.mayReach(SIMD3(100, 0, 0), along: view))
        #expect(!TalkTargetPicker.mayReach(SIMD3(1000, 0, 0), along: view))
        // A dragon's tail is far from its feet.
        #expect(TalkTargetPicker.mayReach(SIMD3(1000, 0, 0), along: view, size: 500))
    }

    @Test
    func anActorWithoutHitBodiesIsPickedByItsCapsule() throws {
        let view = try #require(ray())
        let ahead = try #require(hit(candidate(1, at: SIMD3(100, 0, 0)), by: view))
        #expect(ahead.reference == FormID(1))
        #expect(abs(ahead.distance - (100 - PlayerCapsule.standard.radius)) < 0.1)
        #expect(hit(candidate(1, at: SIMD3(100, 200, 0)), by: view) == nil)
    }

    /// A horse's raised head is a hit body above its capsules.
    @Test
    func hitBodiesReplaceTheCapsuleForTheThinRay() {
        var horse = candidate(1, at: SIMD3(100, 0, 0))
        #expect(horse.touchShapes.count == 1)
        let head = StaticCollisionShape(
            reference: FormID(1), transform: matrix_identity_float4x4,
            geometry: .sphere(radius: 8),
            bounds: ModelBounds(min: SIMD3(repeating: -8), max: SIMD3(repeating: 8))
        )
        horse.hitBodies = [head]
        #expect(horse.exactShapes.count == 1)
        #expect(horse.touchShapes.count == 2)
        // Seated, asleep, or dead, the controller body is no longer the actor's place.
        horse.isOffItsController = true
        #expect(horse.touchShapes.count == 1)
        horse.hitBodies = []
        #expect(horse.touchShapes.count == 1)
    }

    @Test
    func theTalkActionPromptNamesTheActor() {
        // The crosshair composes label plus name for every action, so this is
        // what a player reads under the crosshair.
        #expect(InteractionAction.talk.defaultLabel == "Talk to")
    }

    @Test func onlyAnActivatorAContainerAndADoorHaveAnOpenState() {
        let actions: [InteractionAction] = [
            .activate, .open, .search, .harvest, .use, .take, .talk
        ]
        #expect(actions.filter(\.hasOpenState) == [.activate, .open, .search])
    }

    @Test func theRaceAndTeammateDecideTalkOrPickpocket() {
        func rule(sneaking: Bool, follows: Bool = false, pockets: Bool = true, talk: Bool = true)
            -> TalkActivationRule
        {
            TalkActivationRule(
                isPlayerSneaking: sneaking, followsPlayer: follows,
                raceAllowsPickpocket: pockets, mayTalk: talk
            )
        }
        #expect(rule(sneaking: true).offersPrompt && rule(sneaking: true).opensPockets)
        // A sneaking player gets no prompt on a race without the flag, even one that talks.
        #expect(!rule(sneaking: true, pockets: false).offersPrompt)
        // A teammate talks to a sneaking player as to one on its feet.
        #expect(rule(sneaking: true, follows: true).offersPrompt)
        #expect(!rule(sneaking: true, follows: true, talk: false).offersPrompt)
        #expect(rule(sneaking: false, follows: true).offersPrompt)
        #expect(!rule(sneaking: true, follows: true).opensPockets)
        #expect(!rule(sneaking: false, talk: false).offersPrompt)
        // A race that cannot talk can still be pickpocketed.
        #expect(rule(sneaking: true, talk: false).offersPrompt)
    }

    /// A horse stands across the ray, its centre 60 units to the side: the upright
    /// capsule misses, and its body along its length is picked.
    @Test
    func picksALongBodyAlongItsLength() throws {
        let view = try #require(InteractionRay(
            origin: SIMD3(0, 0, 90), direction: SIMD3(1, 0, 0), maximumDistance: 192
        ))
        var horse = candidate(1, at: SIMD3(100, 60, 0))
        #expect(hit(horse, by: view) == nil)
        let shape = try #require(LongBodyShape(halfExtents: SIMD3(25, 100, 60)))
        horse.bodyParts = TalkBodyPart.parts(of: shape, feet: horse.feet, yaw: .pi / 2)
        #expect(horse.bodyParts.count == 3)
        let flank = try #require(hit(horse, by: view))
        #expect(flank.reference == FormID(1))
        #expect(flank.distance < 100)
    }
}

/// The exact test against the drawn model
/// (docs/skyrim/world/activation-pick.md#the-test-against-the-drawn-model).
struct DrawnActorPickTests {
    private func actor(_ shapes: [DrawnPickShape]?) -> TalkCandidate {
        var candidate = TalkCandidate(
            key: .generated(1), reference: FormID(1), base: FormID(2), feet: SIMD3(100, 0, 0),
            name: "Horse"
        )
        candidate.drawnShapes = shapes
        return candidate
    }

    private func ray() throws -> InteractionRay {
        try #require(InteractionRay(origin: SIMD3(0, 0, 64), direction: SIMD3(1, 0, 0)))
    }

    /// The hit lies at the centre of the sphere, not at its surface.
    @Test func aSkinnedShapeIsHitAtItsSpheresCentre() throws {
        let sphere = BoundingSphere(center: SIMD3(100, 0, 94), radius: 40)
        let hit = try #require(try actor([.sphere(sphere)]).exactHit(along: ray()))
        #expect(hit.position == sphere.center)
        #expect(abs(hit.distance - simd_length(SIMD3<Float>(100, 0, 30))) < 1.0e-3)
    }

    @Test(arguments: [
        // Beside the line, and with its centre behind the start.
        BoundingSphere(center: SIMD3(100, 0, 110), radius: 40),
        BoundingSphere(center: SIMD3(-10, 0, 64), radius: 40)
    ])
    func aSphereOffTheLineIsNoHit(sphere: BoundingSphere) throws {
        #expect(try actor([.sphere(sphere)]).exactHit(along: ray()) == nil)
    }

    @Test func aRayThatStartsInsideTheSphereHits() throws {
        let sphere = BoundingSphere(center: SIMD3(10, 0, 64), radius: 40)
        #expect(try actor([.sphere(sphere)]).exactHit(along: ray())?.distance == 10)
    }

    /// A sword has no skin. The ray hits either side of its triangles, and the nearest shape
    /// of the actor counts.
    @Test(arguments: [[0, 1, 2], [2, 1, 0]] as [[UInt32]])
    func aShapeWithoutASkinIsHitOnBothSides(indices: [UInt32]) throws {
        let sword = DrawnPickShape.triangles(
            vertices: [SIMD3(0, -20, -20), SIMD3(0, 20, -20), SIMD3(0, 0, 20)], indices: indices,
            transform: MatrixMath.translation(SIMD3(60, 0, 64))
        )
        let body = DrawnPickShape.sphere(BoundingSphere(center: SIMD3(100, 0, 64), radius: 40))
        let hit = try #require(try actor([body, sword]).exactHit(along: ray()))
        #expect(abs(hit.distance - 60) < 1.0e-3)
    }

    /// Without a drawn model the bodies stand in; a drawn model out of reach gives no hit.
    @Test func onlyAnActorWithoutADrawnModelIsHitByItsBodies() throws {
        #expect(try actor(nil).exactHit(along: ray()) != nil)
        #expect(try actor([]).exactHit(along: ray()) == nil)
    }

    @Test func aCastLeavesOutEmptyAndFarSpheres() {
        let near = BoundingSphere(center: SIMD3(200, 0, 0), radius: 20)
        #expect(near.isPickable(from: .zero, within: 180))
        #expect(!near.isPickable(from: .zero, within: 179))
        #expect(!BoundingSphere(center: .zero, radius: 0).isPickable(from: .zero, within: 180))
    }
}
