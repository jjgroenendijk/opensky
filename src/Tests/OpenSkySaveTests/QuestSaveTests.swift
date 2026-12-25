// QSTS chunk: quest state in the native save.
// An older build must still load the save, which the renamed-tag case
// simulates, and `RDLT` must gain no entry for a reference whose only
// component is this one.

import Foundation
import OpenSkyConditions
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyQuestsInterface
@testable import OpenSkySave
import OpenSkySaveFixtures
@testable import OpenSkyWorldState
import Testing

@MainActor
struct QuestSaveTests {
    private let mainQuest = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x0003_5EE4)
    private let sideQuest = ReferenceKey.plugin(name: "dawnguard.esm", objectID: 0x0001_00FF)

    private func started() -> QuestRuntimeState {
        QuestRuntimeState(
            isRunning: true,
            isCompleted: true,
            stagesReached: [10, 20, 200],
            objectives: [
                QuestObjectiveState(index: 20, isCompleted: true),
                QuestObjectiveState(index: 10, isDisplayed: true, isFailed: true)
            ],
            isFailed: true,
            journalLog: QuestJournalLog(stage: 20, items: [0, 2])
        ).copyingGlobals([FormID(0x0001_2345): 3.5, FormID(0x0200_0801): -1])
            .storingAliasObjects([3: FormID(0x0001_0042), 1: FormID(0x0000_0007)]).inRun(4)
    }

    /// A snapshot with three shapes: a quest whose only delta is its state, a
    /// second quest, and an ordinary reference with no quest state at all.
    private func snapshot() -> WorldStateSnapshot {
        let entries = [
            OpenSkySaveFixture.entry(key: mainQuest, cell: nil, components: [started().erased]),
            OpenSkySaveFixture.entry(
                key: sideQuest,
                cell: nil,
                components: [QuestRuntimeState(isRunning: true, stagesReached: [5]).erased]
            )
        ]
        return OpenSkySaveFixture.snapshot(
            entries,
            bystanderCell: OpenSkySaveFixture.whiterun,
            nextGeneratedSequence: 3,
            sequence: 42
        )
    }

    private func encode(_ snapshot: WorldStateSnapshot) -> Data {
        OpenSkySaveFixture.encode(snapshot)
    }

    // MARK: - Round trip

    @Test func questStateSurvivesAnEncodeAndDecode() throws {
        let original = snapshot()
        let file = try OpenSkySaveDecoder.decode(encode(original))
        #expect(file.snapshot == original)

        let delta = try #require(file.snapshot[mainQuest])
        #expect(delta.sortedKinds == [.quest])
        let decoded = try #require(delta.component(QuestRuntimeState.self))
        #expect(decoded == started())
        #expect(decoded.currentStage == 200)
        #expect(decoded.isStageDone(20))
        #expect(!decoded.isStageDone(30))
        #expect(decoded.objective(10).isDisplayed)
        #expect(decoded.objective(10).isFailed)
        #expect(!decoded.objective(10).isCompleted)
        #expect(decoded.objective(20).isCompleted)
        #expect(decoded.isFailed)
        #expect(decoded.journalLog == QuestJournalLog(stage: 20, items: [0, 2]))
    }

    /// A start that waits in the queue is saved, so the quest still starts after a load.
    @Test func aQueuedStartSurvivesAnEncodeAndDecode() throws {
        var event = StoryEventData(event: "KILL")
        event.actor1 = mainQuest
        event.actor2 = .player
        event.location1 = ResolvedFormID(plugin: "skyrim.esm", objectID: 0x18A56)
        event.form = FormID(0x0001_397E)
        event.value1 = 2
        let queued = QuestRuntimeState(stagesReached: [5]).restoringStart(QuestStartState(
            phase: .queued, order: 7, stages: [10, 20], event: event, hasRun: true
        ))
        let original = OpenSkySaveFixture.snapshot(
            [OpenSkySaveFixture.entry(key: mainQuest, cell: nil, components: [queued.erased])],
            bystanderCell: OpenSkySaveFixture.whiterun,
            nextGeneratedSequence: 3,
            sequence: 42
        )
        let file = try OpenSkySaveDecoder.decode(encode(original))
        let decoded = try #require(file.snapshot[mainQuest]?.component(QuestRuntimeState.self))
        #expect(decoded == queued)
        #expect(decoded.start.stages == [10, 20] && decoded.start.order == 7)
    }

    @Test func decodedEntriesStayInReferenceKeyOrder() throws {
        let file = try OpenSkySaveDecoder.decode(encode(snapshot()))
        #expect(file.snapshot.keys == file.snapshot.keys.sorted())
    }

    /// Restoring a decoded save into a live store puts the quests back where
    /// they were, which is the property a loaded game depends on.
    @Test func restoringASaveBringsQuestStateBack() throws {
        let file = try OpenSkySaveDecoder.decode(encode(snapshot()))
        let store = WorldStateStore()
        store.restore(from: file.snapshot)
        #expect(store.dirtyCount == 3)
        #expect(store.component(QuestRuntimeState.self, for: mainQuest) == started())
        #expect(store.snapshot() == file.snapshot)
    }

    /// Two stores that reached the same end state in different orders write
    /// identical bytes, because the component sorts its stages and objectives.
    @Test func encodingIsDeterministicAcrossMutationOrder() {
        let ascending = QuestRuntimeState(
            isRunning: true,
            stagesReached: [10, 20],
            objectives: [
                QuestObjectiveState(index: 10, isDisplayed: true),
                QuestObjectiveState(index: 20, isCompleted: true)
            ]
        )
        let descending = QuestRuntimeState(
            isRunning: true,
            stagesReached: [20, 10],
            objectives: [
                QuestObjectiveState(index: 20, isCompleted: true),
                QuestObjectiveState(index: 10, isDisplayed: true)
            ]
        )
        #expect(encode(single(ascending)) == encode(single(descending)))
    }

    private func single(_ state: QuestRuntimeState) -> WorldStateSnapshot {
        WorldStateSnapshot(
            entries: [OpenSkySaveFixture.entry(
                key: mainQuest, cell: nil, components: [state.erased]
            )],
            nextGeneratedSequence: 1
        )
    }

    // MARK: - Additive-chunk tolerance

    /// A session that touched no quest writes no `QSTS` chunk at all, so its
    /// bytes are the ones this encoder produced before the chunk existed.
    @Test func aSaveWithNoQuestStateCarriesNoChunk() {
        let encoded = encode(OpenSkySaveFixture.richSnapshot())
        #expect(OpenSkySaveFixture.offset(
            ofChunk: OpenSkySaveFormat.ChunkTag.questStates, in: encoded
        ) == nil)
    }

    /// The older-build case: the same file with the chunk tag renamed to one
    /// nothing knows decodes cleanly, losing only the quest state. That is what
    /// "additive, no version bump" buys.
    @Test func anUnknownChunkTagIsSkippedByItsLength() throws {
        let encoded = encode(snapshot())
        let offset = try #require(OpenSkySaveFixture.offset(
            ofChunk: OpenSkySaveFormat.ChunkTag.questStates, in: encoded
        ))
        let renamed = OpenSkySaveFixture.patching(
            encoded, at: offset, with: Array("ZZZZ".utf8)
        )
        let file = try OpenSkySaveDecoder.decode(renamed)
        #expect(file.formatVersion == OpenSkySaveFormat.currentVersion)
        #expect(file.snapshot.nextGeneratedSequence == 3)
        // The quests had no other component, so nothing of them is left — which
        // is exactly the world an older build should restore.
        #expect(file.snapshot[mainQuest] == nil)
        #expect(file.snapshot[sideQuest] == nil)
        #expect(file.snapshot.dirtyCount == 1)
    }

    /// A build that does not know `QJLG` keeps the quest state without its log entry.
    @Test func anUnknownJournalLogChunkLosesOnlyTheLog() throws {
        let encoded = encode(snapshot())
        let offset = try #require(OpenSkySaveFixture.offset(
            ofChunk: OpenSkySaveFormat.ChunkTag.questJournalLogs, in: encoded
        ))
        let file = try OpenSkySaveDecoder.decode(OpenSkySaveFixture.patching(
            encoded, at: offset, with: Array("ZZZZ".utf8)
        ))
        let decoded = try #require(file.snapshot[mainQuest]?.component(QuestRuntimeState.self))
        #expect(decoded.journalLog == nil)
        #expect(decoded.isFailed)
        #expect(decoded.stagesReached == [10, 20, 200])
    }

    @Test func theJournalListSurvivesAnEncodeAndDecode() throws {
        var older = QuestJournalRun(quest: mainQuest, number: 3)
        older.log = QuestJournalLog(stage: 20, items: [0, 2])
        older.globals = [FormID(0x0001_2345): 3.5, FormID(0x0001_2344): 1]
        older.objects = [3: FormID(0x0001_0042), 1: FormID(0x0000_0007)]
        let ledger = QuestJournalLedger(
            entries: [
                .init(
                    quest: mainQuest, run: 3,
                    objective: QuestObjectiveState(index: 10, isDisplayed: true, isFailed: true)
                ),
                .init(quest: sideQuest, run: 0, objective: QuestObjectiveState(index: 5))
            ],
            olderRuns: [older, QuestJournalRun(quest: sideQuest, number: 1)]
        )
        let original = OpenSkySaveFixture.snapshot(
            [OpenSkySaveFixture.entry(key: .player, cell: nil, components: [ledger.erased])],
            bystanderCell: OpenSkySaveFixture.whiterun
        )
        let file = try OpenSkySaveDecoder.decode(encode(original))
        #expect(file.snapshot[.player]?.component(QuestJournalLedger.self) == ledger)
        #expect(file.snapshot == original)
    }

    /// The reverse direction: a file written before the chunk existed loads
    /// with every quest reading from plugin data again.
    @Test func aFileWithNoQuestChunkLoadsCleanly() throws {
        let file = try OpenSkySaveDecoder.decode(OpenSkySaveFixture.file(chunks: [
            OpenSkySaveFixture.allocatorChunk(4),
            OpenSkySaveFixture.deltasChunk(count: 0)
        ]))
        #expect(file.snapshot.entries.isEmpty)
        #expect(file.snapshot.nextGeneratedSequence == 4)
    }

    // MARK: - Corruption

    /// Quest state is not an `RDLT` component kind, so a file claiming
    /// otherwise is rejected rather than half read.
    @Test func rdltRejectsAQuestComponentTag() {
        let payload = OpenSkySaveFixture.entriesPayload(
            count: 1,
            entries: OpenSkySaveFixture.entryBytes(
                componentCount: 1, components: OpenSkySaveFixture.bytes([6, 0])
            )
        )
        #expect(throws: OpenSkySaveError.self) {
            try OpenSkySaveDecoder.decode(
                OpenSkySaveFixture.file(chunks: [OpenSkySaveFixture.chunk("RDLT", payload)])
            )
        }
    }

    /// A declared entry count that cannot fit in the bytes left is refused
    /// before anything is reserved, the same bounds rule every chunk follows.
    @Test func animpossibleEntryCountIsRejected() {
        var payload = BinaryWriter()
        payload.writeUInt32(0xFFFF_FFFF)
        #expect(throws: OpenSkySaveError.self) {
            try OpenSkySaveQuestDecoder.decodeQuestStates(payload.data)
        }
    }

    /// So is an impossible stage count inside an otherwise valid entry.
    @Test func anImpossibleStageCountIsRejected() {
        var payload = BinaryWriter()
        payload.writeUInt32(1)
        payload.writeKey(mainQuest)
        payload.writeUInt8(OpenSkySaveFormat.QuestFlag.running)
        payload.writeUInt32(0x00FF_FFFF)
        #expect(throws: OpenSkySaveError.self) {
            try OpenSkySaveQuestDecoder.decodeQuestStates(payload.data)
        }
    }

    /// Unknown bits in an objective's flag byte are ignored rather than
    /// refused, so a chunk a newer build wrote still restores what this build
    /// understands.
    @Test func unknownObjectiveFlagBitsAreIgnored() throws {
        var payload = BinaryWriter()
        payload.writeUInt32(1)
        payload.writeKey(mainQuest)
        payload.writeUInt8(OpenSkySaveFormat.QuestFlag.running)
        payload.writeUInt32(0)
        payload.writeUInt32(1)
        payload.writeUInt16(7)
        payload.writeUInt8(0xFF)
        payload.writeUInt32(0)
        payload.writeUInt32(0)
        payload.writeUInt32(2)
        let entries = try OpenSkySaveQuestDecoder.decodeQuestStates(payload.data)
        let state = try #require(entries.first?.state)
        #expect(state.isRunning)
        #expect(state.objective(7).isDisplayed)
        #expect(state.objective(7).isCompleted)
        #expect(state.objective(7).isFailed)
    }
}
