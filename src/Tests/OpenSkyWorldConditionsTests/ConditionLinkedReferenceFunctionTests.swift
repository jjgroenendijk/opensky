// HasLinkedRef, IsLinkedTo, and HasRefType over a REFR built in code. Links and
// ref types are FormIDs of the reference's plugin, resolved to keys first.

import Foundation
@testable import OpenSkyConditions
import OpenSkyFeaturesTesting
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyWorldConditions
@testable import OpenSkyWorldState
import Testing

struct ConditionLinkedReferenceFunctionTests {
    private static let keyword: UInt32 = 0x10
    private static let refType: UInt32 = 0x12
    private static let linker: UInt32 = 0x50
    private static let linked: UInt32 = 0x51
    private static let other: UInt32 = 0x52

    private static func context() throws -> ConditionContext {
        let file = try ESMFile(data: ESMFixture.tes4() + ESMFixture.topGroup(
            "KYWD", contents: KeywordFixture.recordBytes(formID: keyword, editorID: "LinkTag")
        ))
        let index = RecordIndex(plugins: [("Test.esm", file)], recordTypes: ["KYWD"])
        let fields = ESMFixture.field("NAME", ESMFixture.words([0x40]))
            + ESMFixture.field("DATA", Data(count: 24))
            + ESMFixture.field("XLKR", ESMFixture.words([keyword, linked]))
            + ESMFixture.field("XLKR", ESMFixture.words([other]))
            + ESMFixture.field("XLRT", ESMFixture.words([refType]))
        let record = try ESMFixture.parseRecord(
            ESMFixture.record("REFR", formID: linker, data: fields)
        )
        let key = ConditionEvaluatorFixture.key(linker, plugin: "test.esm")
        var context = ConditionContext()
        context.references = try RuntimeReferenceIndex(entries: [RuntimeReferenceEntry(
            key: key, formID: FormID(linker), isPersistent: true,
            record: .reference(PlacedReference(record: record))
        )])
        context.subject = key
        context.data = ConditionDataResolution(
            keywords: KeywordStore(index: index), sourcePlugin: "Test.esm"
        )
        return context
    }

    private static func evaluate(
        _ function: UInt16,
        equals value: Float,
        _ parameter1: UInt32,
        _ parameter2: UInt32 = 0
    ) throws -> ConditionOutcome {
        var evaluator = try ConditionEvaluator(context: context().using(.standard))
        return try evaluator.evaluate(ConditionEvaluatorFixture.condition(
            comparisonValue: value.bitPattern, functionIndex: function,
            parameter1: parameter1, parameter2: parameter2
        ))
    }

    @Test func hasLinkedRefMatchesTheKeyword() throws {
        #expect(try Self.evaluate(362, equals: 1, Self.keyword) == .true)
        #expect(try Self.evaluate(362, equals: 1, 0) == .true)
        #expect(try Self.evaluate(362, equals: 0, 0x0FFF) == .true)
    }

    @Test func isLinkedToMatchesTheReferenceUnderTheKeyword() throws {
        #expect(try Self.evaluate(650, equals: 1, Self.linked, Self.keyword) == .true)
        #expect(try Self.evaluate(650, equals: 0, Self.linked) == .true)
        #expect(try Self.evaluate(650, equals: 1, Self.other) == .true)
    }

    /// Alias 0 is an alias, not "no reference". A null parameter means the other reference,
    /// and only without one the question is whether there is no link.
    @Test(arguments: [
        (UInt8(0x02), UInt32(0), true, UInt32?.none), (0x02, keyword, false, nil),
        (0, 0, true, other), (0, 0, false, linked), (0, keyword, true, linked),
        (0, 0, false, nil), (0, 0x0FFF, true, nil)
    ])
    func isLinkedToReadsAliasZeroAndTheOtherReference(
        flags: UInt8, tag: UInt32, holds: Bool, target: UInt32?
    ) throws {
        var context = try Self.context()
        context.target = target.map { ConditionEvaluatorFixture.key($0, plugin: "test.esm") }
        context.aliasQuest = FormID(0x99)
        context.aliasResolver = CreatedLinks(
            aliasZero: ConditionEvaluatorFixture.key(Self.other, plugin: "test.esm")
        )
        var evaluator = ConditionEvaluator(context: context.using(.standard))
        let outcome = try evaluator.evaluate(ConditionEvaluatorFixture.condition(
            flags: flags, comparisonValue: Float(1).bitPattern, functionIndex: 650,
            parameter1: 0, parameter2: tag
        ))
        #expect(outcome.isTrue == holds)
    }

