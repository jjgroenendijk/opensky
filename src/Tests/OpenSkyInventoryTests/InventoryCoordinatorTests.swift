// The inventory shell over a fake world: it reads the crosshair, the drop spot,
// and the enchantment hooks through `InventoryWorld`. Decisions are tested in
// `InventoryCoreTests`.

import Foundation
import OpenSkyConditions
@testable import OpenSkyCrimeInterface
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyInventory
@testable import OpenSkyInventoryInterface
@testable import OpenSkyMagicInterface
import OpenSkyProgressionInterface
@testable import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct InventoryCoordinatorTests {
    typealias Fixture = InventoryBaselineFixture
    typealias Items = WorldItemRuntimeTests

    /// The coordinator, its world and the reference index, all retained,
    /// because the item runtime holds the reference index weakly.
    struct Harness {
        let coordinator: InventoryCoordinator
        let world: FakeWorld
        let references: FakeWorldReferences
    }

    static func harness(seams: InventorySeams = InventorySeams()) throws -> Harness {
        let items = try Items.standardHarness()
        let world = FakeWorld()
        var data = InventorySessionData(items: WorldItemRuntime(
            inventory: items.runtime.inventory, references: items.references
        ))
        data.equipment = try EquipmentCatalog.build(from: ESMFile(data: Fixture.pluginBytes()))
        let coordinator = InventoryCoordinator(
            world: world, lockWorld: FakeLockWorld(), data: data, seams: seams
        )
        return Harness(coordinator: coordinator, world: world, references: items.references)
    }

    static var looseItem: PlacedInteraction {
        Items.interaction(reference: Items.looseItem, base: Fixture.lockpick, action: .take)
    }

    static var chest: PlacedInteraction {
        Items.interaction(reference: Items.chestReference, base: Fixture.chest, action: .search)
    }

    /// The live Speech skill sets the factor; the price perks name the merchant.
    @Test func barterPricesReadSpeechAndThePricePerks() throws {
        let harness = try Self.harness()
        let merchant = ReferenceKey.generated(5)
        harness.world.speech = 100
        harness.world.perkFactors[.modBuyPrices] = 0.8
        harness.world.perkFactors[.modSellPrices] = 1.25

        let pricing = harness.coordinator.containerTrade.barterPricing(with: merchant)

        #expect(pricing.speechSkill == 100)
        #expect(pricing.buyModifier == Double(Float(0.8)))
        #expect(pricing.sellModifier == 1.25)
        #expect(harness.world.perkTargets[.modBuyPrices] == merchant)
        #expect(harness.coordinator.containerTrade.barterPricing(with: nil).speechSkill == 100)
    }

    @Test func withoutGameDataEveryActionSaysSo() {
        let coordinator = InventoryCoordinator(
            world: FakeWorld(), lockWorld: FakeLockWorld(), data: nil
        )
        #expect(coordinator.itemActions.takeInteractionTarget().text == InventoryCore.noRuntimeText)
        #expect(coordinator.itemActions.dropPlayerItem(nil, count: 1).text == InventoryCore
            .noRuntimeText)
        #expect(coordinator.equipmentChanges.equipItem(nil, on: .player).value.text == InventoryCore
            .noEquipmentText)
        #expect(coordinator.itemPanels.itemControlSnapshot == .unavailable)
        #expect(coordinator.itemPanels.inventoryEquipmentSnapshot == .unavailable)
    }

    @Test func theUseKeyTakesTheCrosshairTarget() throws {
        let harness = try Self.harness()
        harness.world.crosshairInteraction = Self.looseItem
        _ = harness.coordinator.itemActions.handleInteraction(.take)
        let snapshot = harness.coordinator.itemPanels.itemControlSnapshot
        #expect(snapshot.lastActionText == "Took 3 × Fixture.")
        #expect(snapshot.playerStacks.map(\.item) == [Fixture.lockpick])
        // The readout names the item from its record, not by FormID.
        #expect(snapshot.playerStacks.first?.name != Fixture.lockpick.description)
    }

    @Test func aSearchOpensOneSessionUntilItCloses() throws {
        let harness = try Self.harness()
        _ = harness.coordinator.itemActions.handleInteraction(.search)
        #expect(harness.coordinator.lastAction.text == "Nothing under the crosshair to search.")
        harness.world.crosshairInteraction = Self.chest
        _ = harness.coordinator.itemActions.handleInteraction(.search)
        #expect(harness.coordinator.itemPanels.itemControlSnapshot.containerName == "Fixture")
        #expect(harness.coordinator.itemActions.closeOpenContainer()
            .text == "Closed the container.")
        #expect(harness.coordinator.session == nil)
        #expect(harness.coordinator.itemActions.closeOpenContainer().text == InventoryCore
            .noContainerText)
    }

    @Test func closingAContainerMenuPlaysItsCloseSound() throws {
        let harness = try Self.harness()
        let sounds = ModelBase.Sounds(activation: FormID(0x98), close: FormID(0x99))
        let chest = PlacedInteraction(
            reference: FormID(0x10), base: FormID(0x20), position: .zero,
            name: "Chest", action: .search, actionLabel: "Search", sounds: sounds
        )
        harness.coordinator.containerTrade.menuClosed(on: chest)
        let door = PlacedInteraction(
            reference: FormID(0x11), base: FormID(0x21), position: .zero,
            name: "Door", action: .open, actionLabel: "Open", sounds: sounds
        )
        harness.coordinator.containerTrade.menuClosed(on: door)
        #expect(harness.world.itemSounds == [FormID(0x99)])
        #expect(harness.coordinator.runtime?.shownOwner(of: chest) == nil)
        #expect(harness.coordinator.runtime?.shownOwner(of: door) == nil)
    }

    @Test func aDropNeedsAPlacementFromTheWorld() throws {
        let harness = try Self.harness()
        harness.world.crosshairInteraction = Self.looseItem
        harness.coordinator.itemActions.takeInteractionTarget()
        #expect(harness.coordinator.itemActions.dropPlayerItem(nil, count: 1).text
            == "Drop needs a resident cell; none is loaded.")
        harness.world.placement = DropPlacement(
            location: Items.cell, position: .zero, rotation: .zero
        )
        #expect(harness.coordinator.itemActions.dropPlayerItem(nil, count: 1).text
            .hasPrefix("Dropped 1 ×"))
        #expect(harness.world.itemSounds == [Fixture.lockpickPutDownSound])
        let inventory = try #require(harness.coordinator.runtime?.inventory)
        #expect(inventory.count(of: Fixture.lockpick, in: .player) == 2)
    }

    @Test func anEquipRefreshesWornEnchantmentsAfterTheWrite() throws {
        let harness = try Self.harness()
        let inventory = try #require(harness.coordinator.runtime?.inventory)
        try inventory.add(Fixture.cuirass, count: 1, to: .player)
        let equipped = harness.coordinator.equipmentChanges.equipItem(nil, on: .player)
        #expect(equipped.value.text.hasPrefix("Equipped "))
        #expect(equipped.commands == [.equipmentChanged(.player)])
        #expect(harness.coordinator.equipmentChanges.equippedReadout(on: .player).count == 1)
        let unequipped = harness.coordinator.equipmentChanges.unequipItem(nil, on: .player)
        #expect(unequipped.value.text.hasPrefix("Unequipped "))
        #expect(unequipped.commands == [.equipmentChanged(.player)])
    }

    @Test func wornArmourWeighsWhatTheArmourWeightPerksSay() throws {
        let harness = try Self.harness()
        let coordinator = harness.coordinator
        #expect(coordinator.scriptItems.scriptEquipItem(
            Fixture.cuirass,
            on: .player,
            preventRemoval: false
        ).value)
        try #require(coordinator.runtime?.inventory).add(Fixture.helmet, count: 1, to: .player)
        #expect(coordinator.armourWeights.playerCarriedWeight == 35)
        harness.world.perkFactors[.modArmorWeight] = 0.5
        #expect(coordinator.armourWeights.playerCarriedWeight == 20)
        #expect(coordinator.armourWeights.playerWornArmourWeight == 15)
    }

    @Test func theHarvestPerkSetsHowManyIngredientsAPlantGives() throws {
        let harness = try Self.harness()
        let plant = HarvestTests.flora(HarvestTests.plant, produce: Fixture.lockpick)
        #expect(harness.coordinator.craftingBench.harvestCount(of: plant) == 1)
        harness.world.perkFactors[.modIngredientsHarvested] = 2
        #expect(harness.coordinator.craftingBench.harvestCount(of: plant) == 2)
    }

    @Test func aPerkActivateLabelReplacesTheAuthoredOne() throws {
        let harness = try Self.harness()
        let plant = HarvestTests.flora(HarvestTests.plant, produce: Fixture.lockpick)
        #expect(harness.coordinator.craftingBench.labelled(plant).actionLabel == "Harvest")
        harness.world.activateLabel = "Feed"
        #expect(harness.coordinator.craftingBench.labelled(plant).actionLabel == "Feed")
    }

    @Test func aGrantGoesToTheChosenHolderAndKeepsItsOwnLine() throws {
        let harness = try Self.harness()
        let coordinator = harness.coordinator
        #expect(coordinator.itemPanels.grantItem(Fixture.sword, count: 2, to: .openContainer).text
            == "Grant refused: no container is open.")
        #expect(coordinator.itemPanels.grantItem(Fixture.sword, count: 2, to: .player).text
            .hasPrefix("Granted 2 ×"))
        #expect(coordinator.runtime?.inventory.count(of: Fixture.sword, in: .player) == 2)
        #expect(coordinator.lastAction.text == "No item action yet.")
    }

    @Test func ownershipReadsTheBountyFromTheWorld() throws {
        let harness = try Self.harness()
        #expect(harness.coordinator.itemPanels.targetOwnership() == nil)
        harness.world.crosshairInteraction = Self.chest
        harness.world.bounty = 40
        let ownership = try #require(harness.coordinator.itemPanels.targetOwnership())
        #expect(ownership.reference == Items.chestReference)
        #expect(ownership.bounty == 40)
        #expect(!ownership.isTheft)
    }

    @Test func containerTransfersMoveOneItemEachWay() throws {
        let recorder = StoryEventRecorder()
        let harness = try Self.harness(seams: InventorySeams(storyEvents: recorder))
        let coordinator = harness.coordinator
        let chest = try #require(coordinator.containerTrade.containerHolder(for: Self.chest))
        let inventory = try #require(coordinator.runtime?.inventory)
        try inventory.add(Fixture.sword, count: 1, to: .player)
        let stored = try coordinator.containerTrade.transfer(ContainerTransferRequest(
            .store, item: Fixture.sword, name: "Sword", container: chest, vendor: nil
        ))
        #expect(stored.text(texts: .vanilla) == "Stored Sword.")
        #expect(inventory.count(of: Fixture.sword, in: chest) == 1)
        let taken = try coordinator.containerTrade.transfer(ContainerTransferRequest(
            .take, item: Fixture.sword, name: "Sword", container: chest, vendor: nil
        ))
        #expect(taken.text(texts: .vanilla) == "Took Sword.")
        #expect(inventory.count(of: Fixture.sword, in: .player) == 1)
        #expect(coordinator.containerTrade.takeAll(from: chest).text.hasPrefix("Took all:"))
        let removed = try #require(recorder.events("REMP").first)
        #expect(removed.form == Fixture.sword && removed.actor1 == chest.key)
        #expect(removed.value1 == Float(StoryRemoveType.putInContainer.rawValue))
        let added = recorder.events("AIPL")
        #expect(added.first?.form == Fixture.sword)
        #expect(added.allSatisfy { $0.value1 == Float(StoryAcquireType.container.rawValue) })
    }
}

