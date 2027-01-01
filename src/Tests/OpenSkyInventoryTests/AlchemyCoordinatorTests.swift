// Alchemy through the inventory shell: a lab opens with no recipes, chosen
// ingredients brew one registered potion, eating and brewing teach effects, the
// perks change counts, and a poison goes on the drawn weapon.

import Foundation
import OpenSkyConditions
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyInventory
@testable import OpenSkyInventoryInterface
@testable import OpenSkyMagicInterface
import OpenSkyProgressionInterface
import OpenSkyQuestsInterface
@testable import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct AlchemyCoordinatorTests {
    private typealias Fixture = AlchemyFixture

    private struct Harness {
        let coordinator: InventoryCoordinator
        let world: FakeAlchemyWorld
        let references: FakeWorldReferences
        let conditions: CraftingSessionTests.FakeConditions
        let skills: CraftingSessionTests.FakeSkills

        let inventory: InventoryRuntime
        let store: WorldStateStore
    }

    private static func harness() throws -> Harness {
        let store = WorldStateStore()
        let inventory = try InventoryRuntime(store: store, baselines: Fixture.resolver())
        let references = FakeWorldReferences(entries: [], cell: WorldItemRuntimeTests.cell)
        let world = FakeAlchemyWorld()
        let conditions = CraftingSessionTests.FakeConditions()
        let skills = CraftingSessionTests.FakeSkills()
        var data = InventorySessionData(
            items: WorldItemRuntime(inventory: inventory, references: references)
        )
        data.equipment = try EquipmentCatalog.build(from: Fixture.file())
        data.alchemy.effects = try Fixture.effects()
        data.alchemy.pluginName = Fixture.pluginName
        let coordinator = InventoryCoordinator(
            world: world,
            lockWorld: FakeLockWorld(),
            data: data,
            seams: InventorySeams(recipeConditions: conditions, skillUses: skills)
        )
        coordinator.alchemySelection = []
        return Harness(
            coordinator: coordinator, world: world, references: references,
            conditions: conditions, skills: skills, inventory: inventory, store: store
        )
    }

    private static func carry(_ items: [FormID], _ harness: Harness, count: Int32 = 1) throws {
        for item in items {
            try harness.inventory.add(item, count: count, to: .player)
        }
    }

    @Test func isCraftingFollowsTheOpenSession() throws {
        let coordinator = try Self.harness().coordinator
        #expect(!coordinator.isCrafting)
        coordinator.crafting = try CraftingSessionTests.harness().session
        #expect(coordinator.isCrafting)
        #expect(!coordinator.craftingReadout.craftingSnapshot.recipes.isEmpty)
        coordinator.craftingBench.closeCraftingSession()
        #expect(!coordinator.isCrafting)
    }

    /// A recipe row names the item it makes and each component with both counts.
    @Test func aRecipeRowCarriesItsItemAndComponents() throws {
        let harness = try Self.harness()
        let station = try CraftingSessionTests.harness()
        try station.inventory.add(InventoryBaselineFixture.lockpick, count: 1, to: .player)
        harness.coordinator.crafting = station.session
        let snapshot = harness.coordinator.craftingReadout.craftingSnapshot
        let sword = try #require(snapshot.recipes
            .first { $0.created == InventoryBaselineFixture.sword })
        let part = try #require(sword.requirements.last)
        #expect(part.needed == 2)
        #expect(part.owned == 1)
        #expect(part.text.hasPrefix("2 "))
        #expect(part.text.hasSuffix(" (1)"))
        #expect(snapshot.description?.isEmpty == false)
    }

    @Test func aCraftAtTheOpenStationMakesTheItem() throws {
        let harness = try Self.harness()
        let station = try CraftingSessionTests.harness()
        try station.inventory.add(InventoryBaselineFixture.lockpick, count: 2, to: .player)
        harness.coordinator.crafting = station.session
        let outcome = harness.coordinator.craftingBench.craft(CraftingSessionTests.swordRecipe)
        guard case .crafted(count: 1, item: _) = outcome else {
            Issue.record("no craft: \(outcome)")
            return
        }
        #expect(station.inventory.count(of: InventoryBaselineFixture.sword, in: .player) == 1)
    }

    @Test func craftingWithNoOpenStationSaysSo() throws {
        let coordinator = try Self.harness().coordinator
        let recipe = ResolvedFormID(plugin: "Base.esm", objectID: 0x10)
        #expect(coordinator.readoutLines
            .craftLine(recipe, texts: .vanilla) == "No crafting station is open.")
    }

    @Test func anOutcomeReadsAsTheLineItShows() throws {
        let coordinator = try Self.harness().coordinator
        #expect(coordinator.readoutLines.text(of: .nothingToDrop) == ItemActionOutcome.nothingToDrop
            .text)
    }

    @Test func aBrewUsesOneOfEachAndRegistersThePotion() throws {
        let harness = try Self.harness()
        try Self.carry([Fixture.wheat, Fixture.flower], harness, count: 2)
        let lab = harness.coordinator
        lab.alchemyLab.toggleAlchemyIngredient(Fixture.wheat)
        let picked = lab.alchemyLab.toggleAlchemyIngredient(Fixture.flower)
        #expect(picked.text.contains("Potion of Restore Health"))
        let card = try #require(lab.alchemyLab.potionCard)
        #expect(card.name == "Potion of Restore Health" && card.kind == "Potion")
        #expect(card.value == 5 && !card.effects.isEmpty)
        let outcome = lab.alchemyLab.brewChosenIngredients()
        guard case let .brewed(count, item, value, discovered) = outcome else {
            Issue.record("no brew: \(outcome)")
            return
        }
        #expect(count == 1 && item == "Potion of Restore Health" && value == 5)
        #expect(discovered.count == 1)
        #expect(lab.alchemyLab.notice(of: outcome).hasPrefix("Created Potion of Restore Health\n"))
        let potion = try #require(lab.alchemyLab.createdPotions.potions.first)
        #expect(harness.inventory.count(of: potion.id, in: .player) == 1)
        #expect(harness.inventory.count(of: Fixture.wheat, in: .player) == 1)
        #expect(harness.inventory.baselines.items.ingestibles[potion.id.rawValue] != nil)
        #expect(lab.alchemyLab.ingredientKnowledge.knows(0, of: Fixture.flower))
        #expect(harness.store.miscStats.value("Potions Mixed") == 1)
        // Value 5 plus 1 for the created potion (UESP "Skyrim:Leveling").
        #expect(harness.skills.uses.map(\.amount) == [6])
        let alchemy = InventoryCoordinator.AlchemyLab.alchemySkill
        #expect(harness.skills.uses.first?.action == .craft(skill: alchemy))
        // Both are still carried, so they stay chosen for the next brew.
        #expect(lab.alchemySelection == [Fixture.wheat, Fixture.flower])
    }

    @Test func aFailedBrewStillUsesTheIngredientsAndGivesTheFailedSkillUse() throws {
        let harness = try Self.harness()
        try Self.carry([Fixture.wheat, Fixture.salt], harness)
        let lab = harness.coordinator
        lab.alchemyLab.toggleAlchemyIngredient(Fixture.wheat)
        #expect(lab.readoutLines.toggleAlchemyIngredientLine(Fixture.salt)
            .contains("No shared effect"))
        #expect(lab.alchemyLab.potionCard == nil)
        #expect(lab.alchemyLab.brewChosenIngredients() == .failed("You failed to create a potion."))
        #expect(harness.inventory.count(of: Fixture.wheat, in: .player) == 0)
        #expect(harness.inventory.count(of: Fixture.salt, in: .player) == 0)
        #expect(harness.skills.uses.map(\.amount) == [5])
        #expect(lab.alchemyLab.createdPotions.potions.isEmpty)
    }

    @Test func aLabAllowsThreeIngredientsAndOnlyCarriedOnes() throws {
        let harness = try Self.harness()
        let lab = harness.coordinator
        #expect(lab.alchemyLab.toggleAlchemyIngredient(Fixture.wheat) == .noneCarried("Wheat"))
        try Self.carry([Fixture.wheat, Fixture.flower, Fixture.cap, Fixture.poison], harness)
        #expect(
            lab.alchemyLab
                .toggleAlchemyIngredient(Fixture.poison) == .notAnIngredient("Damage Health Poison")
        )
        for item in [Fixture.wheat, Fixture.flower, Fixture.cap] {
            lab.alchemyLab.toggleAlchemyIngredient(item)
        }
        #expect(lab.alchemySelection?.count == 3)
        lab.alchemyLab.toggleAlchemyIngredient(Fixture.flower)
        #expect(lab.alchemySelection == [Fixture.wheat, Fixture.cap])
        #expect(lab.readoutLines.brewChosenIngredientsLine().contains("Poison of Damage Health"))
    }

    @Test func modPotionsCreatedMakesMore() throws {
        let harness = try Self.harness()
        try Self.carry([Fixture.wheat, Fixture.flower], harness)
        harness.world.perkFactors[.modPotionsCreated] = 2
        harness.coordinator.alchemyLab.toggleAlchemyIngredient(Fixture.wheat)
        harness.coordinator.alchemyLab.toggleAlchemyIngredient(Fixture.flower)
        #expect(harness.coordinator.alchemyLab.brewChosenIngredients().text.hasPrefix("Made 2"))
        // Nothing is left, so nothing stays chosen.
        #expect(harness.coordinator.alchemySelection?.isEmpty == true)
    }

    @Test func purityAndEffectivenessReachTheBrew() throws {
        let harness = try Self.harness()
        try Self.carry([Fixture.wheat, Fixture.flower], harness)
        harness.world.perkFactors[.modAlchemyEffectiveness] = 2
        harness.world.purifies = true
        harness.coordinator.alchemyLab.toggleAlchemyIngredient(Fixture.wheat)
        harness.coordinator.alchemyLab.toggleAlchemyIngredient(Fixture.flower)
        #expect(harness.coordinator.alchemyLab.alchemyPreview?
            .effects == ["Restore Health 17 for 0 s"])
        #expect(harness.world.alchemySeams.last?.isPoison == false)
        #expect(harness.world.alchemySeams.last?.effect?.effect.editorID == "AlchRestoreHealth")
    }

    @Test func eatingTeachesTheFirstEffectOrMoreWithExperimenter() throws {
        let harness = try Self.harness()
        let lab = harness.coordinator
        #expect(lab.alchemyLab.learnEatenIngredient(Fixture.wheat) == .learned(
            ingredient: "Wheat", effects: ["Restore Health"]
        ))
        #expect(lab.alchemyLab.learnEatenIngredient(Fixture.wheat).text.contains("no new effect"))
        let eaten = AlchemyActionOutcome.learned(ingredient: "Wheat", effects: ["Restore Health"])
        #expect(lab.alchemyLab.eatingNotices(of: eaten).count == 1)
        #expect(lab.alchemyLab.eatingNotices(of: .idle).isEmpty)
        harness.world.perkFactors[.modInitialIngredientEffectsLearned] = 2
        lab.alchemyLab.learnEatenIngredient(Fixture.cap)
        #expect(lab.alchemyLab.ingredientKnowledge.knownIndices(of: Fixture.cap) == [0, 1])
    }

    @Test func scriptsLearnEffectsOneByOneOrAll() throws {
        let lab = try Self.harness().coordinator
        #expect(lab.alchemyLab.learnNextIngredientEffect(Fixture.wheat) == 0)
        #expect(lab.alchemyLab.learnNextIngredientEffect(Fixture.wheat) == 1)
        #expect(lab.alchemyLab.learnNextIngredientEffect(Fixture.wheat) == -1)
        #expect(lab.alchemyLab.learnIngredientEffects(Fixture.flower, indices: nil))
        #expect(lab.alchemyLab.ingredientKnowledge.knownIndices(of: Fixture.flower) == [0, 1])
        #expect(!lab.alchemyLab.learnIngredientEffects(Fixture.poison, indices: [0]))
        #expect(lab.alchemyLab.isHostileItem(Fixture.poison) == true)
        #expect(lab.alchemyLab.isHostileItem(Fixture.wheat) == true)
        #expect(lab.alchemyLab.isHostileItem(Fixture.flower) == false)
    }

    @Test func aPoisonGoesOnTheDrawnWeaponForTheDoseCount() throws {
        let harness = try Self.harness()
        let lab = harness.coordinator
        try Self.carry([Fixture.poison], harness, count: 2)
        #expect(lab.consumables.applyPoison(Fixture.poison) == .noWeapon)
        #expect(lab.consumables.poisonQuestion(Fixture.poison, texts: .vanilla) == nil)
        try Self.carry([InventoryBaselineFixture.sword], harness)
        _ = try lab.equipment?.equip(InventoryBaselineFixture.sword, on: .player)
        let question = lab.consumables.poisonQuestion(Fixture.poison, texts: .vanilla)
        #expect(question?.hasSuffix("?") == true)
        harness.world.perkFactors[.modPoisonDoseCount] = 2
        let applied = lab.consumables.applyPoison(Fixture.poison)
        #expect(applied.text.contains("Damage Health Poison"))
        guard case let .poisoned(_, _, doses) = applied else {
            Issue.record("expected a poisoned weapon, got \(applied)")
            return
        }
        #expect(doses == 2)
        #expect(lab.consumables.playerPoison(on: InventoryBaselineFixture.sword)?.doses == 2)
        let copy = harness.inventory.copies(of: InventoryBaselineFixture.sword, in: .player).first
        #expect(copy?.poison?.poison == Fixture.poison, "the poison rides on the wielded copy")
        #expect(harness.inventory.count(of: Fixture.poison, in: .player) == 1)
        #expect(harness.store.miscStats.value("Poisons Used") == 1)
        #expect(lab.consumables.applyPoison(Fixture.poison) == .alreadyPoisoned)
        #expect(harness.inventory.count(of: Fixture.poison, in: .player) == 1)
        #expect(lab.consumables.applyPoison(Fixture.wheat) == .notAPoison("Wheat"))
        #expect(AlchemyActionOutcome.noWeapon.text(.vanilla) == PoisonText.noWeapon.fallback)
    }

    @Test func aWorldWithoutSensesNeitherSeesNorRevealsThePlayer() {
        let world = FakeAlchemyWorld()
        world.revealPlayer(to: .player)
        #expect(!world.detectsPlayer(.player))
    }

    @Test func aLoadPutsTheSavedPotionsBackInTheItemIndex() throws {
        let harness = try Self.harness()
        let items = harness.inventory.baselines.items
        let (state, potion) = CreatedPotionState().adding(
            name: "Potion of Restore Health", isPoison: false, value: 5,
            effects: [
                CreatedPotionEffect(
                    effect: Fixture.restoreHealth,
                    magnitude: 9,
                    area: 0,
                    duration: 0
                )
            ]
        )
        harness.store.set(state, for: .player)
        harness.coordinator.alchemyLab.registerCreatedPotions()
        #expect(items.definition(potion.id)?.family == .ingestible)
        harness.store.reset(CreatedPotionState.componentKind, for: .player)
        harness.coordinator.alchemyLab.registerCreatedPotions()
        #expect(items.definition(potion.id) == nil)
    }
}

