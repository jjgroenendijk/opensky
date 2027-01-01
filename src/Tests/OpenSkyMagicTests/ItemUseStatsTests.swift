// The use and reading stats on the journal's Stats page (docs/skyrim/progression/statistics.md).

import OpenSkyConditions
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyInventoryInterface
@testable import OpenSkyMagic
@testable import OpenSkyMagicInterface
import OpenSkyQuestsInterface
import Testing

@MainActor
struct ItemUseStatsTests {
    private final class Camera {
        var isFirstPerson = true
    }

    private static let potion = FormID(0x0700)
    private static let ingredient = FormID(0x0701)

    @Test func eachUseRaisesTheStatOfWhatWasUsed() {
        #expect(ItemUseStats.stat(of: .potion, isFood: false, isPoison: false) == "Potions Used")
        #expect(ItemUseStats.stat(of: .potion, isFood: true, isPoison: false) == "Food Eaten")
        #expect(ItemUseStats.stat(of: .potion, isFood: false, isPoison: true) == nil)
        #expect(ItemUseStats.stat(of: .ingredient, isFood: false, isPoison: false)
            == "Ingredients Eaten")
        #expect(ItemUseStats.stat(of: .spell, isFood: false, isPoison: false) == nil)
    }

    @Test func aSkillBookIsNotABookRead() {
        #expect(ItemUseStats.bookStats(isSkillBook: true, taughtSpell: false)
            == ["Skill Books Read"])
        #expect(ItemUseStats.bookStats(isSkillBook: false, taughtSpell: true)
            == ["Books Read", "Spells Learned"])
    }

    @Test func drinkingAndEatingCountOnce() throws {
        let file = try ActiveEffectFixture.plugin(records: ActiveEffectFixture.effectRecords + [
            ActiveEffectFixture.ingestible(
                formID: Self.potion.rawValue, editorID: "TestPotion",
                effects: [.init(ActiveEffectFixture.restoreHealth, magnitude: 5)]
            ),
            ActiveEffectFixture.ingredient(
                formID: Self.ingredient.rawValue, editorID: "TestIngredient",
                effects: [.init(ActiveEffectFixture.restoreHealth, magnitude: 1)]
            )
        ])
        let plugin = ActiveEffectFixture.pluginName
        let inventory = FakeInventory(baselines: InventoryBaselineResolver.build(from: file))
        try inventory.add(Self.potion, count: 1, to: .player)
        try inventory.add(Self.ingredient, count: 1, to: .player)
        let world = FakeMagicWorld()
        world.inventory = inventory
        var data = MagicSessionData()
        data.effects = MagicEffectsData(
            values: FixedActorValues(),
            store: MagicEffectStore(plugins: [(plugin, file)]),
            pluginName: plugin,
            conditionRegistry: ConditionFunctionRegistry()
        )
        let coordinator = MagicCoordinator(world: world, data: data)
        _ = coordinator.itemUse.consumeMagicItem(Self.potion)
        _ = coordinator.itemUse.consumeMagicItem(Self.ingredient)
        let stats = try #require(coordinator.effects?.store.miscStats)
        #expect(stats.values == ["Potions Used": 1, "Ingredients Eaten": 1])
    }

    /// The entry list of a potion is asked again each second while its effect runs.
    @Test func aPotionRunsOnlyWhileItsEntryConditionsHold() throws {
        let file = try ActiveEffectFixture.plugin(records: ActiveEffectFixture.effectRecords + [
            ActiveEffectFixture.ingestible(
                formID: Self.potion.rawValue, editorID: "TestPotion",
                effects: [.init(
                    ActiveEffectFixture.fortifyResistFire, magnitude: 20, duration: 30,
                    conditions: ActiveEffectFixture.firstPersonCondition
                )]
            )
        ])
        let inventory = FakeInventory(baselines: InventoryBaselineResolver.build(from: file))
        try inventory.add(Self.potion, count: 1, to: .player)
        let world = FakeMagicWorld()
        world.inventory = inventory
        var registry = ConditionFunctionRegistry()
        ConditionFunctions.ConditionFunctionsCamera.installCamera(&registry)
        var effects = MagicEffectsData(
            values: FixedActorValues(),
            store: MagicEffectStore(plugins: [(ActiveEffectFixture.pluginName, file)]),
            pluginName: ActiveEffectFixture.pluginName,
            conditionRegistry: registry
        )
        effects.items = ItemDefinitionStore(file: file)
        let camera = Camera()
        effects.liveConditions = { _ in
            var live = ConditionContext(functions: registry)
            live.cameraRoom.playerIsFirstPerson = camera.isFirstPerson
            return live
        }
        var data = MagicSessionData()
        data.effects = effects
        let coordinator = MagicCoordinator(world: world, data: data)
        _ = coordinator.itemUse.consumeMagicItem(Self.potion)
        let drunk = try #require(coordinator.effects?.active(on: .player).first)
        #expect(!drunk.isSuspended)

        for holds in [false, true] {
            camera.isFirstPerson = holds
            for _ in 0 ..< Int(1 / ActiveEffectRuntime.fixedStepSeconds) + 1 {
                coordinator.withEffects { $0.step(over: [.player]) }
            }
            #expect(coordinator.effects?.active(on: .player).first?.isSuspended == !holds)
        }
    }

    /// An actor's own meal costs its item and counts for no statistic of the player.
    @Test func anActorEatsItsOwnItem() throws {
        let file = try ActiveEffectFixture.plugin(records: ActiveEffectFixture.effectRecords + [
            ActiveEffectFixture.ingestible(
                formID: Self.potion.rawValue, editorID: "TestPotion",
                effects: [.init(ActiveEffectFixture.restoreHealth, magnitude: 5)]
            )
        ])
        let plugin = ActiveEffectFixture.pluginName
        let inventory = FakeInventory(baselines: InventoryBaselineResolver.build(from: file))
        let key = ReferenceKey.plugin(name: plugin, objectID: 0x900)
        let base = FormID(0x901)
        let holder = InventoryHolder(key: key, owner: .actor(base: base))
        try inventory.add(Self.potion, count: 1, to: holder)
        let world = FakeMagicWorld()
        world.inventory = inventory
        world.holders[key] = ActorValueHolder(key: key, subject: .actor(base: base))
        var data = MagicSessionData()
        data.effects = MagicEffectsData(
            values: FixedActorValues(),
            store: MagicEffectStore(plugins: [(plugin, file)]),
            pluginName: plugin,
            conditionRegistry: ConditionFunctionRegistry()
        )
        let coordinator = MagicCoordinator(world: world, data: data)
        #expect(coordinator.itemUse.feed(key, Self.potion))
        #expect(inventory.count(of: Self.potion, in: holder) == 0)
        #expect(!coordinator.itemUse.feed(key, Self.potion), "none is left")
        #expect(coordinator.effects?.store.miscStats.values.isEmpty == true)
        let stranger = ReferenceKey.plugin(name: plugin, objectID: 0x902)
        #expect(!coordinator.itemUse.feed(stranger, Self.potion))
    }

    @Test func aTomeCountsItsFirstReadingAndItsSpell() throws {
        let coordinator = try MagicCoordinatorTests.castingWired(FakeMagicWorld())
        for _ in 0 ..< 2 {
            coordinator.controlPanels.readSpellTome(
                FormID(SpellbookFixture.Book.healingTome),
                spell: FormID(SpellbookFixture.Spell.healing)
            )
        }
        coordinator.spellTomes.readSkillBook(FormID(0x0700), skill: 12)
        let stats = try #require(coordinator.caster?.spellbook.store.miscStats)
        #expect(stats.values == ["Books Read": 1, "Spells Learned": 1, "Skill Books Read": 1])
    }
}

