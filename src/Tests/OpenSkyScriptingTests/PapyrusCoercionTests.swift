import Foundation
@testable import OpenSkyScripting
@testable import OpenSkyScriptingInterface
import Testing

struct PapyrusCoercionTests {
    private let coercion = PapyrusCoercion()

    @Test func truthinessCoversEveryValueKind() {
        let array = PapyrusArray(elementType: .integer, elements: [.integer(0)])
        #expect(!coercion.toBoolean(.none))
        #expect(!coercion.toBoolean(.boolean(false)))
        #expect(!coercion.toBoolean(.integer(0)))
        #expect(!coercion.toBoolean(.float(0)))
        #expect(!coercion.toBoolean(.string("")))
        #expect(coercion.toBoolean(.boolean(true)))
        #expect(coercion.toBoolean(.integer(-1)))
        #expect(coercion.toBoolean(.float(0.5)))
        #expect(!coercion.toBoolean(.float(0.00005)))
        #expect(coercion.toBoolean(.float(-0.0001)))
        #expect(!coercion.toBoolean(.float(.nan)))
        #expect(coercion.toBoolean(.string("x")))
        #expect(coercion.toBoolean(.object(PapyrusObjectHandle(1))))
        #expect(coercion.toBoolean(.array(array)))
        #expect(!coercion.toBoolean(.array(PapyrusArray(elementType: .integer, elements: []))))
    }

    @Test func aTextGivesTheIntegerAtItsStart() throws {
        let cases: [(String, Int32)] = [
            (" -12", -12), ("12abc", 12), ("abc", 0), ("0x1F", 0), ("+7", 7), ("", 0),
            ("99999999999999999999", .max), ("-99999999999", .min), ("-2147483648", .min)
        ]
        for (text, expected) in cases {
            #expect(try coercion.toInteger(.string(text)) == expected, "\(text)")
        }
    }

    @Test func aTextGivesTheFloatAtItsStart() throws {
        let cases: [(String, Float)] = [
            ("2.5", 2.5), (" -1.5kg", -1.5), ("abc", 0), (".5x", 0.5), ("+3.", 3),
            ("1e2x", 100), ("25E-1 m", 2.5), ("4e", 4), ("-", 0)
        ]
        for (text, expected) in cases {
            #expect(try coercion.toFloat(.string(text)) == expected, "\(text)")
        }
    }

    @Test func aFloatIsCutTowardZero() throws {
        #expect(try coercion.toInteger(.float(2.9)) == 2)
        #expect(try coercion.toInteger(.float(-2.9)) == -2)
        #expect(try coercion.toInteger(.float(3e9)) == .min)
        #expect(try coercion.toInteger(.float(.nan)) == .min)
        #expect(try coercion.toInteger(.boolean(true)) == 1)
        #expect(try coercion.toFloat(.integer(7)) == 7)
        #expect(try coercion.toFloat(.boolean(true)) == 1)
        #expect(try coercion.toInteger(.none) == 0)
        #expect(try coercion.toFloat(.none) == 0)
    }

    @Test func stringCastsCoverEveryValueKind() {
        #expect(text(.none) == "None")
        #expect(text(.boolean(true)) == "True")
        #expect(text(.integer(-3)) == "-3")
        #expect(text(.float(1.5)) == "1.500000")
        #expect(text(.string("text")) == "text")
        #expect(text(.object(PapyrusObjectHandle(9))) == "<9>")
        let words = PapyrusArray(elementType: .string, elements: [.string("a"), .string("b")])
        #expect(text(.array(words)) == "[\"a\", \"b\"]")
        let long = PapyrusArray(
            elementType: .integer, elements: Array(repeating: .integer(1_000_000_000), count: 128)
        )
        #expect(text(.array(long)).count == 1023)
        #expect(text(.array(long)).hasSuffix("..."))
    }

    @Test func anObjectIsNoNumber() {
        #expect(throws: PapyrusCoercionError.self) {
            try coercion.toInteger(.object(PapyrusObjectHandle(1)))
        }
        #expect(throws: PapyrusCoercionError.self) {
            try coercion.toFloat(.object(PapyrusObjectHandle(1)))
        }
    }

    private func text(_ value: PapyrusValue) -> String {
        coercion.toString(value) { "<\($0.rawValue)>" }
    }
}
