// Stateful PACK field walk. The same subrecord names are reused in the
// header, public-data section and procedure tree, so section position is part
// of the format and one flat switch would silently misclassify them.

import Foundation
public import OpenSkyFormatsCore

nonisolated public enum PackageDecoder: Sendable {
    private enum Section {
        case header
        case publicData
        case procedureTree
        case tail
    }

    private enum EventSlot {
        case begin
        case end
        case change
    }

    private struct State {
        var section = Section.header
        var editorID: String?
        var general: Package.GeneralData?
        var schedule: Package.Schedule?
        var conditions = ConditionList()
        var template: FormID?
        var pendingType: String?
        var inputs: [(type: String, value: Package.DataValue)] = []
        var indexes: [Int8] = []
        var scriptData = ScriptData(ownerType: "PACK")
        var details = PackageDetails()
        var event: EventSlot?
        var skipped = FieldTally()

        mutating func open(_ slot: EventSlot) {
            section = .tail
            event = slot
            switch slot {
            case .begin: details.onBegin = PackageDetails.Event()
            case .end: details.onEnd = PackageDetails.Event()
            case .change: details.onChange = PackageDetails.Event()
            }
        }

        mutating func decodeEvent(_ field: ESMField) throws -> Bool {
            switch event {
            case .begin: try PackageDetails.decodeEvent(field, into: &details.onBegin)
            case .end: try PackageDetails.decodeEvent(field, into: &details.onEnd)
            case .change: try PackageDetails.decodeEvent(field, into: &details.onChange)
            case nil: false
            }
        }
    }

    public static func decode(_ record: ESMRecord) throws -> Package {
        guard record.type == "PACK" else {
            throw ESMError.malformed("expected PACK record, got \(record.type)")
        }
        var state = State()
        for field in try record.fields() where try !decode(field, into: &state) {
            state.skipped.note(.unknownField(field.type))
        }
        let formID = FormID(record.formID)
        guard let general = state.general else {
            throw ESMError.malformed("PACK \(formID) has no PKDT field")
        }
        guard let schedule = state.schedule else {
            throw ESMError.malformed("PACK \(formID) has no PSDT field")
        }
        return Package(
            formID: formID,
            editorID: state.editorID,
            general: general,
            schedule: schedule,
            conditions: state.conditions,
            template: state.template,
            dataInputs: zipInputs(state.inputs, indexes: state.indexes),
            procedureTypes: state.details.branches.compactMap(\.procedureType),
            scriptData: state.scriptData,
            details: state.details,
            skipped: state.skipped
        )
    }

    /// False for a field no section reads.
    private static func decode(_ field: ESMField, into state: inout State) throws -> Bool {
        switch state.section {
        case .header:
            try decodeHeader(field, into: &state)
        case .publicData:
            try decodePublicData(field, into: &state)
        case .procedureTree:
            try decodeProcedureTree(field, into: &state)
        case .tail:
            try decodeTail(field, into: &state)
        }
    }

    private static func decodeHeader(_ field: ESMField, into state: inout State) throws -> Bool {
        var reader = BinaryReader(field.data)
        switch field.type {
        case "EDID":
            state.editorID = try reader.readZString()
        case "PKDT":
            state.general = try generalData(field)
        case "PSDT":
            state.schedule = try schedule(field)
        case "PLD2":
            state.details.ambushLocation = try location(&reader, field: field)
        case "PKCU":
            guard field.data.count == 12 else {
                throw ESMError.malformed("PACK PKCU has \(field.data.count) bytes, expected 12")
            }
            _ = try reader.readUInt32()
            let rawTemplate = try reader.readUInt32()
            state.template = rawTemplate == 0 ? nil : FormID(rawTemplate)
            _ = try reader.readUInt32()
            state.section = .publicData
        default:
            return try state.conditions.decode(field: field)
                || state.details.decodeHeader(field)
                || state.scriptData.decode(field: field)
        }
        return true
    }

    private static func decodePublicData(
        _ field: ESMField,
        into state: inout State
    ) throws -> Bool {
        var reader = BinaryReader(field.data)
        switch field.type {
        case "ANAM":
            state.pendingType = try reader.readZString()
        case "CNAM", "PLDT", "PTDA", "PDTO", "TPIC":
            try appendValue(field, into: &state)
        case "UNAM":
            try state.indexes.append(Int8(bitPattern: reader.readUInt8()))
        case "XNAM":
            state.pendingType = nil
            state.section = .procedureTree
        default:
            return try state.scriptData.decode(field: field)
        }
        return true
    }

    private static func decodeProcedureTree(
        _ field: ESMField,
        into state: inout State
    ) throws -> Bool {
        if let slot = eventSlot(field.type) {
            state.open(slot)
            return true
        }
        return try state.details.decodeProcedureTree(field)
    }

    private static func decodeTail(_ field: ESMField, into state: inout State) throws -> Bool {
        if let slot = eventSlot(field.type) {
            state.open(slot)
            return true
        }
        return try state.decodeEvent(field) || state.scriptData.decode(field: field)
    }

    private static func eventSlot(_ type: FourCC) -> EventSlot? {
        switch type {
        case "POBA": .begin
        case "POEA": .end
        case "POCA": .change
        default: nil
        }
    }

    private static func generalData(_ field: ESMField) throws -> Package.GeneralData {
        guard field.data.count == 12 else {
            throw ESMError.malformed("PACK PKDT has \(field.data.count) bytes, expected 12")
        }
        var reader = BinaryReader(field.data)
        let flags = try Package.GeneralFlags(rawValue: reader.readUInt32())
        let kind = try Package.Kind(rawValue: reader.readUInt8())
        let interrupt = try reader.readUInt8()
        let speed = try Package.PreferredSpeed(rawValue: reader.readUInt8())
        reader.skip(1)
        let interruptFlags = try reader.readUInt16()
        return Package.GeneralData(
            flags: flags,
            kind: kind,
            interruptOverride: interrupt,
            preferredSpeed: speed,
            interruptFlags: interruptFlags
        )
    }

    private static func schedule(_ field: ESMField) throws -> Package.Schedule {
        guard field.data.count == 12 else {
            throw ESMError.malformed("PACK PSDT has \(field.data.count) bytes, expected 12")
        }
        var reader = BinaryReader(field.data)
        let month = try Int8(bitPattern: reader.readUInt8())
        let weekday = try Int8(bitPattern: reader.readUInt8())
        let date = try Int8(bitPattern: reader.readUInt8())
        let hour = try Int8(bitPattern: reader.readUInt8())
        let minute = try Int8(bitPattern: reader.readUInt8())
        reader.skip(3)
        return try Package.Schedule(
            month: month,
            dayOfWeek: weekday,
            date: date,
            hour: hour,
            minute: minute,
            durationMinutes: reader.readUInt32()
        )
    }

    private static func appendValue(_ field: ESMField, into state: inout State) throws {
        guard let type = state.pendingType else { return }
        try state.inputs.append((type, value(field, type: type)))
        state.pendingType = nil
    }

    private static func value(_ field: ESMField, type: String) throws -> Package.DataValue {
        var reader = BinaryReader(field.data)
        switch (type, field.type) {
        case ("Bool", "CNAM"):
            return try .boolean(reader.readUInt8() != 0)
        case ("Int", "CNAM"):
            return try .integer(Int32(bitPattern: reader.readUInt32()))
        case ("Float", "CNAM"), ("ObjectList", "CNAM"):
            return try .float(reader.readFloat32())
        case ("Location", "PLDT"):
            return try .location(location(&reader, field: field))
        case ("SingleRef", "PTDA"), ("TargetSelector", "PTDA"):
            return try .target(target(&reader, field: field))
        case ("Topic", "TPIC"):
            return try .topic(FormID(reader.readUInt32()))
        case ("Topic", "PDTO"):
            guard field.data.count == 8 else {
                throw ESMError.malformed("PACK PDTO has \(field.data.count) bytes, expected 8")
            }
            let kind = try reader.readUInt32()
            let raw = try reader.readUInt32()
            switch kind {
            case 0: return .topic(FormID(raw))
            case 1: return .topicSubtype(FourCC(rawValue: raw).description)
            default: return .unknown(type: type, bytes: 8)
            }
        default:
            return .unknown(type: type, bytes: field.data.count)
        }
    }
}

