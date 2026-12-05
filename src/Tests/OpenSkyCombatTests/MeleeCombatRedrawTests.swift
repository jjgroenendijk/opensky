// What the melee runtime does when the right hand changes while the weapon is out.

@testable import OpenSkyActorsInterface
@testable import OpenSkyBehavior
@testable import OpenSkyCombat
import OpenSkyCombatFixtures
@testable import OpenSkyCombatInterface
import Testing

extension MeleeCombatRuntimeTests {
    /// Fists, a staff, a spell, or a torch in place of a weapon sheathes and stays away.
    @Test func aSpellThatReplacesADrawnSwordSheathesAndStaysAway() {
        let world = FakeMeleeWorld()
        let runtime = Self.runtime(world: world, damage: 10)
        runtime.weapon = MeleeWeaponProfile(damage: 10, reach: 1, handType: .sword)
        runtime.acceptFrame(MeleeIntent(toggleWeaponDrawn: true))
        runtime.handleGraphEvents(Self.drawEvents)
        #expect(runtime.heldRightHand == .sword)

        runtime.weapon = MeleeWeaponProfile(damage: 10, reach: 1, handType: .spell)
        runtime.acceptFrame(MeleeIntent())
        #expect(world.raised.suffix(2) == [
            CombatGraphNames.weaponSheathe,
            CombatGraphNames.unequip
        ])
        #expect(world.variables[CombatGraphNames.rightHandType] == .int(9))
        runtime.handleGraphEvents([CombatGraphNames.unequipOut])
        runtime.acceptFrame(MeleeIntent())
        #expect(world.raised.last == CombatGraphNames.unequip)
    }
}
