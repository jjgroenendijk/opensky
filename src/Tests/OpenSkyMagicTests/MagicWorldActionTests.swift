// What a running effect makes the world do: a portal, a bound weapon, and the skill of a heal.
// See docs/skyrim/magic/archetypes.md.

import Foundation
import OpenSkyActorsInterface
import OpenSkyConditions
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyInventoryInterface
@testable import OpenSkyMagic
import OpenSkyMagicFixtures
@testable import OpenSkyMagicInterface
import OpenSkyProgressionInterface
import Testing

@MainActor
struct MagicWorldActionTests {
    private typealias Archetype = ActiveEffectFixture.Archetype
    private static let portalSummon: UInt32 = 0x90
    private static let boundSword: UInt32 = 0x91
    private static let portalArt: UInt32 = 0x92
    private static let creature = ReferenceKey.generated(1)
    /// The word of `MGEF DATA` that links the Hit Effect Art.
    private static let artWord = 24

    private let world = FakeMagicWorld()

    private static var records: [Data] {
        var summon = ActiveEffectFixture.data(
            associatedItem: Archetype.summonedActor, archetype: 18
        )
        let start = artWord * 4
        summon.replaceSubrange(start ..< start + 4, with: ESMFixture.u32(portalArt))
        return [
            ActiveEffectFixture.magicEffect(
                formID: portalSummon, editorID: "PortalSummon", name: "Summon", data: summon
            ),
            ActiveEffectFixture.magicEffect(
                formID: boundSword, editorID: "BoundSword", name: "Bound Sword",
                data: ActiveEffectFixture.data(
                    associatedItem: InventoryBaselineFixture.sword.rawValue, archetype: 17
                )
            )
        ]
    }

    private func makeCoordinator() throws -> MagicCoordinator {
        let file = try ActiveEffectFixture.plugin(
            records: ActiveEffectFixture.effectRecords + ActiveEffectFixture.archetypeRecords
                + Self.records
        )
        var data = MagicSessionData()
        data.effects = MagicEffectsData(
            values: FixedActorValues(),
            store: MagicEffectStore(plugins: [(ActiveEffectFixture.pluginName, file)]),
            pluginName: ActiveEffectFixture.pluginName,
            conditionRegistry: ConditionFunctionRegistry()
        )
        data.casting = try MagicCastingData(
            spellbook: SpellbookFixture.runtime().0, values: FixedActorValues(),
            spellPluginName: SpellbookFixture.pluginName, baselines: nil
        )
        return MagicCoordinator(world: world, data: data)
    }

    private static func cast(_ effect: UInt32, _ coordinator: MagicCoordinator) {
        _ = coordinator.withEffects { runtime in
            runtime.apply(
                [MagicItemEffect(
                    effect: FormID(effect), magnitude: 10, area: 0, duration: 60,
                    conditions: ConditionList()
                )],
                fromPlugin: ActiveEffectFixture.pluginName,
                source: ActiveEffectSource(
                    kind: .spell, record: SpellbookFixture.key(SpellbookFixture.Spell.firebolt)
                ),
                caster: .player, on: .player
            )
        }
    }

    /// The creature waits for the event of the art, and then for its own arrival clip.
    @Test func aSummonComesThroughItsPortal() throws {
        world.portalID = 5
        world.clipStart = true
        let coordinator = try makeCoordinator()
        Self.cast(Self.portalSummon, coordinator)
        #expect(world.summoned.isEmpty)
        #expect(world.portalLog.saved.count == 1)

        world.portalEvents = SummonPortalEvents(placesActor: true)
        coordinator.summonCommands.advanceCommanded(delta: 0.1)
        #expect(world.summoned.map(\.base) == [FormID(Archetype.summonedActor)])
        #expect(coordinator.commanded.map(\.actor) == [Self.creature])
        #expect(coordinator.isArriving(Self.creature))
        coordinator.endArrival(of: Self.creature)
        #expect(!coordinator.isArriving(Self.creature))

        world.portalEvents = SummonPortalEvents(hasEnded: true)
        coordinator.summonCommands.advanceCommanded(delta: 0.1)
        #expect(world.closedPortals == [5])
        #expect(world.portalLog.saved.isEmpty)
    }

    @Test func aLoadedPortalOpensAgainAtItsTime() throws {
        world.portalID = 5
        let coordinator = try makeCoordinator()
        Self.cast(Self.portalSummon, coordinator)
        coordinator.summonCommands.restoreBonds()
        #expect(world.portalLog.skipped == [5: 0])
        #expect(coordinator.summonPortals.count == 1)
    }

    @Test func aBoundWeaponComesAndGoesWithItsEffect() throws {
        let sword = InventoryBaselineFixture.sword
        let inventory = try FakeInventory(baselines: InventoryBaselineFixture.resolver())
        let gear = HandGear()
        gear.hands = [sword: .rightHand]
        world.inventory = inventory
        world.equipment = gear
        let coordinator = try makeCoordinator()
        Self.cast(Self.boundSword, coordinator)
        #expect(inventory.count(of: sword, in: .player) == 1)
        #expect(gear.equipped(on: .player) == [sword])
        #expect(coordinator.itemUse.dispelEffects(on: .player) { _ in true } == 1)
        #expect(inventory.count(of: sword, in: .player) == 0)
    }

    /// Only a spell teaches; the healing of any other source does not.
    @Test func aHealingSpellTeachesByWhatItRestored() throws {
        let coordinator = try makeCoordinator()
        for record in [SpellbookFixture.key(SpellbookFixture.Spell.fastHealing), .generated(9)] {
            _ = coordinator.withEffects { runtime in
                runtime.healing.append(MagicHealingUse(
                    caster: .player, source: ActiveEffectSource(kind: .spell, record: record),
                    skill: 22, amount: 15
                ))
            }
        }
        #expect(world.skillUses.map(\.amount) == [15])
    }
}