// MARK: - Script natives

extension InventoryCoordinatorTests {
    @Test func aScriptEquipGivesTheItemFirst() throws {
        let harness = try Self.harness()
        let coordinator = harness.coordinator
        #expect(coordinator.scriptItems.scriptEquipItem(
            Fixture.cuirass,
            on: .player,
            preventRemoval: false
        )
            == InventoryResult(true, commands: [.equipmentChanged(.player)]))
        #expect(coordinator.scriptItems.scriptItemCount(Fixture.cuirass, in: .player) == 1)
        #expect(coordinator.equipment?.equipped(on: .player) == [Fixture.cuirass])
    }

    @Test func removeAllItemsTakesWornItemsIntoTheOtherContainer() throws {
        let harness = try Self.harness()
        let coordinator = harness.coordinator
        let chest = try #require(harness.references.referenceEntry(formID: Items.chestReference))
        #expect(coordinator.scriptItems.scriptAddItem(Fixture.sword, count: 2, to: .player))
        #expect(coordinator.scriptItems.scriptEquipItem(
            Fixture.cuirass,
            on: .player,
            preventRemoval: false
        ).value)
        let before = coordinator.scriptItems.scriptItemCount(Fixture.sword, in: chest.key) ?? 0
        #expect(coordinator.scriptItems.scriptRemoveAllItems(from: .player, to: chest.key).value)
        #expect(coordinator.runtime?.inventory.inventory(of: .player).stacks.isEmpty == true)
        #expect(coordinator.equipment?.equipped(on: .player).isEmpty == true)
        #expect(coordinator.scriptItems.scriptItemCount(Fixture.sword, in: chest.key) == before + 2)
    }

    @Test func aRealJailHidesTheQuestItems() throws {
        let harness = try Self.harness()
        harness.world.questItems = [Fixture.sword]
        #expect(harness.coordinator.scriptItems.hiddenItems.isEmpty)
        harness.world.hidesQuestItems = true
        #expect(harness.coordinator.scriptItems.hiddenItems == [Fixture.sword])
    }

    @Test func removeAllItemsKeepsQuestItemsUnlessAsked() throws {
        let harness = try Self.harness()
        let coordinator = harness.coordinator
        harness.world.questItems = [Fixture.sword]
        #expect(coordinator.scriptItems.scriptAddItem(Fixture.sword, count: 1, to: .player))
        #expect(coordinator.scriptItems.scriptAddItem(Fixture.cuirass, count: 1, to: .player))
        _ = coordinator.scriptItems.scriptRemoveAllItems(from: .player, to: nil)
        #expect(coordinator.scriptItems.scriptItemCount(Fixture.sword, in: .player) == 1)
        #expect(coordinator.scriptItems.scriptItemCount(Fixture.cuirass, in: .player) == 0)
        _ = coordinator.scriptItems.scriptRemoveAllItems(
            from: .player,
            to: nil,
            removeQuestItems: true
        )
        #expect(coordinator.scriptItems.scriptItemCount(Fixture.sword, in: .player) == 0)
    }

    @Test func setOutfitGivesAndWearsTheOutfit() throws {
        let harness = try Self.harness()
        let coordinator = harness.coordinator
        #expect(coordinator.scriptItems.scriptSetOutfit(Fixture.guardOutfit, on: .player).value)
        #expect(coordinator.scriptItems.scriptItemCount(Fixture.cuirass, in: .player) == 1)
        #expect(coordinator.equipment?.equipped(on: .player).contains(Fixture.cuirass) == true)
        #expect(coordinator.scriptItems.scriptSetOutfit(Fixture.cuirass, on: .player)
            .value == false)
    }

    @Test func aSecondSetOutfitTakesOffTheOutfitAScriptSet() throws {
        let harness = try Self.harness()
        let items = harness.coordinator.scriptItems
        #expect(items.scriptSetOutfit(Fixture.guardOutfit, on: .player).value)
        #expect(items.scriptSetOutfit(Fixture.emptyOutfit, on: .player).value)
        #expect(items.scriptItemCount(Fixture.cuirass, in: .player) == 0)
    }

    @Test func aSleepOutfitIsStoredButNotWorn() throws {
        let harness = try Self.harness()
        let coordinator = harness.coordinator
        #expect(coordinator.scriptItems.scriptSetSleepOutfit(Fixture.guardOutfit, on: .player)
            .value)
        #expect(coordinator.scriptItems.scriptItemCount(Fixture.cuirass, in: .player) == 0)
        let inventory = try #require(coordinator.equipment?.inventory)
        #expect(inventory.inventory(of: .player).sleepOutfit == Fixture.guardOutfit)
        #expect(coordinator.scriptItems.scriptSetSleepOutfit(Fixture.cuirass, on: .player)
            .value == false)
    }

    @Test func removeItemTakesNoMoreThanIsHeld() throws {
        let harness = try Self.harness()
        let coordinator = harness.coordinator
        #expect(coordinator.scriptItems.scriptAddItem(Fixture.sword, count: 1, to: .player))
        #expect(coordinator.scriptItems.scriptRemoveItem(
            Fixture.sword,
            count: 5,
            from: .player,
            to: nil
        ).value)
        #expect(coordinator.scriptItems.scriptItemCount(Fixture.sword, in: .player) == 0)
    }

    @Test func dropObjectDropsOnlyWhatThePlayerCarries() throws {
        let harness = try Self.harness()
        let coordinator = harness.coordinator
        #expect(coordinator.scriptItems.scriptAddItem(Fixture.sword, count: 2, to: .player))
        #expect(coordinator.scriptItems.scriptDropObject(Fixture.sword, count: 1, from: .player)
            .value == nil)
        harness.world.placement = DropPlacement(
            location: Items.cell, position: .zero, rotation: .zero
        )
        #expect(coordinator.scriptItems.scriptDropObject(Fixture.sword, count: 5, from: .player)
            .value != nil)
        #expect(coordinator.scriptItems.scriptItemCount(Fixture.sword, in: .player) == 0)
        #expect(coordinator.scriptItems.scriptDropObject(Fixture.sword, count: 1, from: .player)
            .value == nil)
        let chest = ReferenceKey.plugin(name: "test.esp", objectID: 0x99)
        #expect(coordinator.scriptItems.scriptDropObject(Fixture.sword, count: 1, from: chest)
            .value == nil)
    }

    @Test func unequipSlotTakesOffWhatCoversTheSlot() throws {
        let harness = try Self.harness()
        let coordinator = harness.coordinator
        #expect(coordinator.scriptItems.scriptSetOutfit(Fixture.guardOutfit, on: .player).value)
        #expect(coordinator.equipment?.equipped(on: .player).contains(Fixture.cuirass) == true)
        #expect(coordinator.scriptItems.scriptUnequipSlot(29, on: .player).value == false)
        #expect(coordinator.scriptItems.scriptUnequipSlot(32, on: .player).value)
        #expect(coordinator.equipment?.equipped(on: .player).contains(Fixture.cuirass) == false)
        #expect(coordinator.scriptItems.scriptItemCount(Fixture.cuirass, in: .player) == 1)
    }

    @Test func anUnresidentContainerHasNoHolder() throws {
        let harness = try Self.harness()
        let stray = Items.interaction(
            reference: FormID(0xBEEF),
            base: Fixture.chest,
            action: .search
        )
        #expect(harness.coordinator.containerTrade.containerHolder(for: stray) == nil)
    }
}

