// The blows of an NPC whose graph plays the swing (docs/skyrim/combat/hit-frames.md).

@testable import OpenSkyActorsInterface
@testable import OpenSkyCombat
import OpenSkyCombatFixtures
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import OpenSkyPhysics
import simd
import Testing

@MainActor
struct NPCHitFrameTests {
    private static let fighter = CombatLoopFixture.opponent

    private let runtime: CombatLoopRuntime
    private let world: FakeCombatWorld

    init() {
        (runtime, world) = CombatLoopFixture.session()
        world.graphActors = [Self.fighter]
        CombatLoopFixture.engage(runtime, world)
    }

    private var phase: CombatBehaviorPhase? {
        runtime.behaviors[Self.fighter]?.phase
    }

    private func startSwing() {
        var elapsed: Float = 0
        while phase != .windup, elapsed < 10 {
            CombatLoopFixture.run(runtime, seconds: CombatLoopRuntime.fixedStepSeconds)
            elapsed += CombatLoopRuntime.fixedStepSeconds
        }
    }

    private func hear(_ events: String...) {
        for event in events {
            runtime.hearGraphEvent(event, from: Self.fighter)
        }
    }

    @Test func eachHitFrameLandsOneBlowAndNoTimerDoes() {
        startSwing()
        CombatLoopFixture.run(runtime, seconds: 2)
        #expect(phase == .windup)
        #expect(world.damage[.player] == nil)
        hear(CombatGraphNames.hitFrame)
        #expect(world.damage[.player] == 12)
        CombatLoopFixture.run(runtime, seconds: 2)
        #expect(phase == .recovery, "the clip still plays")
        hear(CombatGraphNames.hitFrame)
        #expect(world.damage[.player] == 24)
        #expect(runtime.behaviors[Self.fighter]?.attackCount == 1)
    }

    @Test(arguments: [CombatGraphNames.attackStop, CombatGraphNames.attackWinStart])
    func theGraphEndsTheSwing(mark: String) {
        startSwing()
        hear(CombatGraphNames.hitFrame, mark)
        CombatLoopFixture.run(runtime, seconds: 3 * CombatLoopRuntime.fixedStepSeconds)
        #expect(phase == .spacing)
    }

    @Test func aStoppedOrStaggeredSwingLandsNothingMore() {
        startSwing()
        hear(CombatGraphNames.staggerStart, CombatGraphNames.hitFrame)
        #expect(world.damage[.player] == nil)
    }

    @Test func aGraphThatStaysSilentLosesTheSwingAfterTenSeconds() {
        startSwing()
        CombatLoopFixture.run(runtime, seconds: 9.5)
        #expect(phase == .windup)
        CombatLoopFixture.run(runtime, seconds: 0.7)
        #expect(phase != .windup)
        #expect(world.damage[.player] == nil)
    }

    @Test func aLeftMarkStrikesWithTheLeftWeapon() {
        world.leftWeapons[Self.fighter] = MeleeWeaponProfile(damage: 5, reach: 1, handType: .dagger)
        startSwing()
        hear("HitFrame.Left")
        #expect(world.damage[.player] == 5)
        #expect(runtime.swings.landingHand == .left)
    }

    @Test func aHitFrameWithoutASwingLandsNothing() {
        hear(CombatGraphNames.hitFrame)
        #expect(world.damage[.player] == nil)
    }
}
