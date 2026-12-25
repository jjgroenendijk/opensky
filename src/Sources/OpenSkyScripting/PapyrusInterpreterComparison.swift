// Comparison opcodes: docs/skyrim/scripting/papyrus-values.md#comparisons.

import Foundation
import OpenSkyFormatsPEX
import OpenSkyScriptingInterface

extension PapyrusRuntime.Interpreter {
    func comparisonOp(
        _ instruction: PexInstruction,
        frame: PapyrusFrame
    ) throws(PapyrusFault) -> PapyrusFlow? {
        switch instruction.opcode {
        case .compareEqual:
            let operands = try requireOperands(3, instruction: instruction)
            let left = try read(operands[1], frame: frame)
            let right = try read(operands[2], frame: frame)
            try write(.boolean(equal(left, right)), to: operands[0], frame: frame)
            return .next
        case .compareLess, .compareLessOrEqual, .compareGreater, .compareGreaterOrEqual:
            let operands = try requireOperands(3, instruction: instruction)
            let answer = try ordered(instruction, frame: frame)
            try write(.boolean(answer), to: operands[0], frame: frame)
            return .next
        default:
            return nil
        }
    }

    func equal(
        _ left: PapyrusValue, _ right: PapyrusValue
    ) throws(PapyrusFault) -> Bool {
        switch (left, right) {
        case (.none, .none):
            true
        case let (.array(array), .none), let (.none, .array(array)):
            array.elements.isEmpty
        case (.none, _), (_, .none):
            false
        case let (.float(leftValue), .float(rightValue)):
            Self.floatsEqual(leftValue, rightValue)
        case let (.object(leftHandle), .object(rightHandle)):
            leftHandle == rightHandle
                || runtime.isSameObject?(leftHandle, rightHandle) == true
        case let (.array(leftArray), .array(rightArray)):
            try arraysEqual(leftArray.elements, rightArray.elements)
        case (.integer, .integer), (.boolean, .boolean), (.string, .string):
            left == right
        default:
            throw nonIdenticalTypes
        }
    }

    private func arraysEqual(
        _ left: [PapyrusValue], _ right: [PapyrusValue]
    ) throws(PapyrusFault) -> Bool {
        guard left.count == right.count else { return false }
        for (first, second) in zip(left, right) where try !equal(first, second) {
            return false
        }
        return true
    }

    /// A NaN difference, such as infinity against infinity, counts as equal.
    private static func floatsEqual(_ left: Float, _ right: Float) -> Bool {
        !(abs(left - right) > PapyrusCoercion.floatEpsilon)
    }

    private var nonIdenticalTypes: PapyrusFault {
        .refused(instruction: instructionIndex, text: "Cannot compare non-identical types")
    }

    /// Whether the two operands stand in the order the instruction asks for.
    private func ordered(
        _ instruction: PexInstruction, frame: PapyrusFrame
    ) throws(PapyrusFault) -> Bool {
        let (first, second) = (instruction.operands[1], instruction.operands[2])
        let left = try read(first, frame: frame)
        let right = try read(second, frame: frame)
        let less: Bool
        let same: Bool
        switch (left, right) {
        case let (.integer(leftValue), .integer(rightValue)):
            // The game subtracts, and the subtraction wraps.
            let difference = leftValue &- rightValue
            (less, same) = (difference < 0, difference == 0)
        case let (.float(leftValue), .float(rightValue)):
            same = Self.floatsEqual(leftValue, rightValue)
            less = !same && leftValue < rightValue
        case let (.string(leftValue), .string(rightValue)):
            same = left == right
            less = PapyrusName.precedesASCII(leftValue, rightValue)
        default:
            let kinds = [(left, first), (right, second)].map { unorderedKind($0, $1, frame: frame) }
            guard !kinds.contains(.untypedNone) else { return false }
            guard case let .named(kind)? = kinds[0], kinds[0] == kinds[1] else {
                throw nonIdenticalTypes
            }
            let isLess = [.compareLess, .compareLessOrEqual].contains(instruction.opcode)
            throw .refused(
                instruction: instructionIndex,
                text: "\(kind) cannot be \(isLess ? "less" : "greater") than another"
            )
        }
        return switch instruction.opcode {
        case .compareLess: less
        case .compareLessOrEqual: less || same
        case .compareGreater: !less && !same
        default: !less
        }
    }

    private enum UnorderedKind: Equatable {
        case untypedNone
        case named(String)
    }

    /// What the log calls a value that has no order. Nil for a value that has one.
    private func unorderedKind(
        _ value: PapyrusValue, _ operand: PexValue, frame: PapyrusFrame
    ) -> UnorderedKind? {
        switch value {
        case .boolean: .named("Boolean values")
        case .object: .named("Object values")
        case .array: .named("Arrays")
        case .integer, .float, .string: nil
        case .none:
            switch declaredType(of: operand, frame: frame) {
            case .object: .named("Object values")
            case .array: .named("Arrays")
            default: .untypedNone
            }
        }
    }
}