// MARK: - Pickpocket

extension InventoryCoordinatorTests {
    private final class SkillRecorder: SkillUseReporting {
        var uses: [SkillUseEvent] = []

        func reportSkillUse(_ use: SkillUseEvent) -> Float {
            uses.append(use)
            return use.amount
        }
    }

    /// Both skills, the weight, and being seen feed the chance (UESP "Skyrim:Pickpocket").
    @Test func thePickpocketChanceReadsBothSkillsAndDetection() throws {
        let harness = try Self.harness()
        let chest = try #require(harness.coordinator.containerTrade
            .containerHolder(for: Self.chest))
        harness.world.pickpocketSkills = [.player: 50, chest.key: 30]
        let weight = harness.coordinator.runtime?.inventory.baselines.items
            .definition(Fixture.sword)?.weight ?? 0
        let settings = PickpocketSettings.vanilla
        let unseen = settings.clamped(settings.baseChance(PickpocketAttempt(
            thiefSkill: 50, targetSkill: 30, weight: weight
        )))
        #expect(harness.coordinator.pickpocketing.pickpocketChance(
            of: Fixture.sword,
            count: 1,
            from: chest
        )
            == unseen)
        harness.world.detected = true
        #expect(harness.coordinator.pickpocketing.pickpocketChance(
            of: Fixture.sword,
            count: 1,
            from: chest
        )
            == settings.clamped(unseen - settings.detectedPenalty))
    }

    /// A roll under the chance moves the item, marked stolen, and teaches Pickpocket
    /// by its value; a roll over it moves nothing.
    @Test func aPickpocketRollDecidesTheTake() throws {
        let recorder = SkillRecorder()
        let harness = try Self.harness(seams: InventorySeams(skillUses: recorder))
        let coordinator = harness.coordinator
        let chest = try #require(coordinator.containerTrade.containerHolder(for: Self.chest))
        let inventory = try #require(coordinator.runtime?.inventory)
        try inventory.add(Fixture.sword, count: 1, to: chest)
        harness.world.pickpocketSkills = [.player: 100, chest.key: 15]

        let caught = coordinator.pickpocketing.pickpocket(
            Fixture.sword,
            named: "Sword",
            from: chest,
            roll: 99
        )
        #expect(caught.wasCaught)
        #expect(inventory.count(of: Fixture.sword, in: .player) == 0)

        let took = coordinator.pickpocketing.pickpocket(
            Fixture.sword,
            named: "Sword",
            from: chest,
            roll: 0
        )
        guard case .took = took else {
            Issue.record("expected a take, got \(took)")
            return
        }
        #expect(inventory.stolenCount(of: Fixture.sword, in: .player) == 1)
        let value = inventory.baselines.items.definition(Fixture.sword)?.value ?? 0
        #expect(recorder.uses.map(\.action) == [.pickpocket])
        let expected = PickpocketSettings.vanilla.skillUse(stackValue: Float(value))
        #expect(recorder.uses.first?.amount == expected)
    }

    /// A target that caught the player refuses for two game days (UESP "Skyrim:Pickpocket").
    @Test func aCatchRefusesTheTargetForTwoDays() throws {
        let harness = try Self.harness()
        let coordinator = harness.coordinator
        let chest = try #require(coordinator.containerTrade.containerHolder(for: Self.chest))
        try #require(coordinator.runtime?.inventory).add(Fixture.sword, count: 1, to: chest)
        harness.world.gameDaysPassed = 10
        #expect(!coordinator.pickpocketing.pickpocketRefused(by: chest.key))

        _ = coordinator.pickpocketing.pickpocket(
            Fixture.sword,
            named: "Sword",
            from: chest,
            roll: 99
        )
        #expect(harness.world.revealedTo == [chest.key])
        harness.world.gameDaysPassed = 11.9
        #expect(coordinator.pickpocketing.pickpocketRefused(by: chest.key))
        harness.world.gameDaysPassed = 12
        #expect(!coordinator.pickpocketing.pickpocketRefused(by: chest.key))
    }

    /// Worn items stay put without a Can Pickpocket Equipped Item perk.
    @Test func anEquippedItemNeedsThePerk() throws {
        let harness = try Self.harness()
        let coordinator = harness.coordinator
        #expect(coordinator.scriptItems.scriptEquipItem(
            Fixture.cuirass,
            on: .player,
            preventRemoval: false
        ).value)
        let pocket = try #require(coordinator.runtime?.player)
        #expect(coordinator.pickpocketing.pickpocket(
            Fixture.cuirass,
            named: "Cuirass",
            from: pocket,
            roll: 0
        )
            == .equipped("Cuirass"))
    }
}

