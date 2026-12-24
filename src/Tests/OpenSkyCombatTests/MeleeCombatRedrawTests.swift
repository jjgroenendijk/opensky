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
        runtime.finishDraw()
        #expect(runtime.heldRightHand == .sword)

        runtime.weapon = MeleeWeaponProfile(damage: 10, reach: 1, handType: .spell)
        runtime.acceptFrame(MeleeIntent())
        #expect(world.raised.last == CombatGraphNames.unequip)
        #expect(world.variables[CombatGraphNames.rightHandType] == .int(9))
        runtime.handleGraphEvents([CombatGraphNames.unequipOut])
        runtime.acceptFrame(MeleeIntent())
        #expect(world.raised.last == CombatGraphNames.unequip)
    }

    /// A refused draw keeps the wish: the event goes out again until the clip plays.
    @Test func aRefusedDrawIsSentAgain() {
        let world = FakeMeleeWorld()
        let runtime = Self.runtime(world: world, damage: 10)
        runtime.acceptFrame(MeleeIntent(toggleWeaponDrawn: true))
        runtime.handleGraphEvents([])
        #expect(world.raised == [CombatGraphNames.weapEquip])
        world.drawClip = .refused
        world.attacker.refusesActions = true
        runtime.handleGraphEvents([])
        #expect(world.raised == [CombatGraphNames.weapEquip], "a paired move holds it back")
        world.attacker.refusesActions = false
        runtime.weapon = MeleeWeaponProfile(damage: 10, reach: 1, handType: .spell)
        runtime.handleGraphEvents([])
        #expect(world.raised == [CombatGraphNames.weapEquip, CombatGraphNames.magicEquip])
        runtime.handleGraphEvents([CombatGraphNames.magicEquipOut])
        #expect(runtime.state.drawState == .drawn)
        #expect(world.raised.count == 2, "the mark in the same frame ends the draw")
    }

    @Test func aRefusedSheatheIsSentAgain() {
        let world = FakeMeleeWorld()
        let runtime = Self.runtime(world: world, damage: 10)
        runtime.finishDraw()
        runtime.acceptFrame(MeleeIntent(toggleWeaponDrawn: true))
        world.drawClip = .refused
        runtime.handleGraphEvents([])
        #expect(world.raised.filter { $0 == CombatGraphNames.unequip }.count == 2)
        #expect(runtime.state.drawState == .sheathing)
        runtime.reset()
        runtime.handleGraphEvents([])
        #expect(world.raised.filter { $0 == CombatGraphNames.unequip }.count == 2)
    }

    /// `IsRecoiling` never stays 1 after a graph that would not play the recoil.
    @Test func aRefusedRecoilEnds() {
        let world = FakeMeleeWorld()
        let runtime = Self.runtime(world: world, damage: 10)
        for (isTaken, plays) in [(Bool?.none, true), (true, true), (false, false)] {
            runtime.beginRecoil(with: CombatGraphNames.recoilLargeStart)
            world.tookEvents[CombatGraphNames.recoilLargeStart] = isTaken
            runtime.handleGraphEvents([])
            #expect(runtime.actionFacts.isRecoiling == plays)
        }
    }

    /// The left hand has no equip animation of its own, so what it replaced stays until the
    /// next draw or sheathe. The right hand's change plays at once.
    @Test func aHandChangeWithTheWeaponOutKeepsTheFirstTypeItReplaced() {
        let world = FakeMeleeWorld()
        let runtime = Self.runtime(world: world, damage: 10)
        runtime.offHand = .shield
        runtime.acceptFrame(MeleeIntent(toggleWeaponDrawn: true))
        runtime.finishDraw()
        #expect(runtime.actionFacts.replacedHands.itemType(source: 0) == -1)
        runtime.offHand = .torch
        runtime.acceptFrame(MeleeIntent())
        runtime.offHand = .handToHand
        runtime.acceptFrame(MeleeIntent())
        #expect(runtime.actionFacts.replacedHands.itemType(source: 0) == 10)
        runtime.weapon = MeleeWeaponProfile(damage: 10, reach: 1, handType: .bow)
        runtime.acceptFrame(MeleeIntent())
        #expect(world.raised.last == CombatGraphNames.unequip)
        #expect(runtime.actionFacts.replacedHands.itemType(source: 0) == -1)
        #expect(runtime.actionFacts.replacedHands.itemType(source: 1) == -1)
    }

    /// A swimmer whose race cannot draw in the water draws once it is out of it
    /// (docs/skyrim/formats/race-data.md).
    @Test func aRefusedSwimmerDrawsOnlyOnLand() {
        let world = FakeMeleeWorld()
        let runtime = Self.runtime(world: world, damage: 10)
        world.attacker.refusesDraw = true
        runtime.acceptFrame(MeleeIntent(toggleWeaponDrawn: true))
        runtime.acceptFrame(MeleeIntent(attack: true))
        world.attacker.refusesDraw = false
        runtime.acceptFrame(MeleeIntent())
        #expect(world.raised.isEmpty, "the refused presses are spent")
        runtime.acceptFrame(MeleeIntent(toggleWeaponDrawn: true))
        #expect(world.raised == [CombatGraphNames.weapEquip])
    }

    @Test func aRefusedSwimmerCanStillSheathe() {
        let world = FakeMeleeWorld()
        let runtime = Self.runtime(world: world, damage: 10)
        runtime.finishDraw()
        world.attacker.refusesDraw = true
        runtime.acceptFrame(MeleeIntent())
        #expect(runtime.state.drawState == .drawn)
        runtime.setWeaponDrawn(true)
        runtime.acceptFrame(MeleeIntent())
        #expect(world.raised.isEmpty, "the weapon is out already")
        runtime.setWeaponDrawn(false)
        runtime.acceptFrame(MeleeIntent())
        #expect(world.raised.last == CombatGraphNames.unequip)
    }
}
