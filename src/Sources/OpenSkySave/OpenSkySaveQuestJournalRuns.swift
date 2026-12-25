// QJRN chunk: the journal's list of objectives over every run, and the text data of the
// older runs. Layout: docs/opensky/formats/save-script-chunks.md.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyQuestsInterface
import OpenSkyWorldState

nonisolated enum OpenSkySaveQuestJournalRuns {
    private static let tag = OpenSkySaveFormat.ChunkTag.questJournalRuns

    static func write(_ entries: [WorldStateSnapshotEntry], into writer: inout BinaryWriter) {
        OpenSkySaveStoryWriter.writeStory(
            (QuestJournalLedger.self, tag), entries, &writer
        ) { ledger, payload in
            payload.writeUInt32(UInt32(clamping: ledger.entries.count))
            for entry in ledger.entries {
                payload.writeKey(entry.quest)
                payload.writeUInt32(entry.run)
                payload.writeUInt16(entry.objective.index)
                payload.writeUInt8(OpenSkySaveQuestsWriter.objectiveFlags(entry.objective))
            }
            payload.writeUInt32(UInt32(clamping: ledger.olderRuns.count))
            for run in ledger.olderRuns {
                write(run, into: &payload)
            }
        }
    }

    private static func write(_ run: QuestJournalRun, into writer: inout BinaryWriter) {
        writer.writeKey(run.quest)
        writer.writeUInt32(run.number)
        writer.writeUInt16(run.log?.stage ?? 0)
        let items = run.log?.items ?? []
        writer.writeUInt32(UInt32(clamping: items.count))
        for item in items {
            writer.writeUInt16(item)
        }
        let globals = run.globals.sorted { $0.key.rawValue < $1.key.rawValue }
        writer.writeUInt32(UInt32(clamping: globals.count))
        for (global, value) in globals {
            writer.writeUInt32(global.rawValue)
            writer.writeFloat32(value)
        }
        let objects = run.objects.sorted { $0.key < $1.key }
        writer.writeUInt32(UInt32(clamping: objects.count))
        for (alias, base) in objects {
            writer.writeUInt32(alias)
            writer.writeUInt32(base.rawValue)
        }
    }

    static func decode(_ payload: Data) throws -> [SaveStoryEntry<QuestJournalLedger>] {
        try OpenSkySaveStoryDecoder.decode(
            payload, tag: tag, minimumSize: OpenSkySaveFormat.minimumQuestJournalRunsEntrySize
        ) { reader in
            let entries = try list(
                "QJRN objective count", OpenSkySaveFormat.minimumQuestJournalObjectiveSize, &reader
            ) { reader in
                try QuestJournalLedger.Entry(
                    quest: OpenSkySaveEntryDecoder.decodeKey(&reader),
                    run: reader.uint32("QJRN objective run"),
                    objective: OpenSkySaveQuestDecoder.decodeObjective(&reader)
                )
            }
            let runs = try list(
                "QJRN run count", OpenSkySaveFormat.minimumQuestJournalRunSize, &reader, decodeRun
            )
            return QuestJournalLedger(entries: entries, olderRuns: runs)
        }
    }

    private static func decodeRun(_ reader: inout SaveReader) throws -> QuestJournalRun {
        var run = try QuestJournalRun(
            quest: OpenSkySaveEntryDecoder.decodeKey(&reader), number: reader.uint32("QJRN run")
        )
        let stage = try reader.uint16("QJRN log stage")
        let items = try list(
            "QJRN log item count", OpenSkySaveFormat.questStageSize, &reader
        ) { try $0.uint16("QJRN log item") }
        if !items.isEmpty {
            run.log = QuestJournalLog(stage: stage, items: items)
        }
        let globals = try list(
            "QJRN global count", OpenSkySaveFormat.questGlobalCopySize, &reader
        ) { try (FormID($0.uint32("QJRN global")), $0.float32("QJRN global value")) }
        run.globals = Dictionary(globals) { _, last in last }
        let objects = try list(
            "QJRN object count", OpenSkySaveFormat.questStoredObjectSize, &reader
        ) { try ($0.uint32("QJRN object alias"), FormID($0.uint32("QJRN object"))) }
        run.objects = Dictionary(objects) { _, last in last }
        return run
    }

    private static func list<Element>(
        _ context: String, _ minimumSize: Int, _ reader: inout SaveReader,
        _ element: (inout SaveReader) throws -> Element
    ) throws -> [Element] {
        let count = try reader.uint32(context)
        try SaveCountCheck.validate(
            count: count, minimumElementSize: minimumSize,
            remaining: reader.bytesRemaining, chunk: tag
        )
        var elements: [Element] = []
        for _ in 0 ..< count {
            try elements.append(element(&reader))
        }
        return elements
    }
}