extension InventoryCoordinatorTests {
    final class FakeWorld: InventoryWorld {
        var activateLabel: String?
        var crosshairInteraction: PlacedInteraction?
        var placement: DropPlacement?
        var itemSounds: [FormID] = []
        var bounty: Int32 = 0
        var gameDaysPassed: Float?
        var caughtDays: [ReferenceKey: Float] = [:]
        var caughtFactions: [ReferenceKey: ReferenceKey] = [:]
        var revealedTo: [ReferenceKey] = []
        var questItems: Set<FormID> = []
        var hidesQuestItems = false

        func questItemBases() -> Set<FormID> {
            questItems
        }

        func pickpocketCaughtDay(of key: ReferenceKey) -> Float? {
            caughtDays[key]
        }

        func notePickpocketCatch(
            on day: Float?, chargedTo faction: ReferenceKey?, by key: ReferenceKey
        ) {
            caughtDays[key] = day
            caughtFactions[key] = faction
        }

        func revealPlayer(to observer: ReferenceKey) {
            revealedTo.append(observer)
        }

        func perkActivateLabel(for _: FormID) -> String? {
            activateLabel
        }

        func dropPlacement(of _: FormID?) -> DropPlacement? {
            placement
        }

        func playItemSound(_ sound: FormID, at _: SIMD3<Float>) {
            itemSounds.append(sound)
        }