extension AlchemyCoordinatorTests {
    /// The lab shows the model of the template, which only potion or poison decides.
    @Test func aReadyPotionNamesTheRecordOfItsModel() throws {
        let harness = try Self.harness()
        let lab = harness.coordinator.alchemyLab
        try Self.carry([Fixture.wheat, Fixture.cap], harness)
        harness.inventory.baselines.items.brewTemplates = BrewTemplates(poison: Fixture.poison)
        lab.toggleAlchemyIngredient(Fixture.wheat)
        #expect(lab.potionModelItem == nil)
        lab.toggleAlchemyIngredient(Fixture.cap)
        #expect(lab.potionModelItem == Fixture.poison)
        harness.inventory.baselines.items.brewTemplates = BrewTemplates()
        #expect(lab.potionModelItem == nil)
    }
}

extension AlchemyCoordinatorTests {
    /// The potion is there when the skill use is given, and the ingredients go after it.
    @Test func aBrewGivesThePotionBeforeItTakesTheIngredients() throws {
        let harness = try Self.harness()
        try Self.carry([Fixture.wheat, Fixture.flower], harness)
        let lab = harness.coordinator.alchemyLab
        lab.toggleAlchemyIngredient(Fixture.wheat)
        lab.toggleAlchemyIngredient(Fixture.flower)
        var seen: [Int32] = []
        harness.skills.onUse = {
            let potions = lab.createdPotions.potions.map {
                harness.inventory.count(of: $0.id, in: .player)
            }
            seen = potions + [
                harness.inventory.count(of: Fixture.wheat, in: .player),
                harness.store.miscStats.value("Potions Mixed")
            ]
            #expect(!lab.ingredientKnowledge.knows(0, of: Fixture.flower))
        }
        lab.brewChosenIngredients()
        #expect(seen == [1, 1, 0], "one potion, the wheat still carried, no potion counted yet")
        #expect(harness.inventory.count(of: Fixture.wheat, in: .player) == 0)
        #expect(harness.store.miscStats.value("Potions Mixed") == 1)
        #expect(lab.ingredientKnowledge.knows(0, of: Fixture.flower))
    }

