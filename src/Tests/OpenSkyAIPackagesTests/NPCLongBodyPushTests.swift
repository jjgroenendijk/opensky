// A walking horse that pushes another horse at its rear turns that rear away, and the
// contact is the point on the touched body nearest the pusher
// (docs/skyrim/physics/character-contacts.md).

@testable import OpenSkyAIPackages
import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct NPCLongBodyPushTests {
    private static let horse = SIMD3<Float>(31.82, 103.29, 84.52)
    private let pusher = ReferenceKey.plugin(name: "push.esm", objectID: 1)
    private let touched = ReferenceKey.plugin(name: "push.esm", objectID: 2)

    private func horseStart(
        _ actor: ReferenceKey, at feet: SIMD3<Float>
    ) -> NPCMoveStart {
        var start = NPCMovementRuntimeTests.start(
            actor: actor,
            path: NPCMovementRuntimeTests.path(
                waypoints: [feet, feet + SIMD3(2000, 0, 0)], target: feet + SIMD3(2000, 0, 0)
            ),
            at: feet
        )
        start.longBody = LongBodyShape(halfExtents: Self.horse)
        return start
    }

    /// Both horses face +x. The pusher's front end overlaps the touched horse's rear end,
    /// 15 units to one side, and the pusher asks to walk on.
    @Test func aHorseWalkingIntoAnotherHorsesRearTurnsIt() throws {
        let shape = try #require(LongBodyShape(halfExtents: Self.horse))
        let gap = 2 * shape.endOffset + 2 * shape.endRadius - 4
        var runtime = NPCMovementRuntime()
        let touchedStarted = runtime.start(horseStart(touched, at: .zero))
        let pusherStarted = runtime.start(horseStart(pusher, at: SIMD3(-gap, 15, 0)))
        #expect(touchedStarted && pusherStarted)
        runtime.movers[touched]?.yaw = 0
        runtime.movers[pusher]?.yaw = 0
        var step = NPCMoveStepReadout(speed: 100)
        step.wanted = SIMD2(100, 0)
        runtime.movers[pusher]?.lastStep = step

        runtime.pushTouchedCharacters(world: NPCMovementRuntimeTests.world())

        let turn = try #require(runtime.movers[touched]?.turnAway)
        #expect(turn.rate != 0)
        #expect(abs(turn.rate) <= NPCTurnAway.maximumRate)
        #expect(runtime.movers[pusher]?.turnAway == nil, "the pusher is touched at its front")
    }

    @Test func theContactIsOnTheTouchedPartNearestThePusher() throws {
        let pusherBody = CharacterPushBody(
            parts: [(centre: SIMD2(-30, 0), radius: 10), (centre: SIMD2(-100, 0), radius: 10)],
            span: 0 ... 100
        )
        let touchedBody = CharacterPushBody(
            parts: [(centre: .zero, radius: 20), (centre: SIMD2(200, 0), radius: 20)],
            span: 0 ... 100
        )
        let contact = try #require(NPCMovementRuntime.TouchPushes.contactPoint(
            pusher: pusherBody, touched: touchedBody
        ))
        #expect(simd_distance(contact, SIMD2(-20, 0)) < 1e-4)
        let same = CharacterPushBody(parts: [(centre: .zero, radius: 5)], span: 0 ... 1)
        #expect(NPCMovementRuntime.TouchPushes.contactPoint(pusher: same, touched: same) == nil)
    }
}
