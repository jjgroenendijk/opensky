// PFRG and PQSC chunks: the quest fragments that wait, and the quest of each quest script.
// Layout: docs/opensky/formats/save-script-chunks.md.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyScriptingInterface

nonisolated private enum QuestScriptFlag {
    /// PFRG, a call: it runs a fragment, whose ticket follows.
    static let runsFragment: UInt8 = 1 << 0
    /// PFRG, a call: it waits for a range of tickets, whose bounds follow.
    static let awaitsTickets: UInt8 = 1 << 1
    /// PFRG: the fragment's stage is flagged start-up or shut-down.
    static let holdsPhase: UInt8 = 1 << 2
    /// PQSC: the script is on an alias, whose ID follows.
    static let isAlias: UInt8 = 1 << 0
    static let isStopped: UInt8 = 1 << 1
}

nonisolated enum OpenSkySaveQuestScriptWriter {
    static func write(_ snapshot: PapyrusCallSnapshot, into writer: inout BinaryWriter) {
        writeFragments(snapshot, into: &writer)
        guard !snapshot.questScripts.isEmpty else { return }
        writer.writeChunk(tag: OpenSkySaveFormat.ChunkTag.papyrusQuestScripts) { payload in
            payload.writeUInt32(UInt32(clamping: snapshot.questScripts.count))
            for saved in snapshot.questScripts {
                write(saved.key, into: &payload)
                payload.writeKey(saved.quest)
                payload.writeUInt8(
                    (saved.aliasID == nil ? 0 : QuestScriptFlag.isAlias)
                        | (saved.isStopped ? QuestScriptFlag.isStopped : 0)
                )
                if let aliasID = saved.aliasID {
                    payload.writeUInt32(aliasID)
                }
            }
        }
    }

    private static func writeFragments(
        _ snapshot: PapyrusCallSnapshot, into writer: inout BinaryWriter
    ) {
        let marked = snapshot.calls.enumerated()
            .filter { $0.element.fragment != nil || $0.element.awaitedTickets != nil }
        guard !(marked.isEmpty && snapshot.fragmentEvents.isEmpty) else { return }
        writer.writeChunk(tag: OpenSkySaveFormat.ChunkTag.papyrusFragments) { payload in
            payload.writeUInt32(UInt32(clamping: marked.count))
            for (index, call) in marked {
                payload.writeUInt32(UInt32(clamping: index))
                payload.writeUInt8(
                    (call.fragment == nil ? 0 : QuestScriptFlag.runsFragment)
                        | (call.awaitedTickets == nil ? 0 : QuestScriptFlag.awaitsTickets)
                        | (call.fragment?.holdsPhase == true ? QuestScriptFlag.holdsPhase : 0)
                )
                if let mark = call.fragment {
                    payload.writeUInt64(mark.ticket)
                }
                if let tickets = call.awaitedTickets {
                    payload.writeUInt64(tickets.lowerBound)
                    payload.writeUInt64(tickets.upperBound)
                }
            }
            payload.writeUInt32(UInt32(clamping: snapshot.fragmentEvents.count))
            for event in snapshot.fragmentEvents {
                write(event.target, into: &payload)
                payload.writeString(event.function)
                payload.writeUInt64(event.mark.ticket)
                payload.writeUInt8(event.mark.holdsPhase ? QuestScriptFlag.holdsPhase : 0)
            }
        }
    }

    private static func write(_ key: PapyrusInstanceKey, into writer: inout BinaryWriter) {
        writer.writeKey(key.reference)
        writer.writeString(key.scriptName)
    }
}

nonisolated enum OpenSkySaveQuestScriptDecoder {
    /// Lays the marks on the calls that `PCAL` gave. A mark of a missing call is dropped.
    static func decodeFragments(
        _ payload: Data, into snapshot: inout PapyrusCallSnapshot
    ) throws {
        var reader = SaveReader(payload)
        let chunk = OpenSkySaveFormat.ChunkTag.papyrusFragments
        let marks = try count(&reader, OpenSkySaveFormat.minimumFragmentMarkSize, in: chunk)
        for _ in 0 ..< marks {
            let index = try Int(reader.uint32("PFRG call index"))
            let flags = try reader.uint8("PFRG call flags")
            var mark: PapyrusFragmentMark?
            var tickets: Range<UInt64>?
            if flags & QuestScriptFlag.runsFragment != 0 {
                mark = try PapyrusFragmentMark(
                    ticket: reader.uint64("PFRG ticket"),
                    holdsPhase: flags & QuestScriptFlag.holdsPhase != 0
                )
            }
            if flags & QuestScriptFlag.awaitsTickets != 0 {
                let lower = try reader.uint64("PFRG first ticket")
                let upper = try reader.uint64("PFRG ticket end")
                guard lower <= upper else {
                    throw OpenSkySaveError.invalidValue(context: "PFRG ticket range")
                }
                tickets = lower ..< upper
            }
            guard snapshot.calls.indices.contains(index) else { continue }
            snapshot.calls[index].fragment = mark
            snapshot.calls[index].awaitedTickets = tickets
        }
        let events = try count(&reader, OpenSkySaveFormat.minimumFragmentEventSize, in: chunk)
        snapshot.fragmentEvents = try (0 ..< events).map { _ in
            let target = try decodeInstance(&reader)
            let function = try reader.string("PFRG function")
            let ticket = try reader.uint64("PFRG event ticket")
            let holdsPhase = try reader.uint8("PFRG event flags") & QuestScriptFlag.holdsPhase != 0
            return PapyrusSavedFragmentEvent(
                target: target, function: function,
                mark: PapyrusFragmentMark(ticket: ticket, holdsPhase: holdsPhase)
            )
        }
    }

    static func decodeScripts(_ payload: Data) throws -> [PapyrusSavedQuestScript] {
        var reader = SaveReader(payload)
        let scripts = try count(
            &reader, OpenSkySaveFormat.minimumQuestScriptSize,
            in: OpenSkySaveFormat.ChunkTag.papyrusQuestScripts
        )
        return try (0 ..< scripts).map { _ in
            let key = try decodeInstance(&reader)
            let quest = try OpenSkySaveEntryDecoder.decodeKey(&reader)
            let flags = try reader.uint8("PQSC flags")
            let isAlias = flags & QuestScriptFlag.isAlias != 0
            return try PapyrusSavedQuestScript(
                key: key, quest: quest, aliasID: isAlias ? reader.uint32("PQSC alias") : nil,
                isStopped: flags & QuestScriptFlag.isStopped != 0
            )
        }
    }

    private static func decodeInstance(_ reader: inout SaveReader) throws -> PapyrusInstanceKey {
        let reference = try OpenSkySaveEntryDecoder.decodeKey(&reader)
        return try PapyrusInstanceKey(
            reference: reference, scriptName: reader.string("instance script")
        )
    }

    private static func count(
        _ reader: inout SaveReader, _ minimumSize: Int, in chunk: String
    ) throws -> UInt32 {
        let count = try reader.uint32("\(chunk) count")
        try SaveCountCheck.validate(
            count: count, minimumElementSize: minimumSize, remaining: reader.bytesRemaining,
            chunk: chunk
        )
        return count
    }
}
