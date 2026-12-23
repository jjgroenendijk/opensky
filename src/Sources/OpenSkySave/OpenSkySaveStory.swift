// SCNS, SCNP, SMQS, SMNS, and DLBS chunks: playing scenes, the story manager's per-quest
// start record, and the exclusive dialogue branch a speaker is in. Each merges
// into the `RDLT` deltas by key. Layout: docs/opensky/formats/save-world-chunks.md.

import Foundation
import OpenSkyDialogueInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyQuestsInterface
public import OpenSkyWorldState

/// One saved component of a story chunk, before it is merged back into the delta.
nonisolated struct SaveStoryEntry<State: WorldStateComponent>: Equatable, Sendable {
    let key: ReferenceKey
    let cell: CellSceneLocation?
    let state: State
}

nonisolated extension SaveStoryEntry: SaveDeltaComponentEntry {
    var deltaCell: CellSceneLocation? {
        cell
    }

    var deltaComponent: WorldStateComponentValue? {
        state.erased
    }
}

nonisolated enum OpenSkySaveStoryWriter {
    /// Every playing scene. No scene writes no chunk.
    static func writeScenes(
        _ entries: [WorldStateSnapshotEntry],
        into writer: inout BinaryWriter
    ) {
        writeStory(
            (SceneRuntimeState.self, OpenSkySaveFormat.ChunkTag.scenes),
            entries,
            &writer
        ) { state, payload in
            payload.writeUInt32(state.phase)
            payload.writeUInt8(state.phaseEntered ? 1 : 0)
            payload.writeUInt32(UInt32(clamping: state.running.count))
            for progress in state.running {
                payload.writeUInt32(progress.action)
                payload.writeUInt64(progress.startedAt.bitPattern)
                payload.writeUInt8(progress.duration == nil ? 0 : 1)
                payload.writeFloat32(progress.duration ?? 0)
            }
            payload.writeUInt32(UInt32(clamping: state.completed.count))
            for action in state.completed {
                payload.writeUInt32(action)
            }
        }
    }

    /// The pause time of every paused scene.
    static func writeScenePauses(
        _ entries: [WorldStateSnapshotEntry],
        into writer: inout BinaryWriter
    ) {
        let paused = entries.filter { $0.delta.component(SceneRuntimeState.self)?.pausedAt != nil }
        writeStory(
            (SceneRuntimeState.self, OpenSkySaveFormat.ChunkTag.scenePauses),
            paused, &writer
        ) { state, payload in
            payload.writeUInt64((state.pausedAt ?? 0).bitPattern)
        }
    }

    /// The start times of each quest by node (`SMNS`), and those an older save gave without
    /// a node (`SMQS`).
    static func writeStoryManagerQuests(
        _ entries: [WorldStateSnapshotEntry],
        into writer: inout BinaryWriter
    ) {
        let unnamed = entries.filter {
            $0.delta.component(StoryManagerQuestState.self)?.unnamedStart != nil
        }
        writeStory(
            (StoryManagerQuestState.self, OpenSkySaveFormat.ChunkTag.storyManagerQuests),
            unnamed, &writer
        ) { state, payload in
            payload.writeUInt64((state.unnamedStart ?? 0).bitPattern)
            payload.writeUInt32(1)
        }
        writeStory(
            (StoryManagerQuestState.self, OpenSkySaveFormat.ChunkTag.storyManagerNodes),
            entries.filter {
                $0.delta.component(StoryManagerQuestState.self)?.starts.isEmpty == false
            },
            &writer
        ) { state, payload in
            let starts = state.starts
                .map { (key: ReferenceKey(resolved: $0.key), seconds: $0.value) }
                .sorted { $0.key < $1.key }
            payload.writeUInt32(UInt32(clamping: starts.count))
            for start in starts {
                payload.writeKey(start.key)
                payload.writeUInt64(start.seconds.bitPattern)
            }
        }
    }

    /// Every speaker in an exclusive branch.
    static func writeDialogueBranches(
        _ entries: [WorldStateSnapshotEntry],
        into writer: inout BinaryWriter
    ) {
        writeStory(
            (DialogueBranchState.self, OpenSkySaveFormat.ChunkTag.dialogueBranches),
            entries, &writer
        ) { state, payload in
            payload.writeUInt32(state.exclusiveBranch.rawValue)
        }
    }

    static func writeStory<State: WorldStateComponent>(
        _ chunk: (type: State.Type, tag: String),
        _ entries: [WorldStateSnapshotEntry],
        _ writer: inout BinaryWriter,
        body: (State, inout BinaryWriter) -> Void
    ) {
        let tag = chunk.tag
        let saved = entries
            .compactMap { entry in entry.delta.component(State.self).map { (entry, $0) } }
        guard !saved.isEmpty else { return }
        writer.writeChunk(tag: tag) { payload in
            payload.writeUInt32(UInt32(clamping: saved.count))
            for (entry, state) in saved {
                payload.writeKey(entry.key)
                payload.writeCell(entry.delta.cell)
                body(state, &payload)
            }
        }
    }
}

