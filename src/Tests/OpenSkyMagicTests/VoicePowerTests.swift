// A power readied from the magic menu goes to the voice slot, and the shout button casts
// it. Records are `SpellbookFixture`'s greater power.

import OpenSkyFeaturesTesting
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
@testable import OpenSkyMagic
import OpenSkyMagicFixtures
import OpenSkyMagicInterface
import Testing

@MainActor
struct VoicePowerTests {
    private static let power = SpellbookFixture.key(SpellbookFixture.Spell.dragonskin)

    private func readied(_ world: FakeMagicWorld) throws -> MagicCoordinator {
        let coordinator = try MagicCoordinatorTests.castingWired(world)
        let caster = try #require(coordinator.caster)
        caster.spellbook.grant([Self.power], to: .player)
        coordinator.controlPanels.selectNextKnownSpell()
        coordinator.controlPanels.useSelectedSpell(.rightAttack)
        return coordinator
    }

    private func press(_ coordinator: MagicCoordinator) {
        for held in [true, true, false] {
            _ = coordinator.shoutVoice.advanceShout(
                held: held, delta: 0.1, events: [], isPlayerControlled: true
            )
        }
    }

    @Test func readyingAPowerFillsTheVoiceSlotAndNoHand() throws {
        let world = FakeMagicWorld()
        world.shoutKnowledge.equipped = .plugin(name: "base.esm", objectID: 0x900)
        let coordinator = try readied(world)
        #expect(world.shoutKnowledge.equippedPower == Self.power)
        #expect(world.shoutKnowledge.equipped == nil)
        let book = try #require(coordinator.caster).spellbook.state(of: .player)
        #expect(book.hands(of: Self.power).isEmpty)
    }

    @Test func theShoutButtonCastsThePowerOnceAPress() throws {
        let world = FakeMagicWorld()
        let coordinator = try readied(world)
        press(coordinator)
        #expect(world.spellCasts == [Self.power])
        // A greater power works once a day.
        press(coordinator)
        #expect(world.spellCasts == [Self.power])
    }

    @Test func equippingAShoutTakesThePowerOutOfTheSlot() throws {
        let world = FakeMagicWorld()
        _ = try readied(world)
        world.changeShoutKnowledge(.equip(.plugin(name: "base.esm", objectID: 0x900)))
        #expect(world.shoutKnowledge.equippedPower == nil)
    }
}
