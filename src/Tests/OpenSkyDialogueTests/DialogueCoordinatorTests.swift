// The dialogue shell over the fixture world: what it reads through
// `DialogueWorld`, the conversation steps, and the commands the speaker focus
// returns.

import OpenSkyConditions
@testable import OpenSkyDialogue
import OpenSkyDialogueFixtures
import OpenSkyDialogueInterface
import OpenSkyFeaturesTesting
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyQuestsInterface
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct DialogueCoordinatorTests {
    private let speaker = DialogueRuntimeFixture.speakerKey

    private func coordinator(
        world: FakeDialogueWorld,
        store: WorldStateStore = WorldStateStore()
    ) throws -> DialogueCoordinator {
        try DialogueCoordinator(
            store: store, world: world, index: DialogueRuntimeFixture.dialogueStore()
        )
    }

    private func world() throws -> FakeDialogueWorld {
        try FakeDialogueWorld(
            quests: QuestResolution(defaults: DialogueRuntimeFixture.questStore()),
            context: DialogueRuntimeFixture.context()
        )
    }

    // MARK: - Conversation

    @Test func withoutAnIndexNoConversationBegins() throws {
        let coordinator = try DialogueCoordinator(
            store: WorldStateStore(),
            world: world(),
            index: nil
        )
        #expect(coordinator.begin(with: speaker) == nil)
        #expect(coordinator.lastOutcome == "no dialogue index loaded")
    }

    @Test func withoutAQuestRuntimeNoConversationBegins() throws {
        let world = try world()
        world.quests = nil
        let coordinator = try coordinator(world: world)
        #expect(coordinator.begin(with: speaker) == nil)
    }

    @Test func beginKeepsTheSelectionForTheTrace() throws {
        let world = try world()
        let coordinator = try coordinator(world: world)
        #expect(coordinator.begin(with: speaker) != nil)
        #expect(coordinator.selection.offers.map(\.topic.rawValue) == [
            DialogueRuntimeFixture.urgentTopic,
            DialogueRuntimeFixture.ordinaryTopic
        ])
        #expect(coordinator.selection.rejected.contains {
            $0.topic.rawValue == DialogueRuntimeFixture.gatedTopic
        })
    }

    /// A force greet opens with its own topic and stores it as the opening. A topic with no
    /// response that passes gives nothing, so the speaker greets as usual.
    @Test func aForceGreetOpensWithItsTopic() throws {
        let coordinator = try coordinator(world: world())
        let info = coordinator.forcedGreeting(
            .topic(FormID(DialogueRuntimeFixture.ordinaryTopic)), speaker: speaker
        )
        #expect(info != nil)
        #expect(coordinator.greetingMemory.openings[speaker]?.info == info)
        #expect(coordinator.forcedGreeting(
            .topic(FormID(DialogueRuntimeFixture.gatedTopic)), speaker: speaker
        ) == nil)
        #expect(coordinator.forcedGreeting(.subtype("HELO"), speaker: speaker)?.rawValue
            == DialogueRuntimeFixture.greetingInfo)
    }

    /// Talking again within the 5 s greeting timer goes on without a greeting; later it
    /// greets again and restarts the timer.
    @Test func talkingAgainResumesWhileTheGreetingTimerRuns() throws {
        let coordinator = try coordinator(world: world())
        _ = coordinator.advanceDialogueMode(now: 10)
        #expect(!coordinator.resumesConversation(with: speaker))
        #expect(coordinator.greetingMemory.openings[speaker]?.info?.rawValue
            == DialogueRuntimeFixture.greetingInfo)
        _ = coordinator.advanceDialogueMode(now: 14)
        #expect(coordinator.resumesConversation(with: speaker))
        _ = coordinator.advanceDialogueMode(now: 16)
        #expect(!coordinator.resumesConversation(with: speaker))
        #expect(coordinator.resumesConversation(with: speaker))
    }

    /// `IsInDialogueWithPlayer` reads the open conversation, from its first selection
    /// on, and stays true until the dialogue mode time has run out.
    @Test func theSpeakerIsInDialogueUntilTheCountdownEnds() throws {
        let world = try world()
        let coordinator = try coordinator(world: world)
        let opened = try #require(coordinator.begin(with: speaker))
        #expect(opened.context.dialogue.isInDialogueWithPlayer(speaker))
        #expect(coordinator.dialogueMode.countdown(of: speaker) == 60)
        #expect(coordinator.closeConversation(.goodbye) == nil)
        #expect(coordinator.dialogueMode.playerCountdown == 0)
        _ = coordinator.advanceDialogueMode(now: 100)
        _ = coordinator.advanceDialogueMode(now: 130)
        let waiting = try #require(coordinator.runtime)
        #expect(waiting.context.dialogue.isInDialogueWithPlayer(speaker))
        _ = coordinator.advanceDialogueMode(now: 161)
        let closed = try #require(coordinator.runtime)
        #expect(!closed.context.dialogue.isInDialogueWithPlayer(speaker))
    }

    @Test func aRecordedGreetingIsSaid() throws {
        let world = try world()
        let store = WorldStateStore()
        let coordinator = try coordinator(world: world, store: store)
        let greeting = FormID(DialogueRuntimeFixture.greetingInfo)
        #expect(coordinator.recordGreeting(greeting, speaker: speaker) == [.spokeToPlayer(speaker)])
        let runtime = try #require(coordinator.runtime)
        #expect(runtime.hasBeenSaid(greeting))
    }

    /// The begin script runs at the choice, the end script after the last part, and the menu
    /// waits until that one is over.
    @Test func theMenuWaitsForTheEndScript() throws {
        let world = try world()
        let dispatcher = RecordingDialogueDispatcher()
        world.fragments = dispatcher
        let store = WorldStateStore()
        let coordinator = try coordinator(world: world, store: store)
        let id = FormID(DialogueRuntimeFixture.ordinaryInfo)
        _ = coordinator.begin(with: speaker)
        _ = coordinator.choose(id, speaker: speaker)
        #expect(dispatcher.phases == [.begin])
        dispatcher.isRunning = true
        #expect(coordinator.waitsForEndScript())
        #expect(coordinator.waitsForEndScript())
        #expect(dispatcher.phases == [.begin, .end], "it runs once")
        dispatcher.isRunning = false
        #expect(!coordinator.waitsForEndScript())
        guard case .topics = coordinator.finishResponse(speaker: speaker) else {
            Issue.record("the linked topics come after the script")
            return
        }
        #expect(dispatcher.phases == [.begin, .end])
        #expect(try #require(coordinator.runtime).saidState(of: id).saidCount == 1)
    }

    /// The response's topic links become the follow-up, and the list after the
    /// line shows them.
    @Test func choosingFollowsTheTopicLinks() throws {
        let world = try world()
        let coordinator = try coordinator(world: world)
        let id = FormID(DialogueRuntimeFixture.ordinaryInfo)
        let info = try #require(coordinator.choose(id, speaker: speaker).value)
        #expect(info.formID == id)
        #expect(coordinator.followUp?.next.offers.map(\.topic.rawValue)
            == [DialogueRuntimeFixture.urgentTopic])
        #expect(coordinator.lastOutcome?.hasPrefix("said ") == true)

        let end = coordinator.finishResponse(speaker: speaker)
        guard case let .topics(selection) = end else {
            Issue.record("expected topics, got \(end)")
            return
        }
        #expect(selection.offers.map(\.topic.rawValue) == [DialogueRuntimeFixture.urgentTopic])
        #expect(coordinator.followUp == nil)
    }

    /// A say-once line without links: the speaker's list is selected again,
    /// so the next response in the topic takes the spent one's place.
    @Test func aLineWithoutLinksSelectsTheTopicsAgain() throws {
        let world = try world()
        let coordinator = try coordinator(world: world)
        _ = coordinator.begin(with: speaker)
        let spent = FormID(DialogueRuntimeFixture.urgentFirstInfo)
        let chosen = coordinator.choose(spent, speaker: speaker)
        #expect(chosen.value != nil)
        #expect(chosen.commands == [.spokeToPlayer(speaker)])

        let end = coordinator.finishResponse(speaker: speaker)
        guard case let .topics(selection) = end else {
            Issue.record("expected topics, got \(end)")
            return
        }
        let urgent = try #require(selection.offers.first {
            $0.topic.rawValue == DialogueRuntimeFixture.urgentTopic
        })
        #expect(urgent.info.rawValue == DialogueRuntimeFixture.urgentSecondInfo)
        #expect(coordinator.selection == selection)
    }

    /// "He'll have nothing else to say when he's done here", so the line ends the talk.
    @Test func aLineThatLeavesNothingToSayEndsTheConversation() throws {
        let world = try world()
        let coordinator = try coordinator(world: world)
        _ = coordinator.begin(with: speaker)
        _ = coordinator.choose(FormID(DialogueRuntimeFixture.urgentFirstInfo), speaker: speaker)
        world.quests = QuestResolution(defaults: .empty)
        #expect(coordinator.finishResponse(speaker: speaker) == .close(.leaving))
    }

    @Test func anUnknownResponseIsRefusedWithItsFormID() throws {
        let world = try world()
        let coordinator = try coordinator(world: world)
        #expect(coordinator.choose(FormID(0xDEAD), speaker: speaker).value == nil)
        #expect(coordinator.lastOutcome?.hasPrefix("no loaded plugin declares INFO") == true)
    }

    @Test func finishingWithoutARuntimeLeavesTheList() throws {
        let coordinator = try DialogueCoordinator(
            store: WorldStateStore(),
            world: world(),
            index: nil
        )
        #expect(coordinator.finishResponse(speaker: speaker) == .unchanged)
    }

    @Test func stringsLoadOnce() throws {
        let world = try world()
        let coordinator = try coordinator(world: world)
        _ = coordinator.strings
        _ = coordinator.strings
        #expect(world.stringLoads == 1)
    }

    // MARK: - Speaker focus

    @Test func focusHoldsOnceAndFacesEveryFrame() throws {
        let world = try world()
        let coordinator = try coordinator(world: world)
        let eye = SIMD3<Float>(1, 2, 3)
        let first = coordinator.focus(on: speaker, playerEye: eye)
        let second = coordinator.focus(on: speaker, playerEye: eye)
        #expect(coordinator.heldSpeaker == speaker)
        #expect(first == [
            .suspendPackage(speaker),
            .stopActor(speaker),
            .faceActor(speaker, towards: eye)
        ])
        #expect(second == [.faceActor(speaker, towards: eye)])
    }

    @Test func releaseHandsTheSpeakerBack() throws {
        let world = try world()
        let coordinator = try coordinator(world: world)
        _ = coordinator.focus(on: speaker, playerEye: .zero)
        #expect(coordinator.releaseSpeakerFocus() == [
            .releaseFacing(speaker),
            .resumePackage(speaker)
        ])
        #expect(coordinator.releaseSpeakerFocus().isEmpty)
        #expect(coordinator.heldSpeaker == nil)
    }
}

/// Answers `DialogueWorld` with the fixture's quests and conditions.
@MainActor
final class FakeDialogueWorld: DialogueWorld {
    var quests: QuestResolution?
    let context: ConditionContext
    private(set) var stringLoads = 0

    init(quests: QuestResolution?, context: ConditionContext) {
        self.quests = quests
        self.context = context
    }

    func questStates() -> QuestResolution? {
        quests
    }

    func conditionContext() -> ConditionContext {
        context.using(.dialogueTests)
    }

    var fragments: (any DialogueFragmentDispatching)?

    func loadStrings() -> LocalizedStrings? {
        stringLoads += 1
        return nil
    }
}
