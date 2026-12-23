// The combat state that conditions read: melee phases and NPC behaviour phases map
// onto `ActorActionFacts`.

import Foundation
import OpenSkyActorsInterface
@testable import OpenSkyCombat
import OpenSkyCombatInterface
import Testing

struct CombatActionFactsTests {
    @Test func meleePhasesMapOntoAttackStates() {
        #expect(MeleeAttackPhase.idle.attackState == .none)
        #expect(MeleeAttackPhase.windup.attackState == .draw)
        #expect(MeleeAttackPhase.swinging.attackState == .swing)
        #expect(MeleeAttackPhase.contact.attackState == .hit)
        #expect(MeleeAttackPhase.recovery.attackState == .followThrough)
    }

    @Test func bowShotPhasesMapOntoTheBowAttackStates() {
        #expect(ArcheryShotPhase.idle.attackState == .none)
        #expect(ArcheryShotPhase.nocked.attackState == .drawingBow)
        #expect(ArcheryShotPhase.drawing.attackState == .drawingBow)
        #expect(ArcheryShotPhase.drawn.attackState == .holdingBowDrawn)
        #expect(ArcheryShotPhase.loosed.attackState == .loosingArrow)
        #expect(ActorAttackState.loosingArrow.rawValue == 12)
    }

    @Test func thePlayerGuardAndStaggerComeFromTheGraphEvents() {
        var state = MeleeCombatState()
        state.handle(CombatGraphNames.blockStart)
        #expect(state.actionFacts.isBlocking)
        #expect(state.actionFacts.wantsBlocking)
        #expect(!state.actionFacts.isStaggered)
    }

    @Test func thePlayerRecoilsFromItsStartToTheGraphsStop() {
        var state = MeleeCombatState()
        state.beginRecoil()
        #expect(state.actionFacts.isRecoiling)
        state.handle(CombatGraphNames.recoilStop)
        #expect(!state.actionFacts.isRecoiling)
        state.beginRecoil()
        state.dropRecoil()
        #expect(!state.actionFacts.isRecoiling)
    }

    @Test func behaviourPhasesMapOntoActionFacts() {
        #expect(CombatBehaviorPhase.blocking.actionFacts.isBlocking)
        #expect(CombatBehaviorPhase.fleeing.actionFacts.isFleeing)
        #expect(CombatBehaviorPhase.staggered.actionFacts.isStaggered)
        #expect(CombatBehaviorPhase.windup.actionFacts.attackState == .draw)
        #expect(CombatBehaviorPhase.approaching.actionFacts == .still)
    }
}