    /// An empty alias means "no reference", so the answer is whether there is no such link.
    /// Without a quest the alias number stays, and only alias 0 means "no reference".
    @Test(arguments: [
        (true, UInt32(3), UInt32(0x0FFF), Float(1)), (true, 3, keyword, 0),
        (false, 3, 0x0FFF, 0), (false, 0, 0x0FFF, 1)
    ])
    func anEmptyAliasIsNoReference(
        hasQuest: Bool, alias: UInt32, tag: UInt32, answer: Float
    ) throws {
        var context = try Self.context()
        context.aliasQuest = hasQuest ? FormID(0x99) : nil
        context.aliasResolver = CreatedLinks()
        var evaluator = ConditionEvaluator(context: context.using(.standard))
        #expect(try evaluator.evaluate(ConditionEvaluatorFixture.condition(
            flags: 0x02, comparisonValue: answer.bitPattern, functionIndex: 650,
            parameter1: alias, parameter2: tag
        )) == .true)
    }

    @Test func aNullParameterOfGetIsReferenceIsTheOtherReference() throws {
        var context = try Self.context()
        context.target = context.subject
        var evaluator = ConditionEvaluator(context: context.using(.standard))
        #expect(try evaluator.evaluate(ConditionEvaluatorFixture.condition(
            comparisonValue: Float(1).bitPattern, functionIndex: 136, parameter1: 0
        )) == .true)
    }

    @Test func hasRefTypeReadsXLRT() throws {
        #expect(try Self.evaluate(561, equals: 1, Self.refType) == .true)
        #expect(try Self.evaluate(561, equals: 0, 0x13) == .true)
    }

    /// The link a quest alias made takes the place of the one without a keyword.
    @Test func theLinkOfACreatedObjectIsSeen() throws {
        var context = try Self.context()
        let anchor = ConditionEvaluatorFixture.key(Self.linked, plugin: "test.esm")
        context.aliasResolver = try CreatedLinks(links: [#require(context.subject): anchor])
        var evaluator = ConditionEvaluator(context: context.using(.standard))
        func holds(
            _ function: UInt16, _ value: Float, _ parameter1: UInt32, _ parameter2: UInt32 = 0,
            runOn: UInt32 = 0
        ) throws -> Bool {
            try evaluator.evaluate(ConditionEvaluatorFixture.condition(
                comparisonValue: value.bitPattern, functionIndex: function,
                parameter1: parameter1, parameter2: parameter2, runOn: runOn
            )).isTrue
        }
        #expect(try holds(650, 1, Self.linked))
        #expect(try holds(650, 0, Self.other))
        #expect(try holds(650, 1, Self.linked, Self.keyword), "a keyword still asks the record")
        #expect(try holds(362, 1, 0))
        // `GetIsReference` on the linked reference.
        #expect(try holds(136, 1, Self.linked, runOn: 4))
    }

    /// A link goes with its target, and then the reference has no link.
    @MainActor
    @Test func aLinkToADeletedReferenceIsGone() throws {
        var context = try Self.context()
        let store = WorldStateStore()
        store.set(
            ReferenceDeletionState.deleted,
            for: ConditionEvaluatorFixture.key(Self.other, plugin: "test.esm")
        )
        context.referenceEnable = ReferenceEnableResolution(snapshot: store.snapshot())
        var evaluator = ConditionEvaluator(context: context.using(.standard))
        func holds(
            _ function: UInt16, _ value: Float, _ parameter1: UInt32, _ parameter2: UInt32 = 0,
            runOn: UInt32 = 0
        ) throws -> Bool {
            try evaluator.evaluate(ConditionEvaluatorFixture.condition(
                comparisonValue: value.bitPattern, functionIndex: function,
                parameter1: parameter1, parameter2: parameter2, runOn: runOn
            )).isTrue
        }
        #expect(try holds(362, 0, 0))
        #expect(try holds(650, 0, Self.other))
        #expect(try !holds(136, 1, Self.other, runOn: 4))
        #expect(try holds(650, 1, Self.linked, Self.keyword), "the other target still exists")
    }

    @Test func theLinkedReferenceRunOnTakesTheLinkOfTheRecord() throws {
        var evaluator = try ConditionEvaluator(context: Self.context().using(.standard))
        let outcome = try evaluator.evaluate(ConditionEvaluatorFixture.condition(
            comparisonValue: Float(1).bitPattern, functionIndex: 136,
            parameter1: Self.other, runOn: 4
        ))
        #expect(outcome == .true)
    }
}

/// Alias answers with only the links of created objects.
nonisolated private struct CreatedLinks: ConditionAliasResolving {
    var links: [ReferenceKey: ReferenceKey] = [:]
    var aliasZero: ReferenceKey?

    func aliasID(named _: String, in _: FormID) -> UInt32? {
        nil
    }

    func reference(alias: UInt32, in _: FormID) -> ReferenceKey? {
        alias == 0 ? aliasZero : nil
    }

    func location(alias _: UInt32, in _: FormID) -> ResolvedFormID? {
        nil
    }

    func aliasGivesKeyword(_: ResolvedFormID, to _: ReferenceKey) -> Bool {
        false
    }

    func createdLink(of key: ReferenceKey) -> ReferenceKey? {
        links[key]
    }
}
