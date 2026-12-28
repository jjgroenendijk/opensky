// The melee state machine: draw and sheath follow clip annotations, attack
// phase follows graph events, and a stagger cancels the swing. Event names
// come from the behavior census over the install.

@testable import OpenSkyActorsInterface
import OpenSkyBehavior
@testable import OpenSkyCombat
import OpenSkyCombatInterface
import Testing

struct MeleeCombatStateTests {
    @Test func drawingMovesTheAttachmentOnTheClipAnnotationNotTheRequest() {
        var state = MeleeCombatState()

        let requested = state.request(sheathing: false)
        #expect(requested?.drawState == .drawing)
        // The weapon is still sheathed while the hand reaches for it.
        #expect(state.drawState.isWeaponInHand == false)
        #expect(requested?.movedAttachment == false)

        let moved = state.handle(CombatGraphNames.weaponDraw)
        #expect(moved?.drawState == .drawn)
        #expect(moved?.movedAttachment == true)
        #expect(state.drawState.isWeaponInHand)
    }

    @Test func sheathingKeepsTheWeaponInHandUntilTheAnnotation() {
        var state = MeleeCombatState()
        state.request(sheathing: false)
        state.handle(CombatGraphNames.weaponDraw)

        state.request(sheathing: true)
        #expect(state.drawState == .sheathing)
        #expect(state.drawState.isWeaponInHand)

        let moved = state.handle(CombatGraphNames.beginWeaponSheathe)
        #expect(moved?.movedAttachment == true)
        #expect(state.drawState == .sheathed)
    }

    /// The graph's end-of-equip transition is the backstop of the clip's mark.
    @Test func theGraphsOwnEquipTransitionAlsoReportsTheWeaponInHand() {
        var state = MeleeCombatState()
        state.request(sheathing: false)

        let moved = state.handle(CombatGraphNames.weapEquipOut)
        #expect(moved?.drawState == .drawn)
        #expect(moved?.movedAttachment == true)

        state.request(sheathing: true)
        let sheathed = state.handle(CombatGraphNames.unequipOut)
        #expect(sheathed?.drawState == .sheathed)
        #expect(sheathed?.movedAttachment == true)
    }

    /// The annotation is the early one and the transition the late one, so a
    /// clip that fires both must move the attachment exactly once.
    @Test func aClipThatFiresBothDrawEventsMovesTheAttachmentOnce() {
        var state = MeleeCombatState()
        state.request(sheathing: false)

        #expect(state.handle(CombatGraphNames.weaponDraw)?.movedAttachment == true)
        #expect(state.handle(CombatGraphNames.weapEquipOut)?.movedAttachment == false)
        #expect(state.drawState == .drawn)
    }

    /// A mark without a draw in progress changes nothing.
    @Test func aDrawAnnotationAfterTheSheathEndKeepsTheWeaponSheathed() {
        var state = drawn()
        state.request(sheathing: true)
        state.handle(CombatGraphNames.beginWeaponSheathe)
        state.handle(CombatGraphNames.unequipOut)

        #expect(state.handle(CombatGraphNames.weaponDraw) == nil)
        #expect(state.drawState == .sheathed)
        #expect(state.request(sheathing: false)?.drawState == .drawing)
    }

    @Test func attackPhaseFollowsTheFiredEvents() {
        var state = drawn()

        #expect(state.handle(CombatGraphNames.attackStart)?.attackPhase == .windup)
        #expect(state.handle(CombatGraphNames.preHitFrame)?.attackPhase == .swinging)

        let contact = state.handle(CombatGraphNames.hitFrame)
        #expect(contact?.attackPhase == .contact)
        #expect(contact?.hitFrame == HitFrameEvent(CombatGraphNames.hitFrame))
        #expect(state.contactCount == 1)

        state.endFrame()
        #expect(state.attackPhase == .recovery)
        #expect(state.handle(CombatGraphNames.attackStop)?.attackPhase == .idle)
    }