        func nearestActorEntry() -> RuntimeReferenceEntry? {
            nil
        }

        func appearanceSkipReasons(forActor _: FormID) -> [String] {
            []
        }

        func theftBounty(of _: FormID, from _: ReferenceKey) -> Int32 {
            bounty
        }

        func enchantmentLine(of _: FormID, on _: ReferenceKey) -> String? {
            nil
        }

        var enchantmentCacheReadout: EnchantmentCacheReadout {
            .empty
        }

        var speech: Float?
        var pickpocketSkills: [ReferenceKey: Float] = [:]
        var detected = false
        var perkFactors: [PerkEntryPoint: Float] = [:]
        private(set) var perkTargets: [PerkEntryPoint: ReferenceKey] = [:]

        func playerSpeechSkill() -> Float? {
            speech
        }

        func pickpocketSkill(of key: ReferenceKey) -> Float? {
            pickpocketSkills[key]
        }

        func detectsPlayer(_: ReferenceKey) -> Bool {
            detected
        }

        func perkModified(
            _ value: Float,
            at entryPoint: PerkEntryPoint,
            on _: ReferenceKey,
            given conditions: (subjects: PerkEvaluationSubjects, seams: ConditionContext)
        ) -> Float {
            perkTargets[entryPoint] = conditions.subjects[.target]
            return value * (perkFactors[entryPoint] ?? 1)
        }
    }

    /// Nothing that burns is in hand, so no light burns down.
    @Test func withoutALightInHandNothingBurns() throws {
        let harness = try Self.harness()
        harness.coordinator.advanceTorch(delta: 1, swimming: false)
        #expect(harness.coordinator.torchBurn.item == nil)
        let bare = InventoryCoordinator(world: FakeWorld(), lockWorld: FakeLockWorld(), data: nil)
        bare.advanceTorch(delta: 1, swimming: false)
        bare.refillTorch()
        #expect(bare.torchBurn.item == nil)
    }
}
