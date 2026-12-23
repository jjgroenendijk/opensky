// An OR block stops at its first true condition, which a random draw makes visible
// (docs/skyrim/scripting/conditions.md#or-grouping).

@testable import OpenSkyConditions
import OpenSkyFeaturesTesting
import OpenSkyFormatsESM
import OpenSkyWorldConditions
import Testing

struct ConditionOrBlockTests {
    private static let seed: UInt64 = 1234

    /// `GetGlobalValue(Flag)`, which is 1, then a draw that never holds, in one block.
    private static func block(startsTrue: Bool) throws -> [Condition] {
        try [
            ConditionEvaluatorFixture.condition(
                flags: 0x01, comparisonValue: (startsTrue ? Float(1) : 0).bitPattern,
                functionIndex: 74, parameter1: ConditionEvaluatorFixture.flagFormID
            ),
            ConditionEvaluatorFixture.comparing(functionIndex: 77, 4, 0)
        ]
    }

    private static func evaluator() throws -> ConditionEvaluator {
        try ConditionEvaluator(
            context: ConditionContext(
                globals: ConditionEvaluatorFixture.standardGlobals(),
                random: ConditionRandom(seed: seed)
            ).using(.standard)
        )
    }

    @Test func aTrueConditionEndsItsBlockWithoutADraw() throws {
        var evaluator = try Self.evaluator()
        let outcome = try evaluator.evaluate(Self.block(startsTrue: true))
        #expect(outcome.isTrue)
        #expect(evaluator.context.random == ConditionRandom(seed: Self.seed))
        let failure = try evaluator.firstFailure(in: Self.block(startsTrue: true))
        #expect(failure == nil)
        #expect(evaluator.context.random == ConditionRandom(seed: Self.seed))
    }

    @Test func aFalseConditionLetsTheBlockGoOn() throws {
        var evaluator = try Self.evaluator()
        let outcome = try evaluator.evaluate(Self.block(startsTrue: false))
        #expect(!outcome.isTrue)
        #expect(evaluator.context.random != ConditionRandom(seed: Self.seed))
    }

    /// The block after a decided one still runs.
    @Test func theNextBlockStillCounts() throws {
        var evaluator = try Self.evaluator()
        let list = try Self.block(startsTrue: true)
            + [ConditionEvaluatorFixture.comparing(functionIndex: 77, 4, 0)]
        let outcome = evaluator.evaluate(list)
        #expect(!outcome.isTrue)
    }
}