nonisolated enum OpenSkySaveStoryDecoder: Sendable {
    static func decodeScenes(_ payload: Data) throws -> [SaveStoryEntry<SceneRuntimeState>] {
        try decode(
            payload, tag: OpenSkySaveFormat.ChunkTag.scenes,
            minimumSize: OpenSkySaveFormat.minimumSceneEntrySize
        ) { reader in
            let phase = try reader.uint32("SCNS phase")
            let entered = try reader.bool("SCNS phase entered")
            let runningCount = try reader.uint32("SCNS running count")
            try SaveCountCheck.validate(
                count: runningCount, minimumElementSize: OpenSkySaveFormat.sceneActionRecordSize,
                remaining: reader.bytesRemaining, chunk: OpenSkySaveFormat.ChunkTag.scenes
            )
            var running: [SceneActionProgress] = []
            for _ in 0 ..< runningCount {
                let action = try reader.uint32("SCNS action")
                let startedAt = try Double(bitPattern: reader.uint64("SCNS started at"))
                let timed = try reader.bool("SCNS timed")
                let duration = try reader.float32("SCNS duration")
                guard startedAt.isFinite else {
                    throw OpenSkySaveError.invalidValue(context: "SCNS start time is not finite")
                }
                running.append(SceneActionProgress(
                    action: action, startedAt: startedAt, duration: timed ? duration : nil
                ))
            }
            let completedCount = try reader.uint32("SCNS completed count")
            try SaveCountCheck.validate(
                count: completedCount, minimumElementSize: 4,
                remaining: reader.bytesRemaining, chunk: OpenSkySaveFormat.ChunkTag.scenes
            )
            let completed = try (0 ..< completedCount)
                .map { _ in try reader.uint32("SCNS completed") }
            return SceneRuntimeState(
                phase: phase, phaseEntered: entered, running: running, completed: completed
            )
        }
    }

    static func decodeScenePauses(
        _ payload: Data
    ) throws -> [SaveStoryEntry<SceneRuntimeState>] {
        try decode(
            payload, tag: OpenSkySaveFormat.ChunkTag.scenePauses,
            minimumSize: OpenSkySaveFormat.scenePauseEntrySize
        ) { reader in
            let seconds = try Double(bitPattern: reader.uint64("SCNP paused at"))
            guard seconds.isFinite else {
                throw OpenSkySaveError.invalidValue(context: "SCNP pause time is not finite")
            }
            return SceneRuntimeState(pausedAt: seconds)
        }
    }

    /// Lays each `SCNP` pause time onto its `SCNS` scene. A pause with no scene is dropped.
    static func applying(
        _ pauses: [SaveStoryEntry<SceneRuntimeState>],
        to scenes: [SaveStoryEntry<SceneRuntimeState>]
    ) -> [SaveStoryEntry<SceneRuntimeState>] {
        guard !pauses.isEmpty else { return scenes }
        let times = Dictionary(pauses.map { ($0.key, $0.state.pausedAt) }) { _, last in last }
        return scenes.map { entry in
            var state = entry.state
            state.pausedAt = times[entry.key].flatMap(\.self)
            return SaveStoryEntry(key: entry.key, cell: entry.cell, state: state)
        }
    }

    static func decodeStoryManagerQuests(
        _ payload: Data
    ) throws -> [SaveStoryEntry<StoryManagerQuestState>] {
        try decode(
            payload, tag: OpenSkySaveFormat.ChunkTag.storyManagerQuests,
            minimumSize: OpenSkySaveFormat.minimumStoryManagerQuestEntrySize
        ) { reader in
            let seconds = try startTime(&reader)
            _ = try reader.uint32("SMQS start count")
            return StoryManagerQuestState(starts: [:], unnamedStart: seconds)
        }
    }

    /// The `SMNS` starts, joined with the `SMQS` ones of `older`.
    static func decodeStoryManagerNodes(
        _ payload: Data, joining older: [SaveStoryEntry<StoryManagerQuestState>]
    ) throws -> [SaveStoryEntry<StoryManagerQuestState>] {
        let named = try decode(
            payload, tag: OpenSkySaveFormat.ChunkTag.storyManagerNodes,
            minimumSize: OpenSkySaveFormat.minimumStoryManagerNodeEntrySize
        ) { reader in
            let count = try reader.uint32("SMNS node count")
            try SaveCountCheck.validate(
                count: count, minimumElementSize: OpenSkySaveFormat.minimumStoryNodeStartSize,
                remaining: reader.bytesRemaining,
                chunk: OpenSkySaveFormat.ChunkTag.storyManagerNodes
            )
            var starts: [ResolvedFormID: Double] = [:]
            for _ in 0 ..< count {
                guard
                    case let .plugin(plugin, objectID) = try OpenSkySaveEntryDecoder
                        .decodeKey(&reader)
                else { throw OpenSkySaveError.invalidValue(context: "SMNS node is no record") }
                let node = ResolvedFormID(plugin: plugin, objectID: objectID)
                starts[node] = try startTime(&reader)
            }
            return StoryManagerQuestState(starts: starts)
        }
        var unnamed: [ReferenceKey: Double] = [:]
        for entry in older {
            unnamed[entry.key] = entry.state.unnamedStart
        }
        let keys = Set(named.map(\.key))
        return older.filter { !keys.contains($0.key) } + named.map { entry in
            SaveStoryEntry(key: entry.key, cell: entry.cell, state: StoryManagerQuestState(
                starts: entry.state.starts, unnamedStart: unnamed[entry.key]
            ))
        }
    }

    private static func startTime(_ reader: inout SaveReader) throws -> Double {
        let seconds = try Double(bitPattern: reader.uint64("story start time"))
        guard seconds.isFinite else {
            throw OpenSkySaveError.invalidValue(context: "a story start time is not finite")
        }
        return seconds
    }

    static func decodeDialogueBranches(
        _ payload: Data
    ) throws -> [SaveStoryEntry<DialogueBranchState>] {
        try decode(
            payload, tag: OpenSkySaveFormat.ChunkTag.dialogueBranches,
            minimumSize: OpenSkySaveFormat.minimumDialogueBranchEntrySize
        ) { reader in
            try DialogueBranchState(exclusiveBranch: FormID(reader.uint32("DLBS branch")))
        }
    }

    static func decode<State: WorldStateComponent>(
        _ payload: Data,
        tag: String,
        minimumSize: Int,
        state: (inout SaveReader) throws -> State
    ) throws -> [SaveStoryEntry<State>] {
        var reader = SaveReader(payload)
        let count = try reader.uint32("\(tag) entry count")
        try SaveCountCheck.validate(
            count: count, minimumElementSize: minimumSize,
            remaining: reader.bytesRemaining, chunk: tag
        )
        var entries: [SaveStoryEntry<State>] = []
        entries.reserveCapacity(Int(count))
        for _ in 0 ..< count {
            let key = try OpenSkySaveEntryDecoder.decodeKey(&reader)
            let cell = try OpenSkySaveEntryDecoder.decodeCell(&reader)
            try entries.append(SaveStoryEntry(key: key, cell: cell, state: state(&reader)))
        }
        return entries
    }
}

