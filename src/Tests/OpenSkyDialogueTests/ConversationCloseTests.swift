// The end of a conversation (docs/skyrim/dialogue/mode.md#when-the-menu-closes).

import Foundation
@testable import OpenSkyDialogue
import OpenSkyDialogueFixtures
@testable import OpenSkyDialogueInterface
import OpenSkyEngineTesting
import OpenSkyFeaturesTesting
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyQuestsInterface
import OpenSkyWorldState
import Testing

@MainActor
struct ConversationCloseTests {
    private static let topic: UInt32 = 0x100
    private static let linked: UInt32 = 0x110
    private static let walkAwayTopic: UInt32 = 0x120
    private static let partingTopic: UInt32 = 0x130
    private static let walkAway: UInt16 = 0x80
    private static let goodbye: UInt16 = 0x01

    private let speaker = DialogueRuntimeFixture.speakerKey

    private static func topic(_ id: UInt32, extra: Data = Data(), info: Data) -> Data {
        DialogueFixture.topicRecord(
            formID: id, fields: DialogueFixture.editorID("Topic\(id)") + extra
        ) + DialogueFixture.topicChildren(parent: id, infos: info)
    }

    private static func info(_ id: UInt32, flags: UInt16 = 0, extra: Data = Data()) -> Data {
        DialogueFixture.infoRecord(
            formID: id, fields: DialogueFixture.infoData(flags: flags) + extra
                + DialogueFixture.response()
        )
    }

    /// A topic that leads to a choice list, its walk-away line, and a parting line.
    private func coordinator(flags: UInt16) throws -> DialogueCoordinator {
        let links = DialogueFixture.word("TCLT", Self.linked)
            + DialogueFixture.word("TWAT", Self.walkAwayTopic)
        let children = Self.topic(
            Self.topic, info: Self.info(0x200, flags: flags, extra: links)
        ) + Self.topic(Self.linked, info: Self.info(0x210))
            + Self.topic(Self.walkAwayTopic, info: Self.info(0x220))
            + Self.topic(
                Self.partingTopic,
                extra: DialogueFixture.topicData(category: 7) + DialogueFixture.subtype("GBYE"),
                info: Self.info(0x230)
            )
        let coordinator = try DialogueCoordinator(
            store: WorldStateStore(),
            world: FakeDialogueWorld(
                quests: QuestResolution(defaults: DialogueRuntimeFixture.questStore()),
                context: DialogueRuntimeFixture.context()
            ),
            index: DialogueFixture.store(dialogueChildren: children)
        )
        _ = coordinator.advanceDialogueMode(now: 0)
        _ = coordinator.begin(with: speaker)
        _ = coordinator.focus(on: speaker, playerEye: .zero)
        _ = coordinator.choose(FormID(0x200), speaker: speaker)
        return coordinator
    }

