// One-dimensional Papyrus array opcodes.

import Foundation
import OpenSkyFormatsPEX
import OpenSkyScriptingInterface

extension PapyrusRuntime.Interpreter {
    func arrayOp(
        _ instruction: PexInstruction,
        frame: PapyrusFrame
    ) throws(PapyrusFault) -> PapyrusFlow? {
        switch instruction.opcode {
        case .arrayCreate:
            try arrayCreate(instruction, frame: frame)
        case .arrayLength:
            try arrayLength(instruction, frame: frame)
        case .arrayGetElement:
            try arrayGet(instruction, frame: frame)
        case .arraySetElement:
            try arraySet(instruction, frame: frame)
        case .arrayFindElement:
            try arrayFind(instruction, frame: frame, reverse: false)
        case .arrayReverseFindElement:
            try arrayFind(instruction, frame: frame, reverse: true)
        default:
            nil
        }
    }

    private func arrayCreate(
        _ instruction: PexInstruction,
        frame: PapyrusFrame
    ) throws(PapyrusFault) -> PapyrusFlow {
        let operands = try requireOperands(2, instruction: instruction)
        let type = try destinationType(operands[0], frame: frame)
        guard case let .array(elementType) = type else {
            throw .typeMismatch(
                instruction: instructionIndex,
                expected: "Array",
                actual: type.name
            )
        }
        let count = try arrayIndex(operands[1], frame: frame)
        guard (1 ... runtime.limits.arrayLength).contains(count) else {
            throw .arrayLimitExceeded(instruction: instructionIndex, requested: count)
        }
        let array = PapyrusArray(
            elementType: elementType,
            elements: Array(repeating: elementType.defaultValue, count: count)
        )
        try write(.array(array), to: operands[0], frame: frame)
        return .next
    }

    private func arrayLength(
        _ instruction: PexInstruction,
        frame: PapyrusFrame
    ) throws(PapyrusFault) -> PapyrusFlow {
        let operands = try requireOperands(2, instruction: instruction)
        let count = try noneOrArray(operands[1], frame: frame)?.count ?? 0
        try write(.integer(Int32(count)), to: operands[0], frame: frame)
        return .next
    }

    private func arrayGet(
        _ instruction: PexInstruction,
        frame: PapyrusFrame
    ) throws(PapyrusFault) -> PapyrusFlow {
        let operands = try requireOperands(3, instruction: instruction)
        guard let array = try noneOrArray(operands[1], frame: frame) else {
            throw noneArrayAccess
        }
        let index = try arrayIndex(operands[2], frame: frame)
        let elements = array.elements
        guard elements.indices.contains(index) else {
            throw .arrayBounds(
                instruction: instructionIndex,
                index: index,
                count: elements.count
            )
        }
        try write(elements[index], to: operands[0], frame: frame)
        return .next
    }

    private func arraySet(
        _ instruction: PexInstruction,
        frame: PapyrusFrame
    ) throws(PapyrusFault) -> PapyrusFlow {
        let operands = try requireOperands(3, instruction: instruction)
        guard let array = try noneOrArray(operands[0], frame: frame) else {
            throw noneArrayAccess
        }
        let index = try arrayIndex(operands[1], frame: frame)
        let count = array.count
        guard (0 ..< count).contains(index) else {
            throw .arrayBounds(
                instruction: instructionIndex,
                index: index,
                count: count
            )
        }
        let value = try stored(
            read(operands[2], frame: frame), as: array.elementType, in: "element"
        )
        array.setElement(value, at: index)
        return .next
    }

    /// The searches name the array before the result, unlike `array_getelement`
    /// (docs/skyrim/formats/pex.md#instructions).
    private func arrayFind(
        _ instruction: PexInstruction,
        frame: PapyrusFrame,
        reverse: Bool
    ) throws(PapyrusFault) -> PapyrusFlow {
        let operands = try requireOperands(4, instruction: instruction)
        guard let array = try noneOrArray(operands[0], frame: frame) else {
            try write(.integer(-1), to: operands[1], frame: frame)
            return .next
        }
        let needle = try read(operands[2], frame: frame)
        guard Self.isElement(needle, of: array.elementType) else {
            throw .refused(
                instruction: instructionIndex,
                text: "Type of element to find doesn't match array element type"
            )
        }
        let start = try arrayIndex(operands[3], frame: frame)
        let found = try index(of: needle, in: array.elements, start: start, reverse: reverse)
        try write(.integer(Int32(found)), to: operands[1], frame: frame)
        return .next
    }

    private var noneArrayAccess: PapyrusFault {
        .refused(instruction: instructionIndex, text: "Cannot access an element of a None array")
    }

    /// Nil for a `None` array, whose length is 0 and which holds no element.
    private func noneOrArray(
        _ operand: PexValue,
        frame: PapyrusFrame
    ) throws(PapyrusFault) -> PapyrusArray? {
        let value = try read(operand, frame: frame)
        if value == .none {
            runtime.tally.noteNoneReceiver()
            return nil
        }
        guard case let .array(array) = value else {
            throw .typeMismatch(
                instruction: instructionIndex,
                expected: "Array",
                actual: value.typeName
            )
        }
        return array
    }

    private func arrayIndex(
        _ operand: PexValue,
        frame: PapyrusFrame
    ) throws(PapyrusFault) -> Int {
        let value = try read(operand, frame: frame)
        guard case let .integer(index) = value else {
            throw .typeMismatch(
                instruction: instructionIndex,
                expected: "Int",
                actual: value.typeName
            )
        }
        return Int(index)
    }

    private static func isElement(_ value: PapyrusValue, of type: PapyrusType) -> Bool {
        switch (value, type) {
        case (.boolean, .boolean), (.integer, .integer), (.float, .float), (.string, .string),
             (.object, .object), (.none, .object):
            true
        default:
            false
        }
    }

    /// The first element equal to `needle` at `start` or above, or for a reverse search at
    /// `start` or below, where -1 is the last one. A start outside the array is an error, and
    /// the result is -1 (docs/skyrim/scripting/papyrus-values.md#arrays).
    private func index(
        of needle: PapyrusValue, in elements: [PapyrusValue], start: Int, reverse: Bool
    ) throws(PapyrusFault) -> Int {
        let last = elements.count - 1
        guard start <= last, start >= (reverse ? -1 : 0) else {
            logError(
                "Array start index \(start) is out of range (\(reverse ? "-1" : "0")-\(last))"
            )
            return -1
        }
        let from = start == -1 ? last : start
        let indices = reverse
            ? stride(from: from, through: 0, by: -1) : stride(from: from, through: last, by: 1)
        for index in indices where try equal(elements[index], needle) {
            return index
        }
        return -1
    }
}