    @Test(arguments: [(Float(2.5), Int32(3)), (1.4, 1), (0.4, 0), (-1, 0)])
    func theNumberOfPotionsRoundsHalvesUp(factor: Float, made: Int32) throws {
        let harness = try Self.harness()
        try Self.carry([Fixture.wheat, Fixture.flower], harness)
        harness.world.perkFactors[.modPotionsCreated] = factor
        let lab = harness.coordinator.alchemyLab
        lab.toggleAlchemyIngredient(Fixture.wheat)
        lab.toggleAlchemyIngredient(Fixture.flower)
        guard case let .brewed(count, _, _, _) = lab.brewChosenIngredients() else {
            Issue.record("no brew")
            return
        }
        #expect(count == made)
        let potion = try #require(lab.createdPotions.potions.first)
        #expect(harness.inventory.count(of: potion.id, in: .player) == made)
    }

    @Test func aBrewWithoutOneOfItsIngredientsGivesNothing() throws {
        let harness = try Self.harness()
        try Self.carry([Fixture.wheat, Fixture.flower], harness)
        let lab = harness.coordinator.alchemyLab
        lab.toggleAlchemyIngredient(Fixture.wheat)
        lab.toggleAlchemyIngredient(Fixture.flower)
        try harness.inventory.remove(Fixture.flower, count: 1, from: .player)
        guard case .brewFailed = lab.brewChosenIngredients() else {
            Issue.record("a brew without an ingredient went on")
            return
        }
        #expect(harness.inventory.count(of: Fixture.wheat, in: .player) == 1)
        #expect(lab.createdPotions.potions.isEmpty)
        #expect(harness.skills.uses.isEmpty)
    }
}

