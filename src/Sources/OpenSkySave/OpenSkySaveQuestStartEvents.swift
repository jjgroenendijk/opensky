// QSEV chunk: the story event of each quest whose start-up has not run yet, laid onto the
// QSTS states. Layout: docs/opensky/formats/save-world-chunks.md.

import Foundation
import OpenSkyConditions
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyQuestsInterface
import OpenSkyWorldState

nonisolated enum OpenSkySaveQuestStartEventsWriter {
    static func writeQuestStartEvents(
        _ entries: [WorldStateSnapshotEntry], into writer: inout BinaryWriter
    ) {
        let saved = entries.compactMap { entry in
            entry.delta.component(QuestRuntimeState.self)?.start.event.map { (entry.key, $0) }
        }
        guard !saved.isEmpty else { return }
        writer.writeChunk(tag: OpenSkySaveFormat.ChunkTag.questStartEvents) { payload in
            payload.writeUInt32(UInt32(clamping: saved.count))
            for (key, event) in saved {
                payload.writeKey(key)
                write(event, into: &payload)
            }
        }
    }

    private static func write(_ event: StoryEventData, into writer: inout BinaryWriter) {
        writer.writeUInt32(event.event.rawValue)
        let places = [event.location1, event.location2].map { $0.map(ReferenceKey.init(resolved:)) }
        for key in [event.actor1, event.actor2] + places {
            writer.writeUInt8(key == nil ? 0 : 1)
            if let key {
                writer.writeKey(key)
            }
        }
        for form in [event.createdObject, event.form, event.keyword, event.quest] {
            writer.writeUInt32(form?.rawValue ?? 0)
        }
        writer.writeFloat32(event.value1)
        writer.writeFloat32(event.value2)
    }
}

nonisolated extension OpenSkySaveQuestDecoder {
    static func decodeQuestStartEvents(_ payload: Data) throws -> [ReferenceKey: StoryEventData] {
        var reader = SaveReader(payload)
        let count = try reader.uint32("QSEV entry count")
        try SaveCountCheck.validate(
            count: count, minimumElementSize: OpenSkySaveFormat.minimumQuestStartEventSize,
            remaining: reader.bytesRemaining, chunk: OpenSkySaveFormat.ChunkTag.questStartEvents
        )
        var events: [ReferenceKey: StoryEventData] = [:]
        for _ in 0 ..< count {
            let key = try OpenSkySaveEntryDecoder.decodeKey(&reader)
            events[key] = try decodeEvent(&reader)
        }
        return events
    }

    /// An event for a quest that `QSTS` does not name is dropped.
    static func applying(
        _ events: [ReferenceKey: StoryEventData], to quests: [SaveQuestEntry]
    ) -> [SaveQuestEntry] {
        guard !events.isEmpty else { return quests }
        return quests.map { entry in
            guard let event = events[entry.key] else { return entry }
            var start = entry.state.start
            start.event = event
            return SaveQuestEntry(key: entry.key, state: entry.state.restoringStart(start))
        }
    }

    private static func decodeEvent(_ reader: inout SaveReader) throws -> StoryEventData {
        var event = try StoryEventData(event: FourCC(rawValue: reader.uint32("QSEV code")))
        event.actor1 = try member(&reader)
        event.actor2 = try member(&reader)
        event.location1 = try location(&reader)
        event.location2 = try location(&reader)
        event.createdObject = try form(&reader)
        event.form = try form(&reader)
        event.keyword = try form(&reader)
        event.quest = try form(&reader)
        event.value1 = try reader.float32("QSEV value 1")
        event.value2 = try reader.float32("QSEV value 2")
        return event
    }

    private static func member(_ reader: inout SaveReader) throws -> ReferenceKey? {
        guard try reader.bool("QSEV member flag") else { return nil }
        return try OpenSkySaveEntryDecoder.decodeKey(&reader)
    }

    private static func location(_ reader: inout SaveReader) throws -> ResolvedFormID? {
        guard case let .plugin(plugin, objectID)? = try member(&reader) else { return nil }
        return ResolvedFormID(plugin: plugin, objectID: objectID)
    }

    private static func form(_ reader: inout SaveReader) throws -> FormID? {
        let raw = try reader.uint32("QSEV form")
        return raw == 0 ? nil : FormID(raw)
    }
}
