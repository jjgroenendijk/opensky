// One character controller pushes another it touches: a quarter of its horizontal speed,
// away from it, only onto a priority at or below its own
// (docs/skyrim/physics/character-contacts.md).

import OpenSkyFormatsMesh
@testable import OpenSkyPhysics
import simd
import Testing

struct CharacterPushTests {
    @Test func anNPCPushesThePlayerButThePlayerPushesNoNPC() {
        let player = CharacterPush.priority(isPlayer: true)
        let npc = CharacterPush.priority(isPlayer: false)
        #expect(CharacterPush.pushes(pusher: npc, pushed: player, resists: false))
        #expect(CharacterPush.pushes(pusher: player, pushed: npc, resists: false) == false)
        #expect(CharacterPush.pushes(pusher: npc, pushed: npc, resists: false))
        #expect(!CharacterPush.pushes(pusher: npc, pushed: npc, resists: true))
    }

    /// 100 units a second pushes at 25; in the air 20 Havok units a second are added.
    @Test func thePushIsAQuarterOfThePushersSpeedAwayFromIt() {
        let ground = CharacterPush.velocity(pusherSpeed: 100, pusherAirborne: false, away: [0, 3])
        #expect(ground == SIMD2(0, 25))
        let air = CharacterPush.velocity(pusherSpeed: 100, pusherAirborne: true, away: [2, 0])
        let expected = 0.25 * (100 + 20 * NIFCollisionModel.havokToEngineScale)
        #expect(abs(air.x - expected) < 1e-3)
        #expect(CharacterPush
            .velocity(pusherSpeed: 100, pusherAirborne: false, away: .zero) == .zero)
    }

    @Test func theNearestTouchingPartsGiveTheDirection() {
        let away = CharacterPush.contact(
            pusher: CharacterPushBody(parts: [(centre: .zero, radius: 20)]),
            touched: CharacterPushBody(
                parts: [(centre: [41, 0], radius: 20), (centre: [0, 100], radius: 20)]
            )
        )
        #expect(away == SIMD2(41, 0))
        #expect(CharacterPush.contact(
            pusher: CharacterPushBody(parts: [(centre: .zero, radius: 20)]),
            touched: CharacterPushBody(parts: [(centre: [50, 0], radius: 20)])
        ) == nil)
    }

    /// A proxy controller keeps contacts half as far out as a rigid-body controller.
    @Test func aProxyControllerReachesLessFar() {
        let gap = (CharacterPush.contactSlack + CharacterPush.proxyContactSlack) / 2
        let pusher = CharacterPushBody(parts: [(centre: .zero, radius: 20)])
        let touched = CharacterPushBody(parts: [(centre: [40 + gap, 0], radius: 20)])
        #expect(CharacterPush.contact(pusher: pusher, touched: touched) != nil)
        #expect(CharacterPush.contact(
            pusher: pusher, touched: touched, slack: CharacterPush.proxyContactSlack
        ) == nil)
    }

    /// Two capsules side by side touch; one far above the other does not, although their
    /// circles overlap on the ground plane.
    @Test func theContactTestsTheBodiesInThreeDimensions() {
        let below = CharacterPushBody(parts: [(centre: .zero, radius: 20)], span: 0 ... 120)
        let beside = CharacterPushBody(parts: [(centre: [30, 0], radius: 20)], span: 0 ... 120)
        let above = CharacterPushBody(parts: [(centre: [30, 0], radius: 20)], span: 200 ... 320)
        #expect(CharacterPush.contact(pusher: below, touched: beside) == SIMD2(30, 0))
        #expect(CharacterPush.contact(pusher: below, touched: above) == nil)
    }

    /// Another character's controller pushes only sideways, so it is never ground.
    @Test func aControllerContactNormalIsFlattened() {
        let normal = CapsuleCollisionContact.flattened(simd_normalize(SIMD3(1, 0, 1)))
        #expect(simd_distance(normal, SIMD3(1, 0, 0)) < 1e-5)
        #expect(CapsuleCollisionContact.flattened(SIMD3(0, 0, 1)) == SIMD3(1, 0, 0))
    }

    /// A controller off the ground but not yet falling, such as one that has not stepped,
    /// gets no airborne share: 20 Havok units a second would be a push of 350.
    @Test func onlyAFallingControllerCountsAsAirborne() {
        #expect(CharacterPush.isAirborne(isGrounded: false, verticalVelocity: -40))
        #expect(!CharacterPush.isAirborne(isGrounded: false, verticalVelocity: 0))
        #expect(!CharacterPush.isAirborne(isGrounded: true, verticalVelocity: -40))
    }
}
