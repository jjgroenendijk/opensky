// Comparisons, casts, None, and arrays by docs/skyrim/scripting/papyrus-values.md.

import Foundation
@testable import OpenSkyFormatsPEX
import OpenSkyFormatsTesting
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
@testable import OpenSkyScriptingInterface
import Testing

@MainActor
struct PapyrusValueRulesTests {
    typealias Support = PapyrusTestSupport
    private typealias Run = (value: PapyrusValue?, log: [String])

    @Test func floatsCompareWithAFixedEpsilon() {
        #expect(compares(.compareEqual, .float(0.00005), .float(0)))
        #expect(!compares(.compareGreater, .float(0.00005), .float(0)))
        #expect(compares(.compareLessOrEqual, .float(0.00005), .float(0)))
        #expect(!compares(.compareEqual, .float(0.001), .float(0)))
        #expect(compares(.compareLess, .float(0), .float(0.001)))
        #expect(compares(.compareGreaterOrEqual, .float(1), .float(0)))
        #expect(compares(.compareEqual, .float(.nan), .float(3)))
        #expect(compares(.compareEqual, .float(.infinity), .float(.infinity)))
    }

    @Test func integersCompareByAWrappingDifference() {
        #expect(!compares(.compareLess, .integer(.min), .integer(1)))
        #expect(compares(.compareLess, .integer(-5), .integer(1)))
    }

    @Test func stringsIgnoreTheCaseOfASCIILettersOnly() {
        #expect(compares(.compareEqual, .string("Hello"), .string("hELLO")))
        #expect(!compares(.compareEqual, .string("É"), .string("é")))
        #expect(compares(.compareLess, .string("Apple"), .string("banana")))
        #expect(compares(.compareGreater, .string("b"), .string("ABC")))
        #expect(!compares(.compareEqual, .string("a"), .string("ab")))
    }

    @Test func anOrderWithAPlainNoneIsFalse() {
        for opcode in [PexOpcode.compareLess, .compareLessOrEqual, .compareGreater] {
            let run = compare(opcode, .null, .integer(1))
            #expect(run.value == .boolean(false))
            #expect(run.log.isEmpty)
        }
        #expect(!compares(.compareEqual, .identifier("self"), .null))
        #expect(compares(.compareEqual, .null, .null))
    }

