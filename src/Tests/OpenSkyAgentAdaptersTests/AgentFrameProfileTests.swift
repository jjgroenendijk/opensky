// The frame profile adapter without a renderer: the game context a recording reads each
// frame, and where a recording goes by default.

import Foundation
@testable import OpenSkyAgentAdapters
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyQuestsInterface
import OpenSkyRenderCore
import OpenSkySessionTesting
import OpenSkyWorldInterface
import Testing

@MainActor
struct AgentFrameProfileTests {
    private let host = AgentHost()

    /// The camera stands in exterior cell 2,-1.
    private func startSession() {
        let session = FakeGameSessionPort()
        session.freeFlyCameraValue = FreeFlyCamera(position: SIMD3(8202, -10, 0), yaw: 0, pitch: 0)
        session.gameTimeValue = RendererGameTime()
        host.gameSession = session
    }

    private static func quest(_ formID: UInt32, _ editorID: String, type: UInt32) throws -> Quest {
        try QuestFixture.quest(
            formID: formID,
            fields: QuestFixture.editorID(editorID) + QuestFixture.general(type: type)
        )
    }

    @Test func theContextNamesTheCellAndTheShownMainQuest() throws {
        #expect(FrameProfileContextReader(game: host).read() == FrameProfileContext())
        startSession()
        let runtime = FakeQuestRuntimePort()
        let key = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x14)
        runtime.runningQuestsResult = try [
            (Self.quest(0x100, "MQ101", type: 1), key),
            (Self.quest(0x200, "SideQuest", type: 8), key)
        ]
        runtime.stateOfResult = QuestRuntimeState(
            isRunning: true, stagesReached: [5, 10],
            journalLog: QuestJournalLog(stage: 10, items: [])
        )
        host.fakeJournalMenu.questRuntime = runtime
        let reader = FrameProfileContextReader(game: host)

        let context = reader.read()
        #expect(context.quest == "MQ101")
        #expect(context.questStage == 10)
        #expect(context.cell == "2,-1")
        #expect(context.gameDays != nil)

        runtime.stateOfResult = QuestRuntimeState(isCompleted: true, stagesReached: [10])
        for _ in 0 ..< FrameProfileContextReader.questInterval {
            _ = reader.read()
        }
        #expect(reader.read().quest == nil)
    }

    @Test func theDefaultFolderIsStampedInUTC() throws {
        let folder = try AgentFrameProfileAdapter.defaultFolder(now: Date(timeIntervalSince1970: 0))
        #expect(folder.lastPathComponent == "19700101T000000")
        #expect(try folder
            .deletingLastPathComponent() == (AgentFrameProfileAdapter.recordingsFolder()))
    }
}
