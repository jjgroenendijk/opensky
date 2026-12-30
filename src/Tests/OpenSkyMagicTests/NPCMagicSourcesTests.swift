// What an NPC could cast in a fight: its known spells and the staffs it carries
// (docs/skyrim/combat/magic-choice.md).

import OpenSkyActorsInterface
import OpenSkyFeaturesTesting
import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyMagic
import OpenSkyMagicFixtures
import OpenSkyMagicInterface
import Testing

@MainActor
struct NPCMagicSourcesTests {
    private typealias Spell = SpellbookFixture.Spell
    private static let mage = ActorValueHolder(
        key: .plugin(name: "base.esm", objectID: 0x0910),
        subject: .actor(base: FormID(0x0F02)), cell: nil
    )

    private let coordinator: MagicCoordinator
    private let caster: CasterRuntime

    init() throws {
        coordinator = try MagicCoordinatorTests.castingWired(FakeMagicWorld())
        caster = try #require(coordinator.caster)
        for spell in [Spell.flames, Spell.fastHealing] {
            _ = caster.spellbook.learn(SpellbookFixture.key(spell), on: Self.mage)
        }
    }

    private func sources(heldOnly: Bool) -> [ReferenceKey: NPCMagicSource] {
        Dictionary(
            uniqueKeysWithValues: coordinator.npcSources
                .sources(of: Self.mage, heldOnly: heldOnly).map { ($0.key, $0) }
        )
    }

    @Test func theSpellsShowTheirHandsAndTheOnesTheyAreIn() throws {
        let healing = SpellbookFixture.key(Spell.fastHealing)
        let flames = SpellbookFixture.key(Spell.flames)
        #expect(sources(heldOnly: true).isEmpty)
        try caster.spellbook.equip(healing, in: .left, on: Self.mage)
        let all = sources(heldOnly: false)
        #expect(Set(all.keys) == [healing, flames])
        #expect(all[healing]?.heldIn == [.left])
        #expect(all[flames]?.heldIn.isEmpty == true)
        #expect(all.values.allSatisfy { $0.origin == .spell && $0.copies == nil })
        #expect(all.values.allSatisfy { $0.hands != nil })
        #expect(Set(sources(heldOnly: true).keys) == [healing])
    }

    @Test func aMageWithoutStaffsHasNoCharge() {
        #expect(coordinator.npcSources.staffCharges(of: Self.mage).isEmpty)
        #expect(!coordinator.npcSources.isRunning(.generated(1), on: Self.mage))
    }

    @Test func withoutACasterThereIsNothingToCast() {
        let bare = MagicCoordinator(world: FakeMagicWorld())
        #expect(bare.npcSources.sources(of: Self.mage, heldOnly: false).isEmpty)
        #expect(!bare.npcSources.holds(ConditionList(), subject: nil, target: nil))
    }

    @Test func anEmptyConditionListHoldsForAnyObject() throws {
        let wired = try MagicCoordinatorTests.effectsWired(FakeMagicWorld())
        #expect(wired.npcSources.holds(ConditionList(), subject: Self.mage.key, target: nil))
    }
}