nonisolated extension PackageDecoder {
    private static func location(
        _ reader: inout BinaryReader,
        field: ESMField
    ) throws -> Package.Location {
        guard field.data.count == 12 else {
            throw ESMError
                .malformed("PACK \(field.type) has \(field.data.count) bytes, expected 12")
        }
        return try Package.Location(
            rawKind: Int32(bitPattern: reader.readUInt32()),
            value: reader.readUInt32(),
            radius: Int32(bitPattern: reader.readUInt32())
        )
    }

    private static func target(
        _ reader: inout BinaryReader,
        field: ESMField
    ) throws -> Package.Target {
        guard field.data.count == 12 else {
            throw ESMError.malformed("PACK PTDA has \(field.data.count) bytes, expected 12")
        }
        return try Package.Target(
            rawKind: Int32(bitPattern: reader.readUInt32()),
            value: reader.readUInt32(),
            countOrDistance: Int32(bitPattern: reader.readUInt32())
        )
    }

    private static func zipInputs(
        _ values: [(type: String, value: Package.DataValue)],
        indexes: [Int8]
    ) -> [Package.DataInput] {
        values.enumerated().map { offset, entry in
            Package.DataInput(
                index: indexes.indices.contains(offset) ? indexes[offset] : nil,
                type: entry.type,
                value: entry.value
            )
        }
    }
}
