// The coordinator's parts over the fake world: the script calls, the readouts, the
// condition reads, and the follower and teammate moves. Records are synthetic.

import Foundation
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyInventory
@testable import OpenSkyInventoryInterface
@testable import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import Testing

extension InventoryCoordinatorTests {
    private static let stranger = ReferenceKey.generated(0x77)

    /// The script calls answer for the player and refuse a reference no cell knows.
    @Test func scriptCallsReadThePlayersInventory() throws {
        let scripts = try Self.harness().coordinator.scriptItems
        #expect(scripts.scriptAddItem(Fixture.sword, count: 1, to: .player))
        #expect(scripts.scriptItemCount(Fixture.sword, in: .player) == 1)
        #expect(scripts.scriptIsEquipped(Fixture.sword, on: .player) == false)
        _ = scripts.scriptGoldValue(of: Fixture.sword)
        _ = scripts.scriptEquippedWeapon(on: .player, leftHand: false)
        _ = scripts.scriptEquippedShield(on: .player)
        _ = scripts.scriptUnequipAll(on: .player)
        _ = scripts.scriptUnequipItem(Fixture.sword, on: .player)
        _ = scripts.scriptSetOutfit(Fixture.cuirass, on: .player)
        _ = scripts.scriptBaselineInventory(of: .player)
        #expect(scripts.scriptIsEquipped(Fixture.sword, on: Self.stranger) == nil)
        #expect(scripts.scriptEquippedShield(on: Self.stranger) == nil)
        #expect(!scripts.scriptAddItem(Fixture.sword, count: 1, to: Self.stranger))
    }

    @Test func theSameOutfitAgainChangesNothing() throws {
        let harness = try Self.harness()
        let items = harness.coordinator.scriptItems
        #expect(items.scriptSetOutfit(Fixture.guardOutfit, on: .player).value)
        let store = try #require(harness.coordinator.equipment?.inventory.store)
        let start = store.nextJournalSequence
        let again = items.scriptSetOutfit(Fixture.guardOutfit, on: .player)
        #expect(again.value)
        #expect(again.commands.isEmpty)
        #expect(store.nextJournalSequence == start)
    }

    /// SetQuality changes only an apparatus; a weapon keeps no quality.
    @Test func setApparatusQualityRefusesAWeapon() throws {
        let scripts = try Self.harness().coordinator.scriptItems
        #expect(!scripts.scriptSetApparatusQuality(3, of: Fixture.sword))
        #expect(scripts.scriptApparatusQuality(of: Fixture.sword) == nil)
    }

    /// The condition reads, the readouts, and the death items over the player.
    @Test func thePartsAnswerForThePlayer() throws {
        let coordinator = try Self.harness().coordinator
        _ = coordinator.itemConditions.conditionEquipment(of: .player)
        _ = coordinator.itemConditions.conditionKeywordCounts(of: .player)
        #expect(coordinator.itemConditions.conditionEquipment(of: Self.stranger) == nil)
        _ = coordinator.craftingReadout.craftingSnapshot
        _ = coordinator.craftingReadout.qualityName(1, of: Fixture.sword)
        _ = coordinator.itemPanels.inventoryEquipmentSnapshot
        _ = coordinator.itemPanels.itemControlSnapshot
        #expect(coordinator.itemPanels.targetOwnership() == nil)
        _ = coordinator.deathItems.grantDeathItem(to: .player, actorLevel: 1)
        #expect(coordinator.containerTrade.tradeTexts == coordinator.texts.trade)
        #expect(coordinator.itemCards.menuTexts == coordinator.texts.menu)
    }

    /// A follower that no cell knows takes nothing.
    @Test func followerAndTeammateMovesNeedKnownHolders() throws {
        let coordinator = try Self.harness().coordinator
        let takes = coordinator.followerTakes
        #expect(!takes.followerTakeAll(from: Self.stranger, by: .player).value)
        #expect(!takes.followerPickUp(Self.stranger, by: .player))
        let teammate = InventoryHolder(key: Self.stranger, owner: .actor(base: FormID(0x20)))
        let trades = coordinator.teammateTrades
        _ = trades.teammateRefusal(.take, item: Fixture.sword, teammate: teammate)
        #expect(trades.teammateOutfit(of: teammate).isEmpty)
    }

    /// One sword in each hand: only the asked hand is emptied, and the pair is broken.
    @Test func aPairLosesOnlyTheCopyInTheAskedHand() throws {
        let coordinator = try Self.harness().coordinator
        let equipment = try #require(coordinator.equipment)
        try coordinator.runtime?.inventory.add(Fixture.sword, count: 2, to: .player)
        _ = try equipment.equip(Fixture.sword, on: .player, hand: .rightHand)
        _ = try equipment.equip(Fixture.sword, on: .player, hand: .leftHand)
        #expect(equipment.leftHand(on: .player) == LeftHandHold(item: Fixture.sword, paired: true))
        let changes = coordinator.equipmentChanges
        let result = changes.unequipItem(Fixture.sword, on: .player, from: .leftHand)
        #expect(result.commands == [.equipmentChanged(.player)])
        #expect(equipment.equipped(on: .player) == [Fixture.sword])
        #expect(equipment.leftHand(on: .player) == nil)
        _ = changes.unequipItem(Fixture.sword, on: .player, from: .rightHand)
        #expect(equipment.equipped(on: .player).isEmpty)
    }

    /// The sword weighs 9, so 20 units of room hold two.
    @Test func aTeammateTakesAsManyPiecesAsItCanCarry() throws {
        let harness = try Self.harness()
        let teammate = InventoryHolder(key: Self.stranger, owner: .actor(base: FormID(0x20)))
        let trades = harness.coordinator.teammateTrades
        #expect(trades.teammateRoom(for: Fixture.sword, count: 5, teammate: teammate) == 5)
        let runtime = try #require(harness.coordinator.runtime)
        harness.world.carryWeights = [
            Self.stranger: runtime.inventory.carriedWeight(of: teammate) + 20
        ]
        #expect(trades.teammateRoom(for: Fixture.sword, count: 5, teammate: teammate) == 2)
    }

    /// The use key with nothing under the crosshair does nothing, and a closed
    /// crafting session says so.
    @Test func theUseKeyWithNothingAimedDoesNothing() throws {
        let coordinator = try Self.harness().coordinator
        for action in [InteractionAction.take, .search, .harvest, .use, .open] {
            #expect(coordinator.itemActions.handleInteraction(action).isEmpty)
        }
        _ = coordinator.craftingBench.harvestInteractionTarget()
        _ = coordinator.craftingBench.craft(ResolvedFormID(plugin: "base.esm", objectID: 1))
        _ = coordinator.craftingBench.closeCraftingSession()
    }
}
