// SMST chunk: the story events that wait for their walk, and the mark of the start-game
// pass. Layout: docs/opensky/formats/save-script-chunks.md.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyQuestsInterface
import OpenSkyWorldState

nonisolated struct SaveStoryManagerStateEntry: Equatable, Sendable {
    let key: ReferenceKey
    let cell: CellSceneLocation?
    let state: StoryManagerState
}

nonisolated enum OpenSkySaveStoryManagerStateWriter {
    static func write(_ entries: [WorldStateSnapshotEntry], into writer: inout BinaryWriter) {
        for entry in entries {
            guard let state = entry.delta.component(StoryManagerState.self) else { continue }
            writer.writeChunk(tag: OpenSkySaveFormat.ChunkTag.storyManagerState) { payload in
                payload.writeKey(entry.key)
                payload.writeCell(entry.delta.cell)
                payload.writeUInt8(state.isNewGamePassDone ? 1 : 0)
                payload.writeUInt64(state.newestNumber)
                for events in [state.priorityEvents, state.events] {
                    payload.writeUInt32(UInt32(clamping: events.count))
                    for queued in events {
                        payload.writeUInt64(queued.number)
                        OpenSkySaveQuestStartEventsWriter.write(queued.event, into: &payload)
                    }
                }
                state.priorityEvents.forEach { payload.writeUInt32($0.order) }
            }
        }
    }
}

nonisolated enum OpenSkySaveStoryManagerStateDecoder {
    static func decode(_ payload: Data) throws -> SaveStoryManagerStateEntry {
        var reader = SaveReader(payload)
        let key = try OpenSkySaveEntryDecoder.decodeKey(&reader)
        let cell = try OpenSkySaveEntryDecoder.decodeCell(&reader)
        var state = StoryManagerState()
        state.isNewGamePassDone = try reader.bool("SMST pass flag")
        state.newestNumber = try reader.uint64("SMST newest number")
        state.priorityEvents = try decodeEvents(&reader)
        state.events = try decodeEvents(&reader)
        // A save from before the shared line has no places.
        if !reader.isAtEnd {
            for index in state.priorityEvents.indices {
                state.priorityEvents[index].order = try reader.uint32("SMST event place")
            }
        }
        return SaveStoryManagerStateEntry(key: key, cell: cell, state: state)
    }

    private static func decodeEvents(_ reader: inout SaveReader) throws -> [QueuedStoryEvent] {
        let count = try reader.uint32("SMST event count")
        try SaveCountCheck.validate(
            count: count, minimumElementSize: OpenSkySaveFormat.minimumStoryEventSize,
            remaining: reader.bytesRemaining, chunk: OpenSkySaveFormat.ChunkTag.storyManagerState
        )
        return try (0 ..< count).map { _ in
            try QueuedStoryEvent(
                number: reader.uint64("SMST event number"),
                event: OpenSkySaveQuestDecoder.decodeEvent(&reader)
            )
        }
    }
}

nonisolated extension SaveStoryManagerStateEntry: SaveDeltaComponentEntry {
    var deltaCell: CellSceneLocation? {
        cell
    }

    var deltaComponent: WorldStateComponentValue? {
        state.erased
    }
}
