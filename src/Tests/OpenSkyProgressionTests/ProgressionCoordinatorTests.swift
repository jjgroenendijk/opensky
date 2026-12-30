// The progression shell over the fixture tree: the readout's selections, the
// perk-point spend and its refusals, and the world reads it makes.

import OpenSkyActorsInterface
import OpenSkyConditions
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyProgression
import OpenSkyProgressionInterface
import Testing

@MainActor
struct ProgressionCoordinatorTests {
    private static let damageNode: UInt32 = 1
    private let damageRank1 = PerkRuntimeFixture.key(PerkRuntimeFixture.Perk.damageRank1)
    private let oneHanded = PerkRuntimeFixture.oneHandedIndex

    private func coordinator(world: FakeProgressionWorld) throws -> ProgressionCoordinator {
        try ProgressionCoordinatorFixture.make(world: world)
    }

    // MARK: - Without game data

    @Test func withoutGameDataThePanelIsUnavailable() {
        let coordinator = ProgressionCoordinator(
            perks: PerkCoordinator(world: FakeProgressionWorld(), runtime: nil),
            world: FakeProgressionWorld(),
            data: nil
        )

        #expect(coordinator.snapshot == .unavailable)
        #expect(coordinator.reportSkillUse(SkillUseEvent(
            actor: .player,
            action: .blockedBlow,
            amount: 10
        )) == 0)
        #expect(coordinator.modifyPerkPoints(by: 1) == nil)
        #expect(
            coordinator.changePerkPoints(by: 1).text(training: .vanilla)
                == "Progression unavailable: no game data loaded."
        )
        #expect(coordinator.spendPerkPoint(on: damageRank1) == .failure(.noPerkPoints))
        #expect(coordinator.chooseAttribute(.health) == .failure(.noAttributePickOwed))
    }

    // MARK: - Selection

    @Test func wiringSelectsTheFirstBoxOfTheSelectedTree() throws {
        let world = FakeProgressionWorld()
        let coordinator = try coordinator(world: world)

        #expect(coordinator.skillSelection == oneHanded)
        #expect(coordinator.nodeSelection == coordinator.treeReader
            .perkTreeNodes(forSkill: oneHanded)[0].node)
    }

    @Test func aNonSkillIndexIsIgnored() throws {
        let world = FakeProgressionWorld()
        let coordinator = try coordinator(world: world)

        coordinator.selectSkill(24)

        #expect(coordinator.skillSelection == oneHanded)
    }

    @Test func changingSkillMovesTheBoxToTheNewTree() throws {
        let world = FakeProgressionWorld()
        let coordinator = try coordinator(world: world)
        coordinator.nodeSelection = Self.damageNode

        coordinator.selectSkill(oneHanded + 1)

        #expect(coordinator.skillSelection == oneHanded + 1)
        #expect(coordinator.nodeSelection == 0)
    }

    // MARK: - Perk points

    @Test func aSpendWithoutPointsIsRefused() throws {
        let world = FakeProgressionWorld()
        let coordinator = try coordinator(world: world)
        coordinator.nodeSelection = Self.damageNode

        #expect(coordinator.spendPointOnSelectedPerk()
            .text(training: .vanilla) == "No perk points to spend.")
        #expect(coordinator.perks.ownership(of: .player)?.isEmpty == true)
    }

    @Test func aSpendGrantsThePerkAndTakesThePoint() throws {
        let world = FakeProgressionWorld()
        let coordinator = try coordinator(world: world)
        coordinator.nodeSelection = Self.damageNode
        #expect(coordinator.changePerkPoints(by: 1)
            .text(training: .vanilla) == "Changed perk points by 1: 1 unspent.")

        #expect(coordinator.spendPerkPoint(on: damageRank1).map(\.perkPoints) == .success(0))
        #expect(coordinator.perks.ownership(of: .player) == [damageRank1])
        #expect(world.reconciled == [.player])
    }

    @Test func anOwnedPerkIsRefusedAndKeepsThePoint() throws {
        let world = FakeProgressionWorld()
        let coordinator = try coordinator(world: world)
        coordinator.perks.add(damageRank1, to: .player)
        _ = coordinator.modifyPerkPoints(by: 1)

        guard case .failure(.perkRefused) = coordinator.spendPerkPoint(on: damageRank1) else {
            Issue.record("an owned perk was bought again")
            return
        }
        #expect(coordinator.modifyPerkPoints(by: 0) == 1)
    }

    @Test func grantAndRevokeReportWhatChanged() throws {
        let world = FakeProgressionWorld()
        let coordinator = try coordinator(world: world)
        coordinator.nodeSelection = Self.damageNode

        #expect(coordinator.grantSelectedPerk()
            .text(training: .vanilla) == "Granted Damage Rank 1.")
        #expect(coordinator.grantSelectedPerk()
            .text(training: .vanilla) == "Damage Rank 1 was already owned.")
        #expect(coordinator.revokeSelectedPerk()
            .text(training: .vanilla) == "Removed Damage Rank 1.")
        #expect(coordinator.revokeSelectedPerk()
            .text(training: .vanilla) == "Damage Rank 1 was not owned.")
    }

    @Test func theTreeEntryGrantsNoPerk() throws {
        let world = FakeProgressionWorld()
        let coordinator = try coordinator(world: world)
        coordinator.nodeSelection = coordinator.treeReader.perkTreeNodes(forSkill: oneHanded)[0]
            .node

        #expect(coordinator.grantSelectedPerk()
            .text(training: .vanilla) == "This box grants no perk.")
    }

    // MARK: - World reads

    @Test func theInspectionPrintsConditionsThroughTheWorld() throws {
        let world = FakeProgressionWorld()
        let coordinator = try coordinator(world: world)

        let inspection = coordinator.treeReader.perkInspection(
            node: Self.damageNode,
            forSkill: oneHanded
        )

        #expect(inspection?.name == "Damage Rank 1")
        #expect(inspection?.conditions.allSatisfy { $0.hasPrefix("function ") } == true)
    }

    @Test func aSkillUseAsksTheWorldWhatTheTargetWears() throws {
        let world = FakeProgressionWorld()
        let coordinator = try coordinator(world: world)
        let target = ReferenceKey.plugin(name: "perkruntime.esm", objectID: 0x0900)

        _ = coordinator.skills?.wornArmor(target)

        #expect(world.wornArmorReads == [target])
    }

    // MARK: - Speech

    /// A won speech check, a trade, and a pickpocket each teach their skill.
    @Test func speechAndPickpocketUsesClaimTheirSkills() throws {
        let speech = ActorValueIdentity.index(named: "Speech")
        #expect(SkillUseAction.speechCheck.skillIndex == speech)
        #expect(SkillUseAction.barter.skillIndex == speech)
        #expect(SkillUseAction.pickpocket.skillIndex == ActorValueIdentity
            .index(named: "Pickpocket"))
        let coordinator = try coordinator(world: FakeProgressionWorld())
        let before = coordinator.skills?.tally
        coordinator.reportSpeechCheckWon()
        let after = try #require(coordinator.skills?.tally)
        #expect(after.uses + after.missingParameters
            == (before?.uses ?? 0) + (before?.missingParameters ?? 0) + 1)
    }

    // MARK: - Story events

    @Test func aSkillPointAndALevelUpFireTheirStoryEvents() throws {
        let recorder = StoryEventRecorder()
        let coordinator = try ProgressionCoordinatorFixture.make(
            world: FakeProgressionWorld(), storyEvents: recorder
        )

        #expect(coordinator.incrementSkill(oneHanded))
        coordinator.awardCharacterExperience(100_000)
        #expect(recorder.events("LEVL").isEmpty, "the level waits for the skills menu")
        #expect(coordinator.leveling?.level == 1)
        coordinator.skillsMenuWillOpen()

        #expect(recorder.events("SKIL").map(\.value1) == [Float(oneHanded)])
        #expect(coordinator.leveling?.level == 2)
        #expect(recorder.events("LEVL").map(\.value1) == [2])
    }

    /// Several earned levels: the menu gives one, then its pick, then the next.
    @Test func theSkillsMenuGivesOneLevelPerPick() throws {
        let coordinator = try coordinator(world: FakeProgressionWorld())
        coordinator.awardCharacterExperience(250)
        #expect(coordinator.leveling?.levelsReady == 2)

        coordinator.skillsMenuWillOpen()
        #expect(coordinator.skillsMenuPlayer.level == 2)
        #expect(coordinator.skillsMenuPlayer.pendingAttributePicks == 1)
        // Opening the menu again with the pick still owed gives nothing more.
        coordinator.skillsMenuWillOpen()
        #expect(coordinator.skillsMenuPlayer.level == 2)

        _ = coordinator.skillsMenuChooseAttribute(.health)
        #expect(coordinator.skillsMenuPlayer.level == 3)
        #expect(coordinator.skillsMenuPlayer.pendingAttributePicks == 1)
        _ = coordinator.skillsMenuChooseAttribute(.health)
        #expect(coordinator.skillsMenuPlayer.level == 3)
        #expect(coordinator.skillsMenuPlayer.pendingAttributePicks == 0)
    }

    @Test func beastFormHoldsTheLevelBack() throws {
        let world = FakeProgressionWorld()
        world.beastTree = .werewolf
        let coordinator = try coordinator(world: world)
        coordinator.awardCharacterExperience(100)
        coordinator.skillsMenuWillOpen()
        #expect(coordinator.leveling?.level == 1)
        world.beastTree = nil
        coordinator.skillsMenuWillOpen()
        #expect(coordinator.leveling?.level == 2)
    }

    @Test func aWaitingLevelRepeatsItsNoticeEveryFiveMinutes() throws {
        let coordinator = try coordinator(world: FakeProgressionWorld())
        let notice = ProgressionCommand.showNotification(
            ProgressionTexts.vanilla.levelUpAvailable
        )
        coordinator.advanceLevelNotice(by: 1)
        #expect(coordinator.takeCommands().isEmpty)
        coordinator.awardCharacterExperience(100)
        coordinator.advanceLevelNotice(by: 1)
        #expect(coordinator.takeCommands() == [notice])
        coordinator.advanceLevelNotice(by: 299)
        #expect(coordinator.takeCommands().isEmpty)
        coordinator.advanceLevelNotice(by: 1)
        #expect(coordinator.takeCommands() == [notice])
        coordinator.skillsMenuWillOpen()
        coordinator.advanceLevelNotice(by: 300)
        #expect(!coordinator.takeCommands().contains(notice))
    }

    @Test func aSkillPointAndALevelUpShowTheirNotices() throws {
        let world = FakeProgressionWorld()
        var texts = ProgressionTexts.vanilla
        texts.skillIncreased = "%s rose to %i"
        let coordinator = try ProgressionCoordinatorFixture.make(world: world, texts: texts)

        #expect(coordinator.incrementSkill(oneHanded))
        coordinator.awardCharacterExperience(100_000)
        coordinator.advanceLevelNotice(by: 0)

        let name = coordinator.skillName(oneHanded)
        let commands = coordinator.takeCommands()
        guard case let .showNotification(first) = commands.first else {
            Issue.record("no skill notice")
            return
        }
        #expect(first.hasPrefix("\(name) rose to "))
        let levels = commands.compactMap {
            if case let .countSkillIncrease(level) = $0 { level } else { nil }
        }
        #expect(levels.count == 1)
        #expect(first.hasSuffix(" \(levels.first ?? 0)"))
        #expect(commands.contains(.showNotification(ProgressionTexts.vanilla.levelUpAvailable)))
    }

    /// The game's own plugins keep a skill's name in the string tables.
    @Test func aSkillNoticeShowsTheNameFromTheStringTable() throws {
        let world = FakeProgressionWorld()
        world.strings = ProgressionCoordinatorFixture.strings("One-handed arms")
        var texts = ProgressionTexts.vanilla
        texts.skillIncreased = "%s rose to %i"
        let coordinator = try ProgressionCoordinatorFixture.make(
            world: world, texts: texts,
            information: ProgressionCoordinatorFixture.localizedInformation()
        )
        #expect(coordinator.incrementSkill(oneHanded))
        #expect(
            coordinator.takeCommands().contains(.showNotification("One-handed arms rose to 16"))
        )
    }

    /// The skill with the least progress loses it first.
    @Test func aJailTermClearsTheProgressOfASkill() throws {
        let world = FakeProgressionWorld()
        #expect(ProgressionCoordinator(
            perks: PerkCoordinator(world: world, runtime: nil), world: world, data: nil
        ).loseJailProgress(ofSkills: 1).isEmpty)
        let coordinator = try coordinator(world: world)
        #expect(coordinator.loseJailProgress(ofSkills: 0).isEmpty)
        let lost = coordinator.loseJailProgress(ofSkills: 1)
        #expect(lost == [ActorValueIdentity.firstSkillIndex])
    }
}
