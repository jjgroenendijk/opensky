// PFNC and PTYP chunks: the code of the functions that waiting calls run, and the declared
// types of script variables. Layout: docs/opensky/formats/save-script-chunks.md.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsPEX
import OpenSkyScriptingInterface

/// The tag byte of an operand, as in a compiled script.
nonisolated private enum OperandTag {
    static let null: UInt8 = 0
    static let identifier: UInt8 = 1
    static let string: UInt8 = 2
    static let integer: UInt8 = 3
    static let float: UInt8 = 4
    static let boolean: UInt8 = 5
}

nonisolated enum OpenSkySaveFunctionCodec {
    /// The place in the function list of a frame that has none.
    private static let noFunction = UInt32.max

    static func write(_ snapshot: PapyrusCallSnapshot, into writer: inout BinaryWriter) {
        writeFunctions(of: snapshot.calls, into: &writer)
        guard !snapshot.scriptTypes.isEmpty else { return }
        writer.writeChunk(tag: OpenSkySaveFormat.ChunkTag.papyrusTypes) { payload in
            payload.writeUInt32(UInt32(clamping: snapshot.scriptTypes.count))
            for entry in snapshot.scriptTypes {
                payload.writeString(entry.script)
                write(entry.variables, into: &payload)
            }
        }
    }

    /// Two frames of one function share its code.
    private static func writeFunctions(
        of calls: [PapyrusCallState], into writer: inout BinaryWriter
    ) {
        var functions: [PapyrusSavedFunction] = []
        let places = calls.flatMap(\.frames).map { frame -> UInt32 in
            guard let function = frame.function else { return noFunction }
            if let known = functions.firstIndex(of: function) {
                return UInt32(clamping: known)
            }
            functions.append(function)
            return UInt32(clamping: functions.count - 1)
        }
        guard !functions.isEmpty else { return }
        writer.writeChunk(tag: OpenSkySaveFormat.ChunkTag.papyrusFunctions) { payload in
            payload.writeUInt32(UInt32(clamping: functions.count))
            functions.forEach { write($0, into: &payload) }
            payload.writeUInt32(UInt32(clamping: places.count))
            places.forEach { payload.writeUInt32($0) }
            calls.forEach { payload.writeUInt64($0.number) }
        }
    }

    private static func write(_ function: PapyrusSavedFunction, into writer: inout BinaryWriter) {
        writer.writeString(function.place.state)
        writer.writeString(function.place.name)
        writer.writeUInt8(function.place.kind.rawValue)
        writer.writeString(function.code.returnTypeName)
        writer.writeUInt8(function.code.flags.rawValue)
        write(function.code.parameters, into: &writer)
        write(function.code.localVariables, into: &writer)
        writer.writeUInt32(UInt32(clamping: function.code.instructions.count))
        for instruction in function.code.instructions {
            writer.writeUInt8(instruction.opcode.rawValue)
            writer.writeUInt32(UInt32(clamping: instruction.operands.count))
            instruction.operands.forEach { write($0, into: &writer) }
        }
    }

    private static func write(_ names: [PexTypedName], into writer: inout BinaryWriter) {
        writer.writeUInt32(UInt32(clamping: names.count))
        for name in names {
            writer.writeString(name.name)
            writer.writeString(name.typeName)
        }
    }

    private static func write(_ operand: PexValue, into writer: inout BinaryWriter) {
        switch operand {
        case .null:
            writer.writeUInt8(OperandTag.null)
        case let .identifier(name):
            writer.writeUInt8(OperandTag.identifier)
            writer.writeString(name)
        case let .string(text):
            writer.writeUInt8(OperandTag.string)
            writer.writeString(text)
        case let .integer(number):
            writer.writeUInt8(OperandTag.integer)
            writer.writeUInt32(UInt32(bitPattern: number))
        case let .float(number):
            writer.writeUInt8(OperandTag.float)
            writer.writeUInt32(number.bitPattern)
        case let .boolean(flag):
            writer.writeUInt8(OperandTag.boolean)
            writer.writeUInt8(flag ? 1 : 0)
        }
    }

    // MARK: - Reading

    /// Lays the functions on the frames that `PCAL` gave, in their order.
    static func decodeFunctions(
        _ payload: Data, into snapshot: inout PapyrusCallSnapshot
    ) throws {
        var reader = SaveReader(payload)
        let chunk = OpenSkySaveFormat.ChunkTag.papyrusFunctions
        let functions = try list(
            &reader, OpenSkySaveFormat.minimumSavedFunctionSize, in: chunk, decodeFunction
        )
        let places = try list(&reader, MemoryLayout<UInt32>.size, in: chunk) { reader in
            try reader.uint32("PFNC place")
        }
        var left = places[...]
        for call in snapshot.calls.indices {
            snapshot.calls[call].number = try reader.uint64("PFNC call number")
            for frame in snapshot.calls[call].frames.indices {
                guard let place = left.popFirst() else { break }
                guard place != noFunction else { continue }
                guard functions.indices.contains(Int(place)) else {
                    throw OpenSkySaveError.invalidValue(context: "PFNC place \(place)")
                }
                snapshot.calls[call].frames[frame].function = functions[Int(place)]
            }
        }
    }

    static func decodeTypes(_ payload: Data) throws -> [PapyrusSavedScriptTypes] {
        var reader = SaveReader(payload)
        let chunk = OpenSkySaveFormat.ChunkTag.papyrusTypes
        return try list(&reader, OpenSkySaveFormat.minimumScriptTypesSize, in: chunk) { reader in
            let script = try reader.string("PTYP script")
            return try PapyrusSavedScriptTypes(
                script: script, variables: decodeNames(&reader, in: chunk)
            )
        }
    }

    private static func decodeFunction(_ reader: inout SaveReader) throws -> PapyrusSavedFunction {
        let chunk = OpenSkySaveFormat.ChunkTag.papyrusFunctions
        let state = try reader.string("PFNC state")
        let name = try reader.string("PFNC name")
        let rawKind = try reader.uint8("PFNC kind")
        guard let kind = PexFunctionKind(rawValue: rawKind) else {
            throw OpenSkySaveError.invalidValue(context: "PFNC kind \(rawKind)")
        }
        let returnType = try reader.string("PFNC return type")
        let flags = try PexFunctionFlags(rawValue: reader.uint8("PFNC flags"))
        let parameters = try decodeNames(&reader, in: chunk)
        let locals = try decodeNames(&reader, in: chunk)
        let instructions = try list(
            &reader, OpenSkySaveFormat.minimumSavedInstructionSize, in: chunk
        ) { reader in
            let opcode = try PexOpcode(rawValue: reader.uint8("PFNC opcode"))
            return try PexInstruction(
                opcode: opcode, operands: list(&reader, 1, in: chunk, decodeOperand)
            )
        }
        return PapyrusSavedFunction(
            place: PexFunctionPlace(state: state, name: name, kind: kind),
            code: PexFunction(
                returnTypeName: returnType, flags: flags, parameters: parameters,
                localVariables: locals, instructions: instructions
            )
        )
    }

    private static func decodeNames(
        _ reader: inout SaveReader, in chunk: String
    ) throws -> [PexTypedName] {
        try list(&reader, OpenSkySaveFormat.minimumTypedNameSize, in: chunk) { reader in
            let name = try reader.string("\(chunk) variable")
            return try PexTypedName(name: name, typeName: reader.string("\(chunk) type"))
        }
    }

    private static func decodeOperand(_ reader: inout SaveReader) throws -> PexValue {
        let tag = try reader.uint8("PFNC operand tag")
        switch tag {
        case OperandTag.null: return .null
        case OperandTag.identifier: return try .identifier(reader.string("PFNC identifier"))
        case OperandTag.string: return try .string(reader.string("PFNC string"))
        case OperandTag.integer:
            return try .integer(Int32(bitPattern: reader.uint32("PFNC integer")))
        case OperandTag.float: return try .float(Float(bitPattern: reader.uint32("PFNC float")))
        case OperandTag.boolean: return try .boolean(reader.bool("PFNC boolean"))
        default: throw OpenSkySaveError.invalidValue(context: "PFNC operand tag \(tag)")
        }
    }

    private static func list<Element>(
        _ reader: inout SaveReader, _ minimumSize: Int, in chunk: String,
        _ element: (inout SaveReader) throws -> Element
    ) throws -> [Element] {
        let count = try reader.uint32("\(chunk) count")
        try SaveCountCheck.validate(
            count: count, minimumElementSize: minimumSize, remaining: reader.bytesRemaining,
            chunk: chunk
        )
        return try (0 ..< count).map { _ in try element(&reader) }
    }
}
