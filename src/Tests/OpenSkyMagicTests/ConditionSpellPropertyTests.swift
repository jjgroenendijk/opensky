// The spell-property condition functions over the synthetic spellbook: the readied
// spell's keywords, the evaluated spell's school, and the one-hand, no-ward answers.

import Foundation
@testable import OpenSkyConditions
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyMagicInterface
import OpenSkyWorldState
import Testing

@MainActor
struct ConditionSpellPropertyTests {
    private static let subject = ConditionEvaluatorFixture
        .key(ConditionEvaluatorFixture.subjectFormID)
    private static let keyword = SpellbookFixture.restorationKeyword

    private static func evaluate(
        _ function: UInt16, equals value: Float,
        parameter1: UInt32 = 0, parameter2: UInt32 = 0,
        evaluating spell: UInt32? = nil,
        potionKeywords: Set<ReferenceKey>? = nil,
        wardState: Int32 = 0
    ) throws -> ConditionOutcome {
        let index = try SpellbookFixture.index()
        let effects = SpellbookFixture.effectStore(index: index)
        let spells = SpellStore(index: index, effects: effects)
        var context = try ConditionEvaluatorFixture.populatedContext()
        // The fixture places its subject as an object, and these functions ask an actor.
        context.references = RuntimeReferenceIndex(entries: [])
        var state = MagicConditionState(
            knownSpells: [SpellbookFixture.key(SpellbookFixture.Spell.fastHealing)],
            handSpells: [.right: SpellbookFixture.key(SpellbookFixture.Spell.fastHealing)]
        )
        state.wardState = wardState
        context.magic = MagicConditionResolution(
            spells: spells, effects: effects, sourcePlugin: SpellbookFixture.pluginName,
            states: [subject: state]
        )
        context[resolution: SpellEvaluationResolution.self] = SpellEvaluationResolution(
            spell: spell.flatMap { spells.spell(key: SpellbookFixture.key($0)) },
            potionKeywords: potionKeywords
        )
        var registry = ConditionFunctionRegistry()
        ConditionFunctionsMagic.installMagic(&registry)
        var evaluator = ConditionEvaluator(context: context.using(registry))
        return try evaluator.evaluate(ConditionEvaluatorFixture.condition(
            comparisonValue: value.bitPattern, functionIndex: function,
            parameter1: parameter1, parameter2: parameter2
        ))
    }

    /// The left hand, the voice, and the instant source hold no chosen spell here.
    @Test func theCurrentSpellIsTheOneInItsOwnSource() throws {
        let healing = SpellbookFixture.Spell.fastHealing
        let bolt = SpellbookFixture.Spell.firebolt
        #expect(try Self.evaluate(595, equals: 1, parameter1: healing, parameter2: 1) == .true)
        #expect(try Self.evaluate(595, equals: 0, parameter1: bolt, parameter2: 1) == .true)
        for source: UInt32 in [0, 2, 3, 9] {
            #expect(try Self
                .evaluate(595, equals: 0, parameter1: healing, parameter2: source) == .true)
        }
    }

    @Test func readiedSpellKeywordComesFromItsEffects() throws {
        #expect(try Self.evaluate(596, equals: 1, parameter1: 1, parameter2: Self.keyword) == .true)
        #expect(try Self.evaluate(596, equals: 0, parameter1: 0, parameter2: Self.keyword) == .true)
    }

    @Test func evaluatedSpellAnswersKeywordAndSchool() throws {
        let healing = SpellbookFixture.Spell.fastHealing
        let bolt = SpellbookFixture.Spell.firebolt
        #expect(try Self
            .evaluate(693, equals: 1, parameter1: Self.keyword, evaluating: healing) == .true)
        #expect(try Self
            .evaluate(693, equals: 0, parameter1: Self.keyword, evaluating: bolt) == .true)
        #expect(try Self.evaluate(696, equals: 1, parameter1: 20, evaluating: bolt) == .true)
        #expect(try Self.evaluate(693, equals: 0, parameter1: Self.keyword).failures
            == [.unavailableMagic(.equippedSpell)])
    }

    @Test func aDrunkPotionAnswersKeywordFromItsEffects() throws {
        let restoration = SpellbookFixture.key(Self.keyword)
        #expect(try Self.evaluate(
            693, equals: 1, parameter1: Self.keyword, potionKeywords: [restoration]
        ) == .true)
        #expect(try Self.evaluate(693, equals: 0, parameter1: Self.keyword, potionKeywords: [])
            == .true)
    }

    @Test func singleHandAndNoWard() throws {
        #expect(try Self.evaluate(627, equals: 0) == .true)
        #expect(try Self.evaluate(602, equals: 1, parameter1: 0) == .true)
        #expect(try Self.evaluate(602, equals: 0, parameter1: 1) == .true)
    }

    /// `IsWardState` compares its parameter with the state the session publishes.
    @Test func aHeldWardAnswersItsState() throws {
        #expect(try Self.evaluate(602, equals: 1, parameter1: 1, wardState: 1) == .true)
        #expect(try Self.evaluate(602, equals: 0, parameter1: 0, wardState: 2) == .true)
        #expect(try Self.evaluate(602, equals: 1, parameter1: 2, wardState: 2) == .true)
    }

    @Test func alchemyNeedsAnAlchemyEvaluation() throws {
        #expect(try Self.evaluate(500, equals: 0).failures == [.unavailableData(.alchemy)])
    }
}
