// Which race spells give an actor a lasting look. Records are synthetic and
// built in code, never extracted game files.

import OpenSkyConditions
import OpenSkyFeaturesTesting
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyMagic
import OpenSkyMagicFixtures
@testable import OpenSkyMagicInterface
import Testing

@MainActor
struct MagicCoordinatorRaceEffectTests {
    private static let nord: UInt32 = 0x0900
    private static let villager: UInt32 = 0x0901

    /// The player starts with the lists of its record and race. A race change swaps only the
    /// spells of the race.
    @Test func aRaceChangeKeepsTheSpellsOfThePlayersRecord() throws {
        typealias Spell = SpellbookFixture.Spell
        let elf: UInt32 = 0x0902
        var data = MagicSessionData()
        let spellbook = try SpellbookFixture.runtime().0
        data.casting = try MagicCastingData(
            spellbook: spellbook,
            values: FixedActorValues(),
            spellPluginName: SpellbookFixture.pluginName,
            baselines: ActorSpellFixture.resolver(
                npcs: [ActorSpellFixture.npc(
                    formID: MenuRecordData.playerBase.rawValue, race: Self.nord,
                    spells: [Spell.flames, Spell.healing]
                )],
                races: [
                    ActorSpellFixture.race(
                        formID: Self.nord, spells: [Spell.dragonskin, Spell.healing]
                    ),
                    ActorSpellFixture.race(formID: elf, spells: [Spell.resistFire])
                ]
            )
        )
        let coordinator = MagicCoordinator(world: FakeMagicWorld(), data: data)
        func known() -> Set<ReferenceKey> {
            Set(spellbook.state(of: .player).known)
        }
        func keys(_ spells: UInt32...) -> Set<ReferenceKey> {
            Set(spells.map(SpellbookFixture.key))
        }

        coordinator.itemUse.grantPlayerSpells()
        #expect(known() == keys(Spell.flames, Spell.healing, Spell.dragonskin))
        spellbook.learn(SpellbookFixture.key(Spell.firebolt), on: .player)

        coordinator.itemUse.changeRace(of: .player, from: FormID(Self.nord), to: FormID(elf))
        #expect(known() == keys(Spell.flames, Spell.healing, Spell.firebolt, Spell.resistFire))
        #expect(coordinator.itemUse.recordSpells(of: .player, race: FormID(elf))
            == keys(Spell.flames, Spell.healing, Spell.resistFire))
        #expect(coordinator.itemUse.recordSpells(of: .player, race: nil)
            == keys(Spell.flames, Spell.healing, Spell.dragonskin))
    }

    /// An NPC swaps the spells of its race too, once it has a spell list.
    @Test func anNPCThatChangesRaceSwapsTheSpellsOfTheRace() throws {
        typealias Spell = SpellbookFixture.Spell
        let wolf: UInt32 = 0x0902
        var data = MagicSessionData()
        let spellbook = try SpellbookFixture.runtime().0
        data.casting = try MagicCastingData(
            spellbook: spellbook, values: FixedActorValues(),
            spellPluginName: SpellbookFixture.pluginName,
            baselines: ActorSpellFixture.resolver(
                npcs: [ActorSpellFixture.npc(
                    formID: Self.villager, race: Self.nord, spells: [Spell.flames]
                )],
                races: [
                    ActorSpellFixture.race(formID: Self.nord, spells: [Spell.healing]),
                    ActorSpellFixture.race(formID: wolf, spells: [Spell.resistFire])
                ]
            )
        )
        let coordinator = MagicCoordinator(world: FakeMagicWorld(), data: data)
        let holder = ActorValueHolder(
            key: SpellbookFixture.key(Self.villager),
            subject: .actor(base: FormID(Self.villager))
        )
        let itemUse = coordinator.itemUse
        itemUse.changeRace(of: holder, from: FormID(Self.nord), to: FormID(wolf))
        #expect(spellbook.state(of: holder).known.isEmpty)

        itemUse.grantAuthoredSpells(to: holder)
        itemUse.changeRace(of: holder, from: FormID(Self.nord), to: FormID(wolf))
        #expect(Set(spellbook.state(of: holder).known)
            == Set([Spell.flames, Spell.resistFire].map(SpellbookFixture.key)))
    }

    /// A race power, such as Dragonskin, shows its look only while it is cast.
    /// Only the race's abilities give a lasting one.
    @Test func onlyTheRacesAbilitiesGiveALastingLook() throws {
        let index = try SpellbookFixture.index()
        var data = MagicSessionData()
        data.effects = MagicEffectsData(
            values: FixedActorValues(),
            store: SpellbookFixture.effectStore(index: index),
            pluginName: SpellbookFixture.pluginName,
            conditionRegistry: ConditionFunctionRegistry()
        )
        let spells = [SpellbookFixture.Spell.dragonskin, SpellbookFixture.Spell.resistFire]
        data.casting = try MagicCastingData(
            spellbook: SpellbookFixture.runtime().0,
            values: FixedActorValues(),
            spellPluginName: SpellbookFixture.pluginName,
            baselines: ActorSpellFixture.resolver(
                npcs: [ActorSpellFixture.npc(formID: Self.villager, race: Self.nord)],
                races: [ActorSpellFixture.race(formID: Self.nord, spells: spells)]
            )
        )
        let coordinator = MagicCoordinator(world: FakeMagicWorld(), data: data)
        let links = coordinator.raceEffects.raceEffectLinks(
            base: FormID(Self.villager), actor: SpellbookFixture.key(Self.villager)
        )
        // Resist Fire has two entries; Dragonskin's entries are left out.
        #expect(links.count == 2)
    }
}
