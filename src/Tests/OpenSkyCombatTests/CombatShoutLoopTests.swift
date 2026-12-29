// The loops of the voice and of the potions of an NPC fighter
// (docs/skyrim/combat/npc-shouts.md, docs/skyrim/combat/npc-potions.md).

@testable import OpenSkyCombat
import Testing

struct CombatShoutLoopTests {
    private static func step(
        _ loop: inout CombatShoutLoop, _ inputs: CombatShoutInputs, seconds: Float = 0.01,
        aims: Bool = true, roll: Float = 0
    ) -> Bool {
        loop.step(by: seconds, inputs, aims: { aims }, roll: { roll })
    }

    private static func inputs() -> CombatShoutInputs {
        var item = CombatMagicFixture.shout()
        item.needsAim = true
        return CombatShoutInputs(item: item)
    }

    @Test func everyTestMustPassForAShout() {
        let changes: [(inout CombatShoutInputs) -> Void] = [
            { $0.isReady = false }, { $0.passes = false }, { $0.isInRange = false },
            { $0.isInSight = false }, { $0.isHandCasting = true }, { $0.isShouting = true }
        ]
        for change in changes {
            var loop = CombatShoutLoop()
            var inputs = Self.inputs()
            change(&inputs)
            let starts = Self.step(&loop, inputs)
            #expect(!starts)
        }
        var loop = CombatShoutLoop()
        var starts = Self.step(&loop, Self.inputs(), aims: false)
        #expect(!starts)
        starts = Self.step(&loop, Self.inputs(), seconds: 0.3)
        #expect(starts)
    }

    @Test func aFlyingShouterNeedsNoRoll() {
        var loop = CombatShoutLoop()
        var inputs = Self.inputs()
        var starts = Self.step(&loop, inputs, roll: 0.9)
        #expect(!starts)
        inputs.isFlying = true
        starts = Self.step(&loop, inputs, seconds: 0.3, roll: 0.9)
        #expect(starts)
    }

    @Test func aFinishedShoutWaitsASecond() {
        var loop = CombatShoutLoop()
        loop.began()
        var inputs = Self.inputs()
        inputs.isShouting = true
        _ = Self.step(&loop, inputs, seconds: 5)
        #expect(loop.isShouting)
        inputs.isShouting = false
        _ = Self.step(&loop, inputs)
        #expect(!loop.isShouting)
        #expect(loop.wait == 1)
        loop.pass(0.5)
        let starts = Self.step(&loop, inputs, seconds: 0.4)
        #expect(!starts)
    }

    @Test func aRaceThatAimsWithItsHeadHasAWideCone() {
        func angle(_ aligns: Bool, _ tracks: Bool, _ heading: Float, speed: Float = 0) -> Float {
            CombatShoutLoop.aimAngle(
                alignsWithNode: aligns, tracksHead: tracks, headingMaximum: heading, speed: speed
            )
        }
        let normal = 15 * Float.pi / 180
        #expect(angle(false, true, 1) == normal)
        #expect(angle(true, false, 1) == normal)
        #expect(angle(true, true, .nan) == normal)
        #expect(angle(true, true, 1) == 0.9)
        #expect(angle(true, true, 1, speed: 5) == 0.5)
        #expect(angle(true, true, 0.1) == normal)
        #expect(angle(true, true, 3) == .pi / 2)
    }

    @Test func aPotionIsTriedFourTimesASecondAndDrunkEveryThree() {
        var loop = CombatPotionLoop()
        func isDue(after seconds: Float) -> Bool {
            loop.isDue(after: seconds)
        }
        #expect(isDue(after: 0.01))
        #expect(!isDue(after: 0.2))
        #expect(isDue(after: 0.05))
        loop.drank()
        #expect(!isDue(after: 2.9))
        #expect(isDue(after: 0.1))
    }
}