nonisolated extension OpenSkySaveDecoder {
    /// The story chunks. Any other tag is unknown and skipped by its declared length.
    static func applyStory(tag: String, payload: Data, to body: inout Body) throws {
        switch tag {
        case OpenSkySaveFormat.ChunkTag.scenes:
            body.side.scenes = try OpenSkySaveStoryDecoder.decodeScenes(payload)
        case OpenSkySaveFormat.ChunkTag.scenePauses:
            body.side.scenePauses = try OpenSkySaveStoryDecoder.decodeScenePauses(payload)
        case OpenSkySaveFormat.ChunkTag.storyManagerNodes:
            body.side.storyManagerQuests = try OpenSkySaveStoryDecoder.decodeStoryManagerNodes(
                payload, joining: body.side.storyManagerQuests
            )
        case OpenSkySaveFormat.ChunkTag.storyManagerQuests:
            body.side.storyManagerQuests = try OpenSkySaveStoryDecoder
                .decodeStoryManagerQuests(payload)
        case OpenSkySaveFormat.ChunkTag.dialogueBranches:
            body.side.dialogueBranches = try OpenSkySaveStoryDecoder.decodeDialogueBranches(payload)
        case OpenSkySaveFormat.ChunkTag.helpMessages:
            body.side.helpMessages = try OpenSkySaveStoryDecoder.decodeHelpMessages(payload)
        case OpenSkySaveFormat.ChunkTag.playerRules:
            body.side.playerRules = try OpenSkySaveStoryDecoder.decodePlayerRules(payload)
        case OpenSkySaveFormat.ChunkTag.scriptedStates:
            body.side.scriptedStates = try OpenSkySaveStoryDecoder.decodeScriptedStates(payload)
        case OpenSkySaveFormat.ChunkTag.playerPlace:
            body.playerPlace = try decodePlayerPlace(payload)
        case OpenSkySaveFormat.ChunkTag.temperedItems:
            body.side.temperedItems = try OpenSkySaveTemperedItems.decode(payload)
        case OpenSkySaveFormat.ChunkTag.itemCopies:
            body.side.itemCopies = try OpenSkySaveItemCopies.decode(payload)
        default:
            if
                try !applySceneStages(tag: tag, payload: payload, to: &body),
                try !applyPlayerItems(tag: tag, payload: payload, to: &body),
                try !applyIdentityAndMap(tag: tag, payload: payload, to: &body),
                try !applyPlacement(tag: tag, payload: payload, to: &body),
                try !applyRunningState(tag: tag, payload: payload, to: &body)
            {
                try applyJournal(tag: tag, payload: payload, to: &body)
            }
        }
    }
}
