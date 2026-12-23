// QSTS chunk writing, with two nested counts per entry. No cell: a quest is a base
// record, so the cell is always absent.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyQuestsInterface
import OpenSkyWorldState

nonisolated enum OpenSkySaveQuestsWriter {
    /// One quest's runtime state paired with the snapshot entry it came from.
    private struct SavedQuest {
        let key: ReferenceKey
        let state: QuestRuntimeState
    }

    /// The `QSTS` chunk: every snapshot entry carrying a quest component, in
    /// the snapshot's `ReferenceKey` order. A session that touched no quest
    /// writes no chunk.
    static func writeQuestStates(
        _ entries: [WorldStateSnapshotEntry],
        into writer: inout BinaryWriter
    ) {
        let saved = entries.compactMap { entry -> SavedQuest? in
            guard let state = entry.delta.component(QuestRuntimeState.self) else { return nil }
            return SavedQuest(key: entry.key, state: state)
        }
        guard !saved.isEmpty else { return }
        writer.writeChunk(tag: OpenSkySaveFormat.ChunkTag.questStates) { payload in
            payload.writeUInt32(UInt32(clamping: saved.count))
            for each in saved {
                payload.writeKey(each.key)
                writeQuestState(each.state, into: &payload)
            }
        }
    }

    /// Flag byte, then the reached stages, then the objectives. Both lists
    /// arrive sorted by the component's own invariant, so nothing is sorted
    /// here and the bytes stay a pure function of the state.
    private static func writeQuestState(
        _ state: QuestRuntimeState,
        into writer: inout BinaryWriter
    ) {
        var flags: UInt8 = 0
        if state.isRunning {
            flags |= OpenSkySaveFormat.QuestFlag.running
        }
        if state.isCompleted {
            flags |= OpenSkySaveFormat.QuestFlag.completed
        }
        if state.isFailed {
            flags |= OpenSkySaveFormat.QuestFlag.failed
        }
        if state.start.hasRun {
            flags |= OpenSkySaveFormat.QuestFlag.hasRun
        }
        if state.start.hasRequest {
            flags |= OpenSkySaveFormat.QuestFlag.startRequest
        }
        writer.writeUInt8(flags)
        writer.writeUInt32(UInt32(clamping: state.stagesReached.count))
        for stage in state.stagesReached {
            writer.writeUInt16(stage)
        }
        writer.writeUInt32(UInt32(clamping: state.objectives.count))
        for objective in state.objectives {
            writer.writeUInt16(objective.index)
            writer.writeUInt8(objectiveFlags(objective))
        }
        if state.start.hasRequest {
            writeStartRequest(state.start, into: &writer)
        }
        let copies = state.instanceGlobals.sorted { $0.key.rawValue < $1.key.rawValue }
        writer.writeUInt32(UInt32(clamping: copies.count))
        for (global, value) in copies {
            writer.writeUInt32(global.rawValue)
            writer.writeFloat32(value)
        }
        let stored = state.storedAliasObjects.sorted { $0.key < $1.key }
        writer.writeUInt32(UInt32(clamping: stored.count))
        for (alias, base) in stored {
            writer.writeUInt32(alias)
            writer.writeUInt32(base.rawValue)
        }
        writer.writeUInt32(state.run)
    }

    private static func writeStartRequest(
        _ start: QuestStartState, into writer: inout BinaryWriter
    ) {
        writer.writeUInt8(start.phase.rawValue)
        writer.writeUInt32(start.order)
        writer.writeUInt32(UInt32(clamping: start.stages.count))
        for index in start.stages {
            writer.writeUInt16(index)
        }
        // The objective list of older builds. No objective waits for a start any more.
        writer.writeUInt32(0)
    }

    /// The `QALS` chunk: every non-empty alias table, in key order. An empty table is
    /// skipped, because the decoder restores it for any quest the chunk does not name.
    static func writeQuestAliases(
        _ entries: [WorldStateSnapshotEntry],
        into writer: inout BinaryWriter
    ) {
        let saved = entries.compactMap { entry -> (key: ReferenceKey, state: QuestAliasState)? in
            guard
                let state = entry.delta.component(QuestAliasState.self),
                !state.fills.isEmpty
            else {
                return nil
            }
            return (key: entry.key, state: state)
        }
        guard !saved.isEmpty else { return }
        writer.writeChunk(tag: OpenSkySaveFormat.ChunkTag.questAliases) { payload in
            payload.writeUInt32(UInt32(clamping: saved.count))
            for each in saved {
                payload.writeKey(each.key)
                payload.writeUInt32(UInt32(clamping: each.state.fills.count))
                // The fills arrive sorted by alias ID from the component's own
                // invariant, so nothing is sorted here and the bytes stay a
                // pure function of the state.
                for fill in each.state.fills {
                    payload.writeUInt32(fill.aliasID)
                    payload.writeKey(fill.reference)
                }
            }
        }
    }

    /// `QLOC`: location targets are a sibling chunk because QALS entries are
    /// not individually length-delimited and cannot be extended compatibly.
    static func writeQuestLocationAliases(
        _ entries: [WorldStateSnapshotEntry],
        into writer: inout BinaryWriter
    ) {
        let saved = entries.compactMap { entry -> (ReferenceKey, [QuestLocationAliasFill])? in
            guard
                let state = entry.delta.component(QuestAliasState.self),
                !state.locationFills.isEmpty
            else { return nil }
            return (entry.key, state.locationFills)
        }
        guard !saved.isEmpty else { return }
        writer.writeChunk(tag: OpenSkySaveFormat.ChunkTag.questLocationAliases) { payload in
            payload.writeUInt32(UInt32(clamping: saved.count))
            for (key, fills) in saved {
                payload.writeKey(key)
                payload.writeUInt32(UInt32(clamping: fills.count))
                for fill in fills {
                    payload.writeUInt32(fill.aliasID)
                    payload.writeKey(.plugin(
                        name: fill.location.plugin,
                        objectID: fill.location.objectID
                    ))
                }
            }
        }
    }

    private static func objectiveFlags(_ objective: QuestObjectiveState) -> UInt8 {
        var flags: UInt8 = 0
        if objective.isDisplayed {
            flags |= OpenSkySaveFormat.QuestObjectiveFlag.displayed
        }
        if objective.isCompleted {
            flags |= OpenSkySaveFormat.QuestObjectiveFlag.completed
        }
        if objective.isFailed {
            flags |= OpenSkySaveFormat.QuestObjectiveFlag.failed
        }
        return flags
    }
}