    /// A power attack with two weapons strikes three times in one swing.
    @Test func everyHitFrameOfASwingIsAContact() {
        var state = drawn()
        state.handle(CombatGraphNames.attackStart)
        #expect(state.handle("HitFrame.Left")?.hitFrame?.namesLeft == true)
        #expect(state.handle(CombatGraphNames.hitFrame)?.hitFrame?.namesLeft == false)
        state.endFrame()
        #expect(state.handle("HitFrame.Left")?.hitFrame != nil)
        #expect(state.contactCount == 3)
        #expect(state.swingID == 1)
        state.handle(CombatGraphNames.attackStop)
        #expect(state.handle(CombatGraphNames.hitFrame) == nil)
    }

    @Test func aSheathedWeaponCannotStartASwing() {
        var state = MeleeCombatState()
        #expect(state.handle(CombatGraphNames.attackStart) == nil)
        #expect(state.attackPhase == .idle)
        #expect(state.swingID == 0)
    }

    @Test func staggerCancelsTheSwingInFlight() {
        var state = drawn()
        state.handle(CombatGraphNames.attackStart)
        state.handle(CombatGraphNames.preHitFrame)

        state.handle(CombatGraphNames.staggerStart)
        #expect(state.isStaggering)
        #expect(state.attackPhase == .idle)
        // And no new swing starts while the stagger plays.
        #expect(state.handle(CombatGraphNames.attackStart) == nil)

        state.handle(CombatGraphNames.staggerStop)
        #expect(state.handle(CombatGraphNames.attackStart)?.attackPhase == .windup)
    }

    @Test func sheathingCancelsTheSwingInFlight() {
        var state = drawn()
        state.handle(CombatGraphNames.attackStart)

        state.request(sheathing: true)
        #expect(state.attackPhase == .idle)
    }

    @Test func blockingTracksItsOwnEdges() {
        var state = drawn()

        #expect(state.handle(CombatGraphNames.blockStart)?.attackPhase == .idle)
        #expect(state.isBlocking)
        // A repeated start is not an edge and reports no change.
        #expect(state.handle(CombatGraphNames.blockStart) == nil)

        state.handle(CombatGraphNames.blockStop)
        #expect(state.isBlocking == false)
        #expect(state.handle(CombatGraphNames.blockStop) == nil)
    }

    @Test func eachSwingGetsItsOwnIdentity() {
        var state = drawn()
        state.handle([
            CombatGraphNames.attackStart,
            CombatGraphNames.hitFrame,
            CombatGraphNames.attackStop
        ])
        let first = state.swingID
        state.handle([CombatGraphNames.attackStart, CombatGraphNames.hitFrame])

        #expect(state.swingID == first + 1)
        #expect(state.contactCount == 2)
    }

    @Test func unrecognizedNamesAreDroppedSilently() {
        var state = drawn()
        // Vanilla fires hundreds of names this machine has no business acting
        // on; the footstep tags are the ones it shares a stream with.
        #expect(state.handle("FootLeft") == nil)
        #expect(state.handle("SoundPlay.WPNBlade1HandSmallDraw") == nil)
        #expect(state.drawState == .drawn)
    }

    /// A state with the weapon out, which is what every attack test starts
    /// from.
    /// A kill cam that stops early ends the player's swing, so `GetAttackState` reads 0.
    @Test func clearingTheAttackEndsTheSwingInProgress() {
        var state = drawn()
        state.handle(CombatGraphNames.attackStart)
        state.handle(CombatGraphNames.hitFrame)
        state.clearAttack()
        #expect(state.attackPhase == .idle)
        #expect(!state.isChainWindowOpen)
    }

    private func drawn() -> MeleeCombatState {
        var state = MeleeCombatState()
        state.request(sheathing: false)
        state.handle(CombatGraphNames.weaponDraw)
        return state
    }
}
