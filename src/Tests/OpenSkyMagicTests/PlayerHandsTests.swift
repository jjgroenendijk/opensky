// The player's hands through the coordinator: presses on scrolls and spells, and what comes
// back when a thing for both hands goes. See docs/skyrim/items/hands.md.

import Foundation
import OpenSkyConditions
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyInventoryInterface
@testable import OpenSkyMagic
import OpenSkyMagicFixtures
@testable import OpenSkyMagicInterface
import Testing

@MainActor
struct PlayerHandsTests {
    private typealias Fixture = InventoryBaselineFixture
    private static let shield = FormID(0x0A10)
    private static let dagger = FormID(0x0A11)
    private static let scroll = FormID(0x0500)
    private static let masterScroll = FormID(0x0501)

    /// The coordinator holds its world weakly, so the rig keeps it.
    @MainActor
    private struct Rig {
        let world: FakeMagicWorld
        let gear: HandGear
        let inventory: FakeInventory
        let coordinator: MagicCoordinator

        var hands: MagicCoordinator.PlayerHands {
            coordinator.playerHands
        }

        var forms: HeldForms {
            hands.forms(of: .player)
        }

        /// Puts an item on as the menus do: the hands are matched afterwards.
        func wear(_ item: FormID) throws {
            _ = try gear.equip(item, on: .player)
            coordinator.weaponEnchantments.equipmentChanged(on: .player)
        }

        func takeOff(_ item: FormID) {
            _ = gear.unequip(item, on: .player)
            coordinator.weaponEnchantments.equipmentChanged(on: .player)
        }

        /// Presses on a scroll's menu row.
        func press(_ item: FormID, _ press: HandPress) throws {
            let action = try #require(hands.action(for: item, press))
            #expect(hands.useScroll(item, action) != nil)
        }
    }

    /// A `SCRL` differs from a `SPEL` in its signature only, for what a hand reads.
    private static func scrollRecord(_ id: FormID, slot: UInt32) -> Data {
        var record = SpellbookFixture.spell(
            formID: id.rawValue, editorID: "Scroll\(id.rawValue)", equipType: slot,
            spit: SpellbookFixture.spit(type: 0, chargeTime: 0, casting: 1, delivery: 0),
            effects: [SpellbookFixture.EffectSpec(SpellbookFixture.restoreHealth, 5, 0)]
        )
        record.replaceSubrange(record.startIndex ..< record.startIndex + 4, with: Data("SCRL".utf8))
        return record
    }

    private func rig(copies: Int32 = 1) throws -> Rig {
        let world = FakeMagicWorld()
        let gear = HandGear()
        gear.hands = [
            Fixture.sword: .rightHand, Fixture.greatsword: .bothHands,
            Self.shield: .leftHand, Self.dagger: .rightHand
        ]
        gear.shields = [Self.shield]
        let inventory = try FakeInventory(baselines: Fixture.resolver())
        let carried = [Fixture.sword, Fixture.greatsword, Self.shield, Self.dagger]
        for item in carried + [Self.scroll, Self.masterScroll] {
            try inventory.add(item, count: copies, to: .player)
        }
        world.equipment = gear
        world.inventory = inventory
        let scrolls = [
            Self.scrollRecord(Self.scroll, slot: SpellbookFixture.Slot.eitherHand),
            Self.scrollRecord(Self.masterScroll, slot: SpellbookFixture.Slot.bothHands)
        ]
        let index = try SpellbookFixture.index(extraRecords: scrolls)
        var data = MagicSessionData()
        data.effects = MagicEffectsData(
            values: FixedActorValues(), store: SpellbookFixture.effectStore(index: index),
            pluginName: SpellbookFixture.pluginName,
            conditionRegistry: ConditionFunctionRegistry()
        )
        data.casting = try MagicCastingData(
            spellbook: SpellbookFixture.runtime(equipment: gear, extraRecords: scrolls).0,
            values: FixedActorValues(), spellPluginName: SpellbookFixture.pluginName,
            baselines: nil
        )
        let rig = Rig(
            world: world, gear: gear, inventory: inventory,
            coordinator: MagicCoordinator(world: world, data: data)
        )
        rig.hands.settle()
        return rig
    }

    @Test func aSwordAndAShieldComeBackAfterAGreatsword() throws {
        let rig = try rig()
        try rig.wear(Fixture.sword)
        try rig.wear(Self.shield)
        try rig.wear(Fixture.greatsword)
        #expect(rig.forms.fillsBoth)
        rig.takeOff(Fixture.greatsword)
        #expect(rig.forms.left == .item(Self.shield))
        #expect(rig.forms.right == .item(Fixture.sword))
        #expect(!rig.hands.memory(of: .player).holdsSomething)
    }

    @Test func aDaggerBringsBackOnlyTheShield() throws {
        let rig = try rig()
        try rig.wear(Fixture.sword)
        try rig.wear(Self.shield)
        try rig.wear(Fixture.greatsword)
        try rig.wear(Self.dagger)
        #expect(rig.forms.left == .item(Self.shield))
        #expect(rig.forms.right == .item(Self.dagger))
    }

