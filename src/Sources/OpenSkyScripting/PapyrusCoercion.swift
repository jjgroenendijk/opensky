// Papyrus conversion rules: docs/skyrim/scripting/papyrus-values.md#casts.

import Foundation
import OpenSkyScriptingInterface

nonisolated enum PapyrusCoercionError: Error, Equatable {
    case unsupported(source: String, destination: String)
}

nonisolated struct PapyrusCoercion: Sendable {
    /// The smallest difference that counts between two floats, and the smallest true float.
    static let floatEpsilon: Float = 0.0001
    /// The longest text of an array, the `...` at its end included.
    static let arrayTextLimit = 1023

    func toBoolean(_ value: PapyrusValue) -> Bool {
        switch value {
        case .none:
            false
        case let .boolean(value):
            value
        case let .integer(value):
            value != 0
        case let .float(value):
            abs(value) >= Self.floatEpsilon
        case let .string(value):
            !value.isEmpty
        case .object:
            true
        case let .array(array):
            !array.elements.isEmpty
        }
    }

    func toInteger(_ value: PapyrusValue) throws(PapyrusCoercionError) -> Int32 {
        switch value {
        case .none:
            0
        case let .integer(value):
            value
        case let .float(value):
            integer(from: value)
        case let .boolean(value):
            value ? 1 : 0
        case let .string(value):
            integer(fromText: value)
        case .object, .array:
            throw .unsupported(source: value.typeName, destination: "Int")
        }
    }

    func toFloat(_ value: PapyrusValue) throws(PapyrusCoercionError) -> Float {
        switch value {
        case .none:
            0
        case let .float(value):
            value
        case let .integer(value):
            Float(value)
        case let .boolean(value):
            value ? 1 : 0
        case let .string(value):
            float(fromText: value)
        case .object, .array:
            throw .unsupported(source: value.typeName, destination: "Float")
        }
    }

    /// `objectText` gives the text of an object, which only the world knows.
    func toString(
        _ value: PapyrusValue, objectText: (PapyrusObjectHandle) -> String
    ) -> String {
        switch value {
        case .none:
            "None"
        case let .boolean(value):
            value ? "True" : "False"
        case let .integer(value):
            String(value)
        case let .float(value):
            unsafe String(format: "%.6f", Double(value))
        case let .string(value):
            value
        case let .object(handle):
            objectText(handle)
        case let .array(array):
            arrayText(array.elements.map { element in
                if case let .string(text) = element {
                    "\"\(text)\""
                } else {
                    toString(element, objectText: objectText)
                }
            })
        }
    }

    func arrayText(_ elements: [String]) -> String {
        let text = "[\(elements.joined(separator: ", "))]"
        guard text.count > Self.arrayTextLimit else { return text }
        return text.prefix(Self.arrayTextLimit - 3) + "..."
    }

    /// Base 10 from the start of the text to the first character that is no digit.
    private func integer(fromText text: String) -> Int32 {
        var bytes = text.utf8.drop(while: Self.isBlank)
        let isNegative = bytes.first == UInt8(ascii: "-")
        if isNegative || bytes.first == UInt8(ascii: "+") {
            bytes = bytes.dropFirst()
        }
        var result: Int64 = 0
        for byte in bytes.prefix(while: Self.isDigit) {
            result = result * 10 + Int64(byte - UInt8(ascii: "0"))
            guard result <= Int64(Int32.max) + 1 else { break }
        }
        return Int32(clamping: isNegative ? -result : result)
    }

    /// The number at the start of the text. A text that is a number as a whole, such as
    /// "0x1F", is read as one.
    private func float(fromText text: String) -> Float {
        let bytes = text.utf8.drop(while: Self.isBlank)
        if let whole = Float(String(Substring(bytes))) {
            return whole
        }
        var rest = bytes
        var number = ""
        if let sign = rest.first, sign == UInt8(ascii: "-") || sign == UInt8(ascii: "+") {
            number = sign == UInt8(ascii: "-") ? "-" : ""
            rest = rest.dropFirst()
        }
        let whole = rest.prefix(while: Self.isDigit)
        rest = rest.dropFirst(whole.count)
        var fraction = rest.prefix(0)
        if rest.first == UInt8(ascii: ".") {
            fraction = rest.dropFirst().prefix(while: Self.isDigit)
            rest = rest.dropFirst(fraction.count + 1)
        }
        guard !whole.isEmpty || !fraction.isEmpty else { return 0 }
        number += "0\(Substring(whole)).\(Substring(fraction))0\(exponent(rest))"
        return Float(number) ?? 0
    }

    private func exponent(_ rest: Substring.UTF8View) -> String {
        guard rest.first == UInt8(ascii: "e") || rest.first == UInt8(ascii: "E") else { return "" }
        var digits = rest.dropFirst()
        var sign = ""
        if digits.first == UInt8(ascii: "-") || digits.first == UInt8(ascii: "+") {
            sign = digits.first == UInt8(ascii: "-") ? "-" : ""
            digits = digits.dropFirst()
        }
        let power = digits.prefix(while: Self.isDigit)
        return power.isEmpty ? "" : "e\(sign)\(Substring(power))"
    }

    private func integer(from value: Float) -> Int32 {
        Int32(exactly: value.rounded(.towardZero)) ?? .min
    }

    private static func isBlank(_ byte: UInt8) -> Bool {
        byte == 0x20 || (0x09 ... 0x0D).contains(byte)
    }

    private static func isDigit(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "0") ... UInt8(ascii: "9")).contains(byte)
    }
}
