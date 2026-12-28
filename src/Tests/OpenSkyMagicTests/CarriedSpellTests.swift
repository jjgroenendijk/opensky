// When the effects of abilities and diseases start and end. Records are synthetic and built
// in code, never extracted game files.
// See docs/skyrim/magic/active-effects.md#effects-of-abilities.

import OpenSkyConditions
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyMagic
import OpenSkyMagicFixtures
@testable import OpenSkyMagicInterface
import Testing

@MainActor
struct CarriedSpellTests {
    private typealias Spell = SpellbookFixture.Spell

    private static let nord: UInt32 = 0x0900
    private static let villager: UInt32 = 0x0901
    private static let disease = SpellbookFixture.key(Spell.rockjoint)
    private static let ability = SpellbookFixture.key(Spell.resistFire)
    private static let npc = ActorValueHolder(
        key: .plugin(name: SpellbookFixture.pluginName, objectID: 0x9000),
        subject: .actor(base: FormID(villager))
    )

    private let world = FakeMagicWorld()
    private let recorder = StoryEventRecorder()
    private let coordinator: MagicCoordinator

    init() throws {
        let index = try SpellbookFixture.index()
        var data = MagicSessionData()
        data.effects = MagicEffectsData(
            values: FixedActorValues(),
            store: SpellbookFixture.effectStore(index: index),
            pluginName: SpellbookFixture.pluginName,
            conditionRegistry: ConditionFunctionRegistry()
        )
        data.casting = try MagicCastingData(
            spellbook: SpellbookFixture.runtime().0,
            values: FixedActorValues(),
            spellPluginName: SpellbookFixture.pluginName,
            baselines: ActorSpellFixture.resolver(
                npcs: [ActorSpellFixture.npc(formID: Self.villager, race: Self.nord, spells: [])],
                races: [ActorSpellFixture.race(formID: Self.nord, spells: [Spell.resistFire])]
            )
        )
        coordinator = MagicCoordinator(world: world, data: data, storyEvents: recorder)
    }

    private func live(on holder: ActorValueHolder) -> Set<ReferenceKey> {
        Set(coordinator.effects?.active(on: holder).map(\.source.record) ?? [])
    }

    private func step() {
        coordinator.carriedSpells.maintainCarriedEffects(delta: 0.1)
    }

    /// The race's ability starts with the body. One that a script ended stays away until the
    /// body is built again, and an actor that leaves loses every effect.
    @Test func aBodyStartsTheAbilitiesOfItsRace() {
        world.bodies = [Self.npc]
        world.holders[Self.npc.key] = Self.npc
        step()
        #expect(live(on: Self.npc) == [Self.ability])

        coordinator.carriedSpells.endRemoved(Self.ability, on: Self.npc)
        step()
        #expect(live(on: Self.npc).isEmpty)

        #expect(coordinator.carriedSpells.contract(Self.disease, on: Self.npc))
        world.bodies = []
        step()
        #expect(live(on: Self.npc) == [Self.disease], "dead, but its body is loaded")
        world.holders = [:]
        step()
        #expect(live(on: Self.npc).isEmpty)

        world.bodies = [Self.npc]
        world.holders[Self.npc.key] = Self.npc
        step()
        #expect(live(on: Self.npc) == [Self.ability])
    }

    @Test func aQuestAliasGivesItsAbilityToANewBody() {
        world.bodies = [Self.npc]
        world.aliasSpells[Self.npc.key] = [Self.disease]
        step()
        #expect(live(on: Self.npc) == [Self.ability, Self.disease])
    }

    /// A caught disease is only effects, so the spellbook stays empty.
    @Test func aCaughtDiseaseIsNotAKnownSpell() {
        let carried = coordinator.carriedSpells
        #expect(carried.contract(Self.disease, on: .player))
        #expect(!carried.contract(Self.disease, on: .player), "one is live already")
        #expect(!carried.contract(Self.ability, on: .player), "no disease")
        #expect(live(on: .player) == [Self.disease])
        #expect(coordinator.caster?.spellbook.state(of: .player).known.isEmpty == true)
        #expect(recorder.events.isEmpty, "contact sends no INFC")
    }

    /// The cures ask for the source's kind; a disease counts whatever gave it.
    @Test func aCureSeesTheDiseaseBehindACarriedEffect() {
        let source = ActiveEffectSource(kind: .ability, record: Self.disease)
        #expect(coordinator.archetypeLookups.category(of: source) == .disease)
        let other = ActiveEffectSource(kind: .ability, record: Self.ability)
        #expect(coordinator.archetypeLookups.category(of: other) == .other)
        #expect(MagicArchetypeRule.rule(for: .cureAddiction) == .dispel(.addiction))
    }

    /// `AddSpell` sends `INFC` when an effect lands, and `RemoveSpell` always sends `CURE`,
    /// which names no actor.
    @Test func onlyScriptedChangesOfADiseaseSendStoryEvents() {
        let carried = coordinator.carriedSpells
        #expect(carried.startAdded(Self.disease, on: Self.npc))
        #expect(!carried.startAdded(Self.disease, on: Self.npc))
        #expect(carried.startAdded(Self.ability, on: Self.npc))
        #expect(!carried.startAdded(SpellbookFixture.key(Spell.healing), on: Self.npc))
        #expect(recorder.events("INFC").map(\.actor1) == [Self.npc.key])

        carried.endRemoved(Self.disease, on: Self.npc)
        carried.endRemoved(Self.disease, on: Self.npc)
        carried.endRemoved(Self.ability, on: Self.npc)
        #expect(recorder.events("CURE").map(\.actor1) == [nil, nil])
        #expect(live(on: Self.npc).isEmpty)
    }
}