    @Test func valuesWithoutAnOrderLogAnError() {
        #expect(compare(.compareLess, .identifier("values"), .identifier("values")).log
            == ["error: Arrays cannot be less than another"])
        #expect(compare(.compareGreater, .boolean(true), .boolean(false)).log
            == ["error: Boolean values cannot be greater than another"])
        #expect(compare(.compareLess, .identifier("self"), .identifier("self")).log
            == ["error: Object values cannot be less than another"])
        #expect(compare(.compareLess, .identifier("self"), .identifier("nobody")).log
            == ["error: Object values cannot be less than another"])
        let mixed = ["error: Cannot compare non-identical types"]
        #expect(compare(.compareEqual, .integer(1), .float(1)).log == mixed)
        #expect(compare(.compareLess, .integer(1), .float(1)).log == mixed)
    }

    @Test func arraysCompareByContent() {
        let fill = [
            op(.arrayCreate, .identifier("values"), .integer(2)),
            op(.arrayCreate, .identifier("others"), .integer(2)),
            op(.compareEqual, .identifier("result"), .identifier("values"), .identifier("others"))
        ]
        #expect(run(fill).value == .boolean(true))
        let changed = Array(fill.dropLast()) + [
            op(.arraySetElement, .identifier("others"), .integer(1), .integer(5)), fill[2]
        ]
        #expect(run(changed).value == .boolean(false))
        #expect(compares(.compareEqual, .identifier("values"), .identifier("others")))
        let shorter = [fill[0], fill[2]]
        #expect(run(shorter).value == .boolean(false))
    }

    @Test func aDivisionByNothingLeavesTheTarget() {
        let cases: [(PexOpcode, divisor: PexValue)] = [
            (.integerDivide, .integer(0)), (.integerModulo, .integer(0)),
            (.floatDivide, .float(0.00005)), (.floatDivide, .float(.nan))
        ]
        for (opcode, right) in cases {
            let target = opcode == .floatDivide ? "fraction" : "number"
            let left: PexValue = target == "number" ? .integer(5) : .float(1)
            let kept: PexValue = target == "number" ? .integer(7) : .float(7)
            let result = run([
                op(.assign, .identifier(target), kept),
                op(opcode, .identifier(target), left, right)
            ], returning: target)
            #expect(result.value == (target == "number" ? .integer(7) : .float(7)))
            #expect(result.log == ["error: Cannot divide by zero"])
        }
    }

    @Test func anArrayHoldsOneToOneHundredTwentyEightElements() {
        #expect(lengthLog(0) == ["error: Array size of 0 must be greater then 0"])
        #expect(lengthLog(129)
            == ["error: Array size of 129 is too large, must be 128 or smaller"])
        #expect(lengthLog(128).isEmpty)
    }

    @Test func anIndexOutOfRangeChangesNothing() {
        let result = run([
            op(.arrayCreate, .identifier("values"), .integer(4)),
            op(.assign, .identifier("number"), .integer(3)),
            op(.arraySetElement, .identifier("values"), .integer(-1), .integer(5)),
            op(.arrayGetElement, .identifier("number"), .identifier("values"), .integer(7))
        ], returning: "number")
        #expect(result.value == .integer(3))
        #expect(result.log == [
            "error: Array index -1 is out of range (0-3)",
            "error: Array index 7 is out of range (0-3)"
        ])
    }

    @Test func aSearchStartsInsideTheArray() {
        #expect(search(.arrayFindElement, start: 0).value == .integer(0))
        #expect(search(.arrayReverseFindElement, start: -1).value == .integer(3))
        #expect(search(.arrayReverseFindElement, start: 1).value == .integer(1))
        for start: Int32 in [-1, 4] {
            let forward = search(.arrayFindElement, start: start)
            #expect(forward.value == .integer(-1))
            #expect(forward.log == ["error: Array start index \(start) is out of range (0-3)"])
        }
        for start: Int32 in [-2, 9] {
            let backward = search(.arrayReverseFindElement, start: start)
            #expect(backward.value == .integer(-1))
            #expect(backward.log == ["error: Array start index \(start) is out of range (-1-3)"])
        }
        let wrong = search(.arrayFindElement, start: 0, needle: .string("0"))
        #expect(wrong.value == .integer(9))
        #expect(wrong.log == [
            "error: Type of element to find doesn't match array element type"
        ])
        #expect(search(.arrayFindElement, start: 0, needle: .integer(6)).value == .integer(-1))
    }

    @Test func aCastToTextShowsTheObject() {
        #expect(castText("self") == .string("[ValueScript <>]"))
        #expect(castText("values") == .string("[]"))
        #expect(castText("nobody") == .string("None"))
    }

    @Test func anImpossibleCastLeavesNone() {
        let result = run([
            op(.assign, .identifier("number"), .integer(3)),
            op(.cast, .identifier("number"), .identifier("self")),
            op(.compareEqual, .identifier("result"), .identifier("number"), .null)
        ])
        #expect(result.value == .boolean(true))
        #expect(result.log == ["error: Cannot cast from Object to Int"])
    }

    @Test func noneInANumberStoresTheDefault() {
        let result = run([
            op(.assign, .identifier("number"), .integer(3)),
            op(.assign, .identifier("number"), .null)
        ], returning: "number")
        #expect(result.value == .integer(0))
        #expect(result.log == [
            "warning: Assigning None to a non-object variable named \"number\""
        ])
    }

    // MARK: Fixtures

    private func compares(_ opcode: PexOpcode, _ left: PexValue, _ right: PexValue) -> Bool {
        compare(opcode, left, right).value == .boolean(true)
    }

    private func compare(_ opcode: PexOpcode, _ left: PexValue, _ right: PexValue) -> Run {
        run([op(opcode, .identifier("result"), left, right)])
    }

    private func lengthLog(_ length: Int32) -> [String] {
        run([op(.arrayCreate, .identifier("values"), .integer(length))]).log
    }

    /// Searches four zeros, with 9 in the target.
    private func search(
        _ opcode: PexOpcode, start: Int32, needle: PexValue = .integer(0)
    ) -> Run {
        run([
            op(.arrayCreate, .identifier("values"), .integer(4)),
            op(.assign, .identifier("number"), .integer(9)),
            op(opcode, .identifier("number"), .identifier("values"), needle, .integer(start))
        ], returning: "number")
    }

    private func castText(_ name: String) -> PapyrusValue? {
        run([op(.cast, .identifier("text"), .identifier(name))], returning: "text").value
    }

    private func run(_ instructions: [PexInstruction], returning name: String = "result") -> Run {
        let locals = [
            ("result", "Bool"), ("number", "Int"), ("fraction", "Float"), ("text", "String"),
            ("values", "Int[]"), ("others", "Int[]"), ("nobody", "Form")
        ]
        let function = PexFixture.runtimeFunction(
            returnType: "Int",
            locals: locals.map { PexTypedName(name: $0.0, typeName: $0.1) },
            instructions: instructions + [op(.returnValue, .identifier(name))]
        )
        let script = PexFixture.runtimeObject(
            name: "ValueScript", states: [Support.state(functions: [("Run", function)])]
        )
        let (runtime, handle) = Support.runtime(objects: [script])
        let value = Support.value(runtime.invoke("Run", on: handle))
        return (value, runtime.scriptLog.lines.messages)
    }

    private func op(_ opcode: PexOpcode, _ operands: PexValue...) -> PexInstruction {
        PexInstruction(opcode: opcode, operands: operands)
    }
}
