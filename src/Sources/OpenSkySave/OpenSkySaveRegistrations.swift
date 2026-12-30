// PREG chunk: what scripts registered for. Layout: docs/opensky/formats/save-script-chunks.md.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyScriptingInterface

nonisolated private enum RegistrationKind: UInt8 {
    case sleep = 0
    case trackedStats
    case lineOfSight
    case animationEvent
    case timer
}

/// The last state of a line of sight entry.
nonisolated private enum SavedSight: UInt8 {
    case unchecked = 0
    case unseen
    case seen

    init(_ sees: Bool?) {
        self = sees.map { $0 ? .seen : .unseen } ?? .unchecked
    }

    var sees: Bool? {
        self == .unchecked ? nil : self == .seen
    }
}

nonisolated enum OpenSkySaveRegistrationCodec {
    static func write(
        _ registrations: [PapyrusSavedRegistration], into writer: inout BinaryWriter
    ) {
        guard !registrations.isEmpty else { return }
        writer.writeChunk(tag: OpenSkySaveFormat.ChunkTag.papyrusRegistrations) { payload in
            payload.writeUInt32(UInt32(clamping: registrations.count))
            for registration in registrations {
                payload.writeKey(registration.target)
                payload.writeUInt8(registration.effect == nil ? 0 : 1)
                if let effect = registration.effect {
                    payload.writeUInt64(effect)
                }
                payload.writeString(registration.script)
                write(registration.kind, into: &payload)
            }
        }
    }

    private static func write(
        _ kind: PapyrusSavedRegistration.Kind, into writer: inout BinaryWriter
    ) {
        switch kind {
        case .sleep:
            writer.writeUInt8(RegistrationKind.sleep.rawValue)
        case .trackedStats:
            writer.writeUInt8(RegistrationKind.trackedStats.rawValue)
        case let .lineOfSight(viewer, target, mode, sees):
            writer.writeUInt8(RegistrationKind.lineOfSight.rawValue)
            writer.writeKey(viewer)
            writer.writeKey(target)
            writer.writeUInt8(mode.rawValue)
            writer.writeUInt8(SavedSight(sees).rawValue)
        case let .animationEvent(sender, name):
            writer.writeUInt8(RegistrationKind.animationEvent.rawValue)
            writer.writeKey(sender)
            writer.writeString(name)
        case let .timer(slot, interval, remaining):
            writer.writeUInt8(RegistrationKind.timer.rawValue)
            writer.writeUInt8(UInt8(clamping: slot.rawValue))
            writer.writeUInt64(interval.bitPattern)
            writer.writeUInt64(remaining.bitPattern)
        }
    }

    static func decode(_ payload: Data) throws -> [PapyrusSavedRegistration] {
        var reader = SaveReader(payload)
        let count = try reader.uint32("PREG count")
        try SaveCountCheck.validate(
            count: count, minimumElementSize: OpenSkySaveFormat.minimumRegistrationSize,
            remaining: reader.bytesRemaining,
            chunk: OpenSkySaveFormat.ChunkTag.papyrusRegistrations
        )
        return try (0 ..< count).map { _ in
            let target = try OpenSkySaveEntryDecoder.decodeKey(&reader)
            let effect = try reader.bool("PREG effect flag") ? reader.uint64("PREG effect") : nil
            let script = try reader.string("PREG script")
            return try PapyrusSavedRegistration(
                target: target, effect: effect, script: script, kind: decodeKind(&reader)
            )
        }
    }

    private static func decodeKind(
        _ reader: inout SaveReader
    ) throws -> PapyrusSavedRegistration.Kind {
        switch try decodeCase(RegistrationKind.self, &reader, "PREG kind") {
        case .sleep:
            return .sleep
        case .trackedStats:
            return .trackedStats
        case .lineOfSight:
            let viewer = try OpenSkySaveEntryDecoder.decodeKey(&reader)
            let target = try OpenSkySaveEntryDecoder.decodeKey(&reader)
            let mode = try decodeCase(
                PapyrusSavedRegistration.SightMode.self, &reader, "PREG sight mode"
            )
            let sight = try decodeCase(SavedSight.self, &reader, "PREG sight state")
            return .lineOfSight(viewer: viewer, target: target, mode: mode, sees: sight.sees)
        case .animationEvent:
            let sender = try OpenSkySaveEntryDecoder.decodeKey(&reader)
            return try .animationEvent(sender: sender, name: reader.string("PREG event name"))
        case .timer:
            let byte = try reader.uint8("PREG timer slot")
            guard let slot = PapyrusUpdateTimerSlot(rawValue: Int(byte)) else {
                throw OpenSkySaveError.invalidValue(context: "PREG timer slot \(byte)")
            }
            // The timer table takes a value that is not finite or is negative as zero.
            let interval = try Double(bitPattern: reader.uint64("PREG interval"))
            let remaining = try Double(bitPattern: reader.uint64("PREG remaining"))
            return .timer(slot, interval: interval, remaining: remaining)
        }
    }

    private static func decodeCase<Value: RawRepresentable<UInt8>>(
        _: Value.Type, _ reader: inout SaveReader, _ context: String
    ) throws -> Value {
        let byte = try reader.uint8(context)
        guard let value = Value(rawValue: byte) else {
            throw OpenSkySaveError.invalidValue(context: "\(context) \(byte)")
        }
        return value
    }
}
