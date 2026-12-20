// A standing long body turns away from a moving long body that pushes its rear, and a
// static walker arrives at the line through its last marker
// (docs/skyrim/physics/character-contacts.md).

@testable import OpenSkyAIPackages
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct NPCTurnAwayTests {
    private static let horse = SIMD3<Float>(31.82, 103.29, 84.52)

    /// A body facing +x, 200 long. A pusher from -y walks up (+y) into its rear quarter, so
    /// the rear swings to +y: a clockwise turn, at up to 2 rad/s, for 0.2 s.
    private static let touched = NPCTurnAway.Touched(
        centre: .zero, facing: SIMD2(1, 0), length: 200
    )

    @Test
    func aPusherAtTheRearTurnsTheTouchedBody() throws {
        let turn = try #require(NPCTurnAway.start(
            contact: SIMD2(-60, -20), away: SIMD2(0, 1), pusherHeading: SIMD2(0, 1),
            touched: Self.touched
        ))
        // factor = 1 x (2 x 60 / 200 - 0.05) = 0.55
        #expect(abs(turn.rate + 1.1) < 1e-4)
        #expect(turn.remaining == NPCTurnAway.duration)
    }

    @Test
    func aFrontContactOrAPusherMovingAwayGivesNoTurn() {
        #expect(NPCTurnAway.start(
            contact: SIMD2(60, -20), away: SIMD2(0, 1), pusherHeading: SIMD2(0, 1),
            touched: Self.touched
        ) == nil, "the front half")
        #expect(NPCTurnAway.start(
            contact: SIMD2(-60, -20), away: SIMD2(0, 1), pusherHeading: SIMD2(0, -1),
            touched: Self.touched
        ) == nil, "a pusher that walks away")
    }

    /// The turn acts only while the walker wants no speed, and loses 0.05 rad/s each update.
    @Test
    func onlyAStandingLongBodyTurnsAway() {
        var start = NPCMovementRuntimeTests.start(
            actor: .plugin(name: "skyrim.esm", objectID: 0x1),
            path: NPCMovementRuntimeTests.path(
                waypoints: [SIMD3(0, 0, 0), SIMD3(100, 0, 0)], target: SIMD3(100, 0, 0)
            )
        )
        start.longBody = LongBodyShape(halfExtents: Self.horse)
        var mover = NPCMover(start: start)
        let turn = NPCTurnAway(rate: 1, remaining: NPCTurnAway.duration)
        mover.takeTurnAway(turn)
        let yaw = mover.yaw
        mover.turnAwayFromCharacters(frameTime: 0.1, wantedSpeed: 0)
        #expect(abs(mover.yaw - yaw - 0.1) < 1e-5)
        #expect(mover.turnAway?.rate == 0.95)
        mover.takeTurnAway(NPCTurnAway(rate: 0.5, remaining: NPCTurnAway.duration))
        #expect(mover.turnAway?.rate == 0.95, "a slower turn does not replace it")
        mover.turnAwayFromCharacters(frameTime: 0.1, wantedSpeed: 50)
        #expect(mover.turnAway == nil, "walking wipes it")
    }

    /// A static path ends when the centre reaches the line through its last marker, even
    /// beside it.
    @Test
    func aStaticWalkerBesideItsLastMarkerHasArrived() {
        var start = NPCMovementRuntimeTests.start(
            actor: .plugin(name: "skyrim.esm", objectID: 0x1),
            path: NPCMovementRuntimeTests.path(
                waypoints: [SIMD3(-400, 0, 0), SIMD3(-200, 0, 0), SIMD3(0, 0, 0)],
                target: SIMD3(0, 0, 0)
            ),
            at: SIMD3(1, 80, 0)
        )
        start.followsStaticPath = true
        let mover = NPCMover(start: start)
        #expect(mover.isReached(SIMD3(0, 0, 0)))
        #expect(!mover.isReached(SIMD3(-200, 0, 0)), "only the last point uses the line")
    }

    /// Another horse is met as its two end spheres and its body capsule, not as a thin
    /// upright capsule.
    @Test
    func aWalkingHorseIsMetWithItsLongBody() throws {
        let shape = try #require(LongBodyShape(halfExtents: Self.horse))
        var neighbour = NPCNeighbour(
            key: .plugin(name: "skyrim.esm", objectID: 0xA9DE7), position: .zero, radius: 18
        )
        neighbour.longBody = NPCNeighbourLongBody(shape: shape, feet: .zero, yaw: .pi / 2)
        let query = NPCAvoidance.solidBodies([neighbour], feetHeight: 0) { _ in [] }
        let everything = ModelBounds(min: SIMD3(repeating: -500), max: SIMD3(repeating: 500))
        #expect(query(everything).count == 3)
        let ahead = query(ModelBounds(min: SIMD3(-10, 100, 0), max: SIMD3(10, 110, 10)))
        #expect(ahead.count == 1, "the front end sphere reaches 116 units ahead")
    }

    /// On the ground plane a walking horse is its two end circles and its body balls.
    @Test
    func aWalkingHorseFootprintHasItsEndsFirst() throws {
        let shape = try #require(LongBodyShape(halfExtents: Self.horse))
        let body = NPCNeighbourLongBody(shape: shape, feet: .zero, yaw: .pi / 2)
        let footprint = body.footprint
        #expect(footprint.count == 2 + shape.bodyBallFeet(at: .zero, yaw: .pi / 2).count)
        #expect(abs(footprint[0].centre.y - shape.endOffset) < 0.01)
        #expect(footprint[0].radius == shape.endRadius)
    }
}