    @Test func aGoodbyeGoesBackToThePackageAtOnce() throws {
        let coordinator = try coordinator(flags: Self.goodbye)
        #expect(coordinator.finishResponse(speaker: speaker) == .close(.goodbye))
        #expect(coordinator.closeConversation(.goodbye) == nil)
        #expect(coordinator.releaseSpeakerFocus()
            == [.releaseFacing(speaker), .resumePackage(speaker)])
        #expect(coordinator.dialogueMode.countdown(of: speaker) == 60)
        #expect(!coordinator.speechClock.isReady(.hello, speaker: speaker, now: 1))
    }

    @Test func leavingSaysAPartingLineAndTheSpeakerStands() throws {
        let coordinator = try coordinator(flags: 0)
        #expect(coordinator.closeConversation(.leaving)
            == DialogueFarewell(info: FormID(0x230), cutsVoice: false))
        #expect(coordinator.releaseSpeakerFocus()
            == [.releaseFacing(speaker), .letStand(speaker)])
        #expect(coordinator.dialogueMode.countdown(of: speaker) == 5)
        #expect(coordinator.speechClock.isReady(.hello, speaker: speaker, now: 1))
        #expect(coordinator.advanceDialogueMode(now: 4).isEmpty)
        #expect(coordinator.advanceDialogueMode(now: 5) == [.endStanding(speaker)])
        #expect(coordinator.advanceDialogueMode(now: 9).isEmpty)
    }

    /// The voice of the response goes on after the close. Its end is the end of the standing
    /// time, and it sets the countdown to 5 seconds again.
    @Test func theEndOfTheVoiceEndsTheStandingTime() throws {
        let coordinator = try coordinator(flags: 0)
        _ = coordinator.closeConversation(.leaving)
        #expect(coordinator.talkStays == [speaker])
        _ = coordinator.advanceDialogueMode(now: 3)
        #expect(coordinator.dialogueMode.countdown(of: speaker) == 2)
        #expect(coordinator.lineEnded(by: speaker) == [.endStanding(speaker)])
        #expect(coordinator.talkStays.isEmpty)
        #expect(coordinator.dialogueMode.countdown(of: speaker) == 5)
        _ = coordinator.advanceDialogueMode(now: 4)
        #expect(coordinator.lineEnded(by: speaker).isEmpty)
        #expect(coordinator.dialogueMode.countdown(of: speaker) == 4)
    }

    /// The walk-away line comes instead of the parting line, also before the choice list.
    @Test(arguments: [true, false])
    func leavingAWalkAwayResponseSaysItsLine(showsList: Bool) throws {
        let coordinator = try coordinator(flags: Self.walkAway)
        if showsList {
            _ = coordinator.finishResponse(speaker: speaker)
        }
        #expect(coordinator.closeConversation(.leaving)
            == DialogueFarewell(info: FormID(0x220), cutsVoice: true))
        #expect(!coordinator.speechClock.isReady(.hello, speaker: speaker, now: 1))
    }

    @Test func aDismissedMenuSaysNothing() throws {
        let coordinator = try coordinator(flags: Self.walkAway)
        #expect(coordinator.closeConversation(.dismissed) == nil)
        #expect(coordinator.closeConversation(.leaving) == nil, "it is closed already")
        #expect(coordinator.releaseSpeakerFocus().contains(.resumePackage(speaker)))
    }

    @Test func talkingAgainEndsTheStandingTime() throws {
        let coordinator = try coordinator(flags: 0)
        _ = coordinator.closeConversation(.leaving)
        _ = coordinator.releaseSpeakerFocus()
        _ = coordinator.begin(with: speaker)
        #expect(coordinator.advanceDialogueMode(now: 6).isEmpty)
    }

    /// About a minute without a choice closes the menu; the voice and the face hold the time.
    @Test func theCountdownRunsOutWhileTheSpeakerIsSilent() throws {
        let coordinator = try coordinator(flags: 0)
        _ = coordinator.advanceDialogueMode(now: 30)
        #expect(coordinator.dialogueMode.countdown(of: speaker) == 60, "it says a line")
        _ = coordinator.finishResponse(speaker: speaker)
        coordinator.holdsCountdown = true
        _ = coordinator.advanceDialogueMode(now: 100)
        #expect(!coordinator.countdownRanOut)
        coordinator.holdsCountdown = false
        _ = coordinator.advanceDialogueMode(now: 159)
        #expect(!coordinator.countdownRanOut)
        _ = coordinator.advanceDialogueMode(now: 161)
        #expect(coordinator.countdownRanOut)
        _ = coordinator.closeConversation(.leaving)
        #expect(!coordinator.countdownRanOut)
    }

    /// The mark that the voice of the response still goes on is its end script that waits.
    @Test func theEndScriptWaitsForTheVoiceAfterAClose() throws {
        let coordinator = try coordinator(flags: Self.goodbye)
        #expect(coordinator.closeConversation(.goodbye) == nil, "skipped on its last part")
        #expect(coordinator.dialogueMode.countdown(of: speaker) == 60)
        _ = coordinator.lineEnded(by: speaker)
        #expect(coordinator.dialogueMode.countdown(of: speaker) == 5)
        #expect(coordinator.unheardResponse == nil)
    }

    @Test(arguments: [0, 1, 2])
    func aCutLosesTheEndScriptWithMoreThanOnePartLeft(partsLeft: Int) throws {
        let coordinator = try coordinator(flags: Self.goodbye)
        _ = coordinator.closeConversation(.dismissed)
        coordinator.voiceCut(of: speaker, partsLeft: partsLeft)
        #expect(coordinator.unheardResponse == nil)
        #expect(coordinator.dialogueMode.countdown(of: speaker) == (partsLeft > 1 ? 60 : 5))
    }
}
