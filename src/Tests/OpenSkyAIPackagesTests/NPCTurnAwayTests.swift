// A long body meets another walker's long body, and turns away when an end touches it
// (docs/engine/walk-mode.md#touching-other-characters).

@testable import OpenSkyAIPackages
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkyWorldInterface
import simd
import Testing

struct NPCTurnAwayTests {
    private static let horse = SIMD3<Float>(31.82, 103.29, 84.52)

    /// An end ahead on +x touches a body to its right (-y): a turn counter-clockwise
    /// swings it away, for 0.2 s.
    @Test
    func anEndThatTouchesACharacterTurnsAwayFromIt() throws {
        let end = (centre: SIMD2<Float>(100, 0), radius: Float(50))
        let touching = (centre: SIMD2<Float>(100, -60), radius: Float(18))
        let turn = try #require(NPCTurnAway.start(end: end, feet: .zero, other: touching))
        #expect(turn.direction == 1)
        #expect(turn.remaining == NPCTurnAway.duration)
        let apart = (centre: SIMD2<Float>(100, -80), radius: Float(18))
        #expect(NPCTurnAway.start(end: end, feet: .zero, other: apart) == nil)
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