@MainActor
struct InventoryWorldDefaultsTests {
    /// A world that keeps no actors knows no follower, no dead actor, and no fight.
    @Test func aWorldWithoutActorsKnowsNoneOfTheirStates() {
        let world: any InventoryWorld = FakeAlchemyWorld()
        #expect(!world.isPlayerTeammate(.generated(1)))
        #expect(world.hadBody(.generated(1)))
        #expect(!world.isDead(.generated(1)))
        #expect(!world.isFighting(.generated(1)))
        #expect(!world.leavesWeaponsOut(.generated(1)))
    }
}

@MainActor
final class FakeAlchemyWorld: InventoryWorld {
    func refusesWornEnchantment(of _: FormID, on _: InventoryHolder) -> Bool {
        false
    }

    func playItemSound(_: FormID, at _: SIMD3<Float>) {}
    func noteItemSold(_: FormID) {}

    func questName(_: ItemQuestText, baseName _: String) -> String? {
        nil
    }

    var hidesQuestItems: Bool {
        false
    }

    var crosshairInteraction: PlacedInteraction?
    var gameDaysPassed: Float?
    var perkFactors: [PerkEntryPoint: Float] = [:]
    var purifies = false
    private(set) var alchemySeams: [AlchemyConditionResolution] = []

    func dropPlacement(of _: FormID?) -> DropPlacement? {
        nil
    }

    func actorValue(_: Int32, of _: ReferenceKey) -> Float? {
        nil
    }

    func holderDropPlacement(of _: ReferenceKey) -> DropPlacement? {
        nil
    }

    func nearestActorEntry() -> RuntimeReferenceEntry? {
        nil
    }

    func appearanceSkipReasons(forActor _: FormID) -> [String] {
        []
    }

    func theftBounty(of _: FormID, from _: ReferenceKey) -> Int32 {
        0
    }

    func enchantmentLine(of _: FormID, on _: ReferenceKey) -> String? {
        nil
    }

    func warmthKeywords(of _: FormID) -> Set<String>? {
        nil
    }

    var enchantmentCacheReadout: EnchantmentCacheReadout {
        .empty
    }

    func perkModified(
        _ value: Float,
        at entryPoint: PerkEntryPoint,
        on _: ReferenceKey,
        given conditions: (subjects: PerkEvaluationSubjects, seams: ConditionContext)
    ) -> Float {
        if entryPoint == .purifyAlchemyIngredients {
            return purifies ? 1 : value
        }
        if entryPoint == .modAlchemyEffectiveness {
            alchemySeams.append(conditions.seams.alchemy)
        }
        return value * (perkFactors[entryPoint] ?? 1)
    }
}