extension MagicCoordinator {
    /// The journal stat `name`, from the store the coordinator counts in.
    func journalStat(_ name: String) -> Int32 {
        (effects?.store ?? caster?.spellbook.store)?.miscStats.value(name) ?? -1
    }
}

/// A spell tome used from a menu's list, without the book menu.
@MainActor
struct SpellTomeLineTests {
    @Test func aTomeOfANewSpellLeavesItsHolder() throws {
        let tome = FormID(SpellbookFixture.Book.healingTome)
        let inventory = try FakeInventory(
            baselines: InventoryBaselineResolver.build(from: SpellbookFixture.plugin())
        )
        let holder = InventoryHolder(
            key: .plugin(name: SpellbookFixture.pluginName, objectID: 0x900),
            owner: .actor(base: FormID(0x901))
        )
        try inventory.add(tome, count: 2, to: holder)
        let world = FakeMagicWorld()
        #expect(MagicCoordinator(world: world).menuLines.readTomeLine(tome, from: holder) == nil)
        world.inventory = inventory
        let lines = try MagicCoordinatorTests.castingWired(world).menuLines
        #expect(lines.readTomeLine(tome, from: holder)?.isEmpty == true, "it has its own notice")
        #expect(inventory.count(of: tome, in: holder) == 1)
        #expect(lines.readTomeLine(tome, from: holder)?.isEmpty == false)
        #expect(inventory.count(of: tome, in: holder) == 1, "a known spell keeps the tome")
        #expect(lines.readTomeLine(FormID(0x0700), from: holder) == nil)
    }
}