    @Test func anItemThatIsGoneDoesNotComeBack() throws {
        let rig = try rig()
        try rig.wear(Fixture.sword)
        try rig.wear(Fixture.greatsword)
        try rig.inventory.remove(Fixture.sword, count: 1, from: .player)
        rig.takeOff(Fixture.greatsword)
        #expect(rig.forms.isEmpty)
    }

    @Test func oneScrollMovesBetweenTheHands() throws {
        let rig = try rig()
        try rig.press(Self.scroll, .rightAttack)
        #expect(rig.forms.left == nil)
        #expect(rig.forms.right != nil)
        #expect(rig.hands.readiedScrolls == [Self.scroll])
        try rig.press(Self.scroll, .leftAttack)
        #expect(rig.forms.left != nil)
        #expect(rig.forms.right == nil)
        try rig.press(Self.scroll, .leftAttack)
        #expect(rig.forms.isEmpty)
        #expect(rig.hands.readiedScrolls.isEmpty)
    }

    @Test func aSecondCopyGoesIntoTheOtherHand() throws {
        let rig = try rig(copies: 2)
        try rig.press(Self.scroll, .activate)
        #expect(rig.forms.left != nil)
        try rig.press(Self.scroll, .rightAttack)
        #expect(rig.forms.left == rig.forms.right)
        #expect(!rig.forms.fillsBoth)
        try rig.press(Self.scroll, .activate)
        #expect(rig.forms.isEmpty)
    }

    @Test func aScrollForBothHandsGivesTheWeaponsBack() throws {
        let rig = try rig()
        try rig.wear(Fixture.sword)
        try rig.wear(Self.shield)
        try rig.press(Self.masterScroll, .leftAttack)
        #expect(rig.forms.fillsBoth)
        #expect(rig.gear.equipped(on: .player).isEmpty)
        try rig.press(Self.masterScroll, .activate)
        #expect(rig.forms.left == .item(Self.shield))
        #expect(rig.forms.right == .item(Fixture.sword))
    }

    @Test func aSpellStaysInTheOtherHandAndComesOffWhereItWasPressed() throws {
        let rig = try rig()
        let key = SpellbookFixture.key(SpellbookFixture.Spell.healing)
        let book = try #require(rig.coordinator.caster?.spellbook)
        let spell = try #require(book.record(key))
        book.grant([key], to: .player)
        _ = rig.hands.use(spell, .activate)
        _ = rig.hands.use(spell, .activate)
        #expect(book.state(of: .player).hands(of: key) == .bothHands)
        #expect(rig.hands.use(spell, .rightAttack) == .putAway(spell: spell.displayName))
        #expect(book.state(of: .player).hands(of: key) == .leftHand)
        #expect(rig.hands.use(spell, .hotkey) != .idle)
        #expect(rig.hands.use(spell, .hotkey) == .idle)
    }

    @Test func clearingAHandTakesOutItemsAndSpells() throws {
        let rig = try rig()
        try rig.wear(Fixture.sword)
        try rig.press(Self.scroll, .leftAttack)
        rig.hands.clear(.leftHand)
        #expect(rig.forms == HeldForms(right: .item(Fixture.sword)))
        rig.hands.clear(.bothHands)
        #expect(rig.forms.isEmpty)
    }

    @Test func anItemWithNoHandHasNoAction() throws {
        #expect(try rig().hands.action(for: FormID(0x0FFF), .activate) == nil)
    }

    @Test func aBoundWeaponForOneHandGivesBackWhatItReplaced() throws {
        let rig = try rig()
        try rig.wear(Fixture.sword)
        let before = rig.forms
        try rig.wear(Self.dagger)
        rig.hands.boundWeaponReplaced(before, on: .player)
        #expect(rig.hands.memory(of: .player).underBound == HeldForms(right: .item(Fixture.sword)))
        _ = rig.gear.unequip(Self.dagger, on: .player)
        rig.hands.boundWeaponEnded(on: .player)
        #expect(rig.forms.right == .item(Fixture.sword))
        #expect(!rig.hands.memory(of: .player).holdsSomething)
    }

    @Test func aScrollComesBackAfterAGreatswordWhileACopyIsLeft() throws {
        let rig = try rig()
        try rig.press(Self.scroll, .leftAttack)
        try rig.wear(Fixture.greatsword)
        #expect(rig.forms.fillsBoth)
        rig.takeOff(Fixture.greatsword)
        #expect(rig.hands.readiedScrolls == [Self.scroll])
        try rig.wear(Fixture.greatsword)
        try rig.inventory.remove(Self.scroll, count: 1, from: .player)
        rig.takeOff(Fixture.greatsword)
        #expect(rig.forms.isEmpty)
    }

    /// The race of the rig holds one weapon, so its sword goes to the right hand only.
    @Test func aSwordHasAnActionForThePressedHand() throws {
        let rig = try rig()
        #expect(rig.hands.action(for: Fixture.sword, .rightAttack) == .ready(.rightHand))
    }
}
