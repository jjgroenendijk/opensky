// The game's range gate before a melee attack: the distance now below the reach plus the
// attack's travel plus 512 (docs/engine/attack-data.md#the-ais-pick).

@testable import OpenSkyCombat
import Testing

@MainActor
struct AttackRangeGateTests {
    @Test func theGateOpensJustInsideReachPlus512() {
        let reach = CombatBehaviorFixture.reach
        let inside = CombatBehaviorFixture.inputs(distance: reach + 511)
        let outside = CombatBehaviorFixture.inputs(distance: reach + 512)
        #expect(inside.passesAttackRangeGate())
        #expect(!outside.passesAttackRangeGate())
        #expect(outside.passesAttackRangeGate(travel: 10))
    }

    @Test func anArcherIsNotGated() {
        var far = CombatBehaviorFixture.inputs(distance: 5000)
        #expect(!far.passesAttackRangeGate())
        far.archery = NPCArcheryRange(style: .neutral, radius: 30)
        #expect(far.passesAttackRangeGate())
    }
}
