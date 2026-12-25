// QSTS, QALS and location-alias chunks: quest state and alias fills, merged into
// the `RDLT` deltas by `ReferenceKey`.

import Foundation
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyQuestsInterface
import OpenSkyWorldState

/// One quest's saved state, before it is merged back into its delta.
nonisolated struct SaveQuestEntry: Equatable, Sendable {
    let key: ReferenceKey
    let state: QuestRuntimeState
}

/// One quest's saved alias table, before the merge.
nonisolated struct SaveQuestAliasEntry: Equatable, Sendable {
    let key: ReferenceKey
    let state: QuestAliasState
}

nonisolated struct SaveQuestLocationAliasEntry: Equatable, Sendable {
    let key: ReferenceKey
    let fills: [QuestLocationAliasFill]
}

nonisolated enum OpenSkySaveQuestDecoder: Sendable {
    static func decodeQuestStates(_ payload: Data) throws -> [SaveQuestEntry] {
        var reader = SaveReader(payload)
        let count = try reader.uint32("QSTS entry count")
        try SaveCountCheck.validate(
            count: count,
            minimumElementSize: OpenSkySaveFormat.minimumQuestEntrySize,
            remaining: reader.bytesRemaining,
            chunk: OpenSkySaveFormat.ChunkTag.questStates
        )
        var entries: [SaveQuestEntry] = []
        entries.reserveCapacity(Int(count))
        for _ in 0 ..< count {
            try entries.append(decodeEntry(&reader))
        }
        return entries
    }

    /// `QALS`: the filled alias tables.
    static func decodeQuestAliases(_ payload: Data) throws -> [SaveQuestAliasEntry] {
        var reader = SaveReader(payload)
        let count = try reader.uint32("QALS entry count")
        try SaveCountCheck.validate(
            count: count,
            minimumElementSize: OpenSkySaveFormat.minimumQuestAliasEntrySize,
            remaining: reader.bytesRemaining,
            chunk: OpenSkySaveFormat.ChunkTag.questAliases
        )
        var entries: [SaveQuestAliasEntry] = []
        entries.reserveCapacity(Int(count))
        for _ in 0 ..< count {
            try entries.append(decodeAliasEntry(&reader))
        }
        return entries
    }

    static func decodeQuestLocationAliases(
        _ payload: Data
    ) throws -> [SaveQuestLocationAliasEntry] {
        var reader = SaveReader(payload)
        let count = try reader.uint32("QLOC entry count")
        try SaveCountCheck.validate(
            count: count,
            minimumElementSize: OpenSkySaveFormat.minimumQuestAliasEntrySize,
            remaining: reader.bytesRemaining,
            chunk: OpenSkySaveFormat.ChunkTag.questLocationAliases
        )
        var entries: [SaveQuestLocationAliasEntry] = []
        entries.reserveCapacity(Int(count))
        for _ in 0 ..< count {
            let key = try OpenSkySaveEntryDecoder.decodeKey(&reader)
            let fillCount = try reader.uint32("QLOC fill count")
            try SaveCountCheck.validate(
                count: fillCount,
                minimumElementSize: OpenSkySaveFormat.minimumQuestAliasFillSize,
                remaining: reader.bytesRemaining,
                chunk: OpenSkySaveFormat.ChunkTag.questLocationAliases
            )
            var fills: [QuestLocationAliasFill] = []
            fills.reserveCapacity(Int(fillCount))
            for _ in 0 ..< fillCount {
                let aliasID = try reader.uint32("QLOC alias ID")
                let target = try OpenSkySaveEntryDecoder.decodeKey(&reader)
                guard case let .plugin(name, objectID) = target else {
                    throw OpenSkySaveError.invalidValue(context: "QLOC location key")
                }
                fills.append(QuestLocationAliasFill(
                    aliasID: aliasID,
                    location: ResolvedFormID(plugin: name, objectID: objectID)
                ))
            }
            entries.append(SaveQuestLocationAliasEntry(key: key, fills: fills))
        }
        return entries
    }

    static func mergeLocationAliases(
        _ aliases: [SaveQuestLocationAliasEntry],
        into entries: [WorldStateSnapshotEntry]
    ) -> [WorldStateSnapshotEntry] {
        guard !aliases.isEmpty else { return entries }
        var deltasByKey = OpenSkySaveDeltaMerge.index(entries)
        for entry in aliases {
            var delta = deltasByKey[entry.key] ?? ReferenceStateDelta()
            let existing = delta.component(QuestAliasState.self) ?? .empty
            delta.set(QuestAliasState(fills: existing.fills, locationFills: entry.fills).erased)
            deltasByKey[entry.key] = delta
        }
        return OpenSkySaveDeltaMerge.sorted(deltasByKey)
    }

    // MARK: - Private

    /// Duplicate or unsorted alias IDs are collapsed and sorted by
    /// `QuestAliasState.init` rather than rejected here, for the same reason
    /// the stage list is: the invariant belongs to the type.
    private static func decodeAliasEntry(
        _ reader: inout SaveReader
    ) throws -> SaveQuestAliasEntry {
        let key = try OpenSkySaveEntryDecoder.decodeKey(&reader)
        let count = try reader.uint32("QALS fill count")
        try SaveCountCheck.validate(
            count: count,
            minimumElementSize: OpenSkySaveFormat.minimumQuestAliasFillSize,
            remaining: reader.bytesRemaining,
            chunk: OpenSkySaveFormat.ChunkTag.questAliases
        )
        var fills: [QuestAliasFill] = []
        fills.reserveCapacity(Int(count))
        for _ in 0 ..< count {
            let aliasID = try reader.uint32("QALS alias ID")
            let reference = try OpenSkySaveEntryDecoder.decodeKey(&reader)
            fills.append(QuestAliasFill(aliasID: aliasID, reference: reference))
        }
        return SaveQuestAliasEntry(key: key, state: QuestAliasState(fills: fills))
    }

    private static func decodeEntry(_ reader: inout SaveReader) throws -> SaveQuestEntry {
        let key = try OpenSkySaveEntryDecoder.decodeKey(&reader)
        let flags = try reader.uint8("QSTS quest flags")
        let stages = try decodeStages(&reader)
        let objectives = try decodeObjectives(&reader)
        var start = QuestStartState(hasRun: flags & OpenSkySaveFormat.QuestFlag.hasRun != 0)
        if flags & OpenSkySaveFormat.QuestFlag.startRequest != 0 {
            start.phase = try QuestStartPhase(rawValue: reader.uint8("QSTS start phase")) ?? .idle
            start.order = try reader.uint32("QSTS start order")
            start.stages = try decodeStartList(&reader)
            _ = try decodeStartList(&reader)
        }
        return try SaveQuestEntry(
            key: key,
            state: QuestRuntimeState(
                isRunning: flags & OpenSkySaveFormat.QuestFlag.running != 0,
                isCompleted: flags & OpenSkySaveFormat.QuestFlag.completed != 0,
                stagesReached: stages,
                objectives: objectives,
                isFailed: flags & OpenSkySaveFormat.QuestFlag.failed != 0
            ).restoringStart(start).copyingGlobals(decodeInstanceGlobals(&reader))
                .storingAliasObjects(decodeStoredAliasObjects(&reader))
                .inRun(reader.uint32("QSTS run"))
        )
    }

    /// The base objects the quest's "stores text" aliases stored: an alias ID and a FormID each.
    private static func decodeStoredAliasObjects(
        _ reader: inout SaveReader
    ) throws -> [UInt32: FormID] {
        let count = try reader.uint32("QSTS stored object count")
        try SaveCountCheck.validate(
            count: count,
            minimumElementSize: OpenSkySaveFormat.questStoredObjectSize,
            remaining: reader.bytesRemaining,
            chunk: OpenSkySaveFormat.ChunkTag.questStates
        )
        var objects: [UInt32: FormID] = [:]
        for _ in 0 ..< count {
            let alias = try reader.uint32("QSTS stored object alias")
            objects[alias] = try FormID(reader.uint32("QSTS stored object"))
        }
        return objects
    }

    /// The quest's own copies of its text globals: a FormID and a float each.
    private static func decodeInstanceGlobals(
        _ reader: inout SaveReader
    ) throws -> [FormID: Float] {
        let count = try reader.uint32("QSTS global copy count")
        try SaveCountCheck.validate(
            count: count,
            minimumElementSize: OpenSkySaveFormat.questGlobalCopySize,
            remaining: reader.bytesRemaining,
            chunk: OpenSkySaveFormat.ChunkTag.questStates
        )
        var copies: [FormID: Float] = [:]
        for _ in 0 ..< count {
            let global = try FormID(reader.uint32("QSTS global copy"))
            copies[global] = try reader.float32("QSTS global copy value")
        }
        return copies
    }

    private static func decodeStartList(_ reader: inout SaveReader) throws -> [UInt16] {
        let count = try reader.uint32("QSTS start list count")
        try SaveCountCheck.validate(
            count: count,
            minimumElementSize: OpenSkySaveFormat.questStageSize,
            remaining: reader.bytesRemaining,
            chunk: OpenSkySaveFormat.ChunkTag.questStates
        )
        var list: [UInt16] = []
        for _ in 0 ..< count {
            try list.append(reader.uint16("QSTS start list index"))
        }
        return list
    }

    /// Duplicate or unsorted stage indices are collapsed and sorted by
    /// `QuestRuntimeState.init` rather than rejected here: the invariant belongs
    /// to the type, and one repeated index is not a reason to fail a whole save.
    private static func decodeStages(_ reader: inout SaveReader) throws -> [UInt16] {
        let count = try reader.uint32("QSTS stage count")
        try SaveCountCheck.validate(
            count: count,
            minimumElementSize: OpenSkySaveFormat.questStageSize,
            remaining: reader.bytesRemaining,
            chunk: OpenSkySaveFormat.ChunkTag.questStates
        )
        var stages: [UInt16] = []
        stages.reserveCapacity(Int(count))
        for _ in 0 ..< count {
            try stages.append(reader.uint16("QSTS stage index"))
        }
        return stages
    }

    /// Unknown bits in an objective's flag byte are ignored rather than
    /// rejected, which is the same tolerance an unknown chunk gets: a newer
    /// build may add a fourth objective flag, and losing it is better than
    /// refusing the file.
    private static func decodeObjectives(
        _ reader: inout SaveReader
    ) throws -> [QuestObjectiveState] {
        let count = try reader.uint32("QSTS objective count")
        try SaveCountCheck.validate(
            count: count,
            minimumElementSize: OpenSkySaveFormat.questObjectiveSize,
            remaining: reader.bytesRemaining,
            chunk: OpenSkySaveFormat.ChunkTag.questStates
        )
        var objectives: [QuestObjectiveState] = []
        objectives.reserveCapacity(Int(count))
        for _ in 0 ..< count {
            try objectives.append(decodeObjective(&reader))
        }
        return objectives
    }

    static func decodeObjective(_ reader: inout SaveReader) throws -> QuestObjectiveState {
        let index = try reader.uint16("quest objective index")
        let flags = try reader.uint8("quest objective flags")
        return QuestObjectiveState(
            index: index,
            isDisplayed: flags & OpenSkySaveFormat.QuestObjectiveFlag.displayed != 0,
            isCompleted: flags & OpenSkySaveFormat.QuestObjectiveFlag.completed != 0,
            isFailed: flags & OpenSkySaveFormat.QuestObjectiveFlag.failed != 0
        )
    }
}

nonisolated extension SaveQuestEntry: SaveDeltaComponentEntry {
    var deltaCell: CellSceneLocation? {
        nil
    }

    var deltaComponent: WorldStateComponentValue? {
        state.erased
    }
}

nonisolated extension SaveQuestAliasEntry: SaveDeltaComponentEntry {
    var deltaCell: CellSceneLocation? {
        nil
    }

    var deltaComponent: WorldStateComponentValue? {
        state.erased
    }
}
