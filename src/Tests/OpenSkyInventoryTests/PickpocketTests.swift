// The pickpocket chance, the take, and what a catch does.
// See docs/skyrim/crime/pickpocket.md.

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
struct PickpocketTests {
    private typealias Suite = InventoryCoordinatorTests
    private typealias Fixture = InventoryBaselineFixture

    private func chestHolder(_ harness: InventoryCoordinatorTests.Harness) throws
        -> InventoryHolder
    {
        try #require(harness.coordinator.containerTrade.containerHolder(for: Suite.chest))
    }

    private final class SkillRecorder: SkillUseReporting {
        var uses: [SkillUseEvent] = []

        func reportSkillUse(_ use: SkillUseEvent) -> Float {
            uses.append(use)
            return use.amount
        }
    }

    /// Both skills, the weight, the value, and being seen feed the chance.
    @Test func thePickpocketChanceReadsBothSkillsAndDetection() throws {
        let harness = try Suite.harness()
        let chest = try chestHolder(harness)
        harness.world.pickpocketSkills = [.player: 50, chest.key: 30]
        let sword = try #require(harness.coordinator.runtime?.inventory.baselines.items
            .definition(Fixture.sword))
        let settings = PickpocketSettings.vanilla
        let unseen = settings.clamped(settings.baseChance(PickpocketAttempt(
            thiefSkill: 50, targetSkill: 30, value: Float(sword.value), weight: sword.weight
        )))
        let pocket = harness.coordinator.pickpocketing
        #expect(pocket.pickpocketChance((Fixture.sword, 1), move: .take, target: chest) == unseen)
        harness.world.detected = true
        #expect(pocket.pickpocketChance((Fixture.sword, 1), move: .take, target: chest)
            == settings.clamped(unseen - settings.detectedPenalty))
    }

    /// The card counts one piece of a row that weighs something, the roll every piece.
    @Test func theCardCountsOnePiece() throws {
        let harness = try Suite.harness()
        let chest = try chestHolder(harness)
        harness.world.pickpocketSkills = [.player: 50, chest.key: 30]
        let pocket = harness.coordinator.pickpocketing
        let row = PocketRow(item: Fixture.sword, count: 3, copy: nil, move: .take)
        let one = pocket.pickpocketChance((Fixture.sword, 1), move: .take, target: chest)
        #expect(pocket.shownChance(row, target: chest) == Int(one))
    }

    /// A placed item only counts its value when the target owns it.
    @Test func aPlacedItemOfThePlayerIsWorthOneCoin() throws {
        let harness = try Suite.harness()
        let chest = try chestHolder(harness)
        harness.world.pickpocketSkills = [.player: 50, chest.key: 30]
        let inventory = try #require(harness.coordinator.runtime?.inventory)
        try inventory.add(Fixture.sword, count: 1, to: .player)
        let weight = inventory.baselines.items.weight(of: Fixture.sword)
        let settings = PickpocketSettings.vanilla
        let expected = settings.clamped(settings.baseChance(PickpocketAttempt(
            thiefSkill: 50, targetSkill: 30, value: 1, weight: weight
        )))
        #expect(harness.coordinator.pickpocketing.pickpocketChance(
            (Fixture.sword, 1), move: .place, target: chest
        ) == expected)
    }

    /// A roll under the chance moves the item, marked stolen, and teaches Pickpocket
    /// by its value; a roll over it moves nothing.
    @Test func aPickpocketRollDecidesTheTake() throws {
        let recorder = SkillRecorder()
        let harness = try Suite.harness(seams: InventorySeams(skillUses: recorder))
        let coordinator = harness.coordinator
        let chest = try #require(coordinator.containerTrade.containerHolder(for: Suite.chest))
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
        let harness = try Suite.harness()
        let coordinator = harness.coordinator
        let chest = try #require(coordinator.containerTrade.containerHolder(for: Suite.chest))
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
        let harness = try Suite.harness()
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
