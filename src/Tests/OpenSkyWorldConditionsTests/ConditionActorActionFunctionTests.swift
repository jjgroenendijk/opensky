// The combat-action condition functions through the real evaluator: each reads
// `ActorActionFacts`, and an actor with no observed action fails with a reason.

import Foundation
@testable import OpenSkyActorsInterface
@testable import OpenSkyConditions
import OpenSkyFeaturesTesting
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyWorldConditions
import Testing

struct ConditionActorActionFunctionTests {
    private static let subject = ConditionEvaluatorFixture
        .key(ConditionEvaluatorFixture.subjectFormID)

    private static func value(
        _ function: UInt16, equals value: Float, action: ActorActionFacts?
    ) throws -> ConditionOutcome {
        var state = ActorConditionState(
            current: ActorValues(repeating: 100), maximums: ActorValues(repeating: 100),
            weaponDrawState: .drawn
        )
        state.action = action
        var context = try ConditionEvaluatorFixture.populatedContext()
        context.actors = ActorStateResolution(states: [subject: state])
        var evaluator = ConditionEvaluator(context: context.using(.standard))
        return try evaluator.evaluate(ConditionEvaluatorFixture.comparing(
            functionIndex: function, 0, value
        ))
    }

    @Test func aSwingIsAnAttackInTheSwingState() throws {
        let swing = ActorActionFacts(attackState: .swing)
        #expect(try Self.value(672, equals: 1, action: swing) == .true)
        #expect(try Self.value(574, equals: 2, action: swing) == .true)
        #expect(try Self.value(673, equals: 0, action: swing) == .true)
        #expect(try Self.value(672, equals: 0, action: .still) == .true)
    }

    @Test func fistsOutReadOneAndAWeaponTwo() {
        func value(_ draw: WeaponDrawState, holdsWeapon: Bool?) -> Float? {
            var state = ActorConditionState(
                current: ActorValues(repeating: 100), maximums: ActorValues(repeating: 100),
                weaponDrawState: draw
            )
            state.holdsWeapon = holdsWeapon
            return state.weaponOutValue
        }
        #expect(value(.drawn, holdsWeapon: false) == 1)
        #expect(value(.drawn, holdsWeapon: true) == 2)
        #expect(value(.drawn, holdsWeapon: nil) == 2)
        #expect(value(.sheathed, holdsWeapon: true) == 0)
    }

    @Test func guardStaggerAndFleeAreReadFromTheFacts() throws {
        let guarding = ActorActionFacts(isBlocking: true)
        #expect(try Self.value(569, equals: 1, action: guarding) == .true)
        #expect(try Self.value(0, equals: 1, action: guarding) == .true)
        #expect(try Self
            .value(701, equals: 1, action: ActorActionFacts(isStaggered: true)) == .true)
        #expect(try Self.value(329, equals: 1, action: ActorActionFacts(isFleeing: true)) == .true)
        #expect(try Self.value(702, equals: 0, action: .still) == .true)
        #expect(try Self.value(725, equals: 0, action: .still) == .true)
    }

    /// `IsAttackType` names a keyword; the attack in progress carries its editor ID.
    @Test func theAttackTypeMatchesTheKeywordByEditorID() throws {
        let file = try KeywordFixture.plugin(keywords: [
            KeywordFixture.recordBytes(formID: 0x914E8, editorID: "PowerAttackTypeSide")
        ])
        var sideways = ActorActionFacts(attackState: .swing)
        sideways.attackTypeKeyword = "PowerAttackTypeSide"
        var outcomes: [ConditionOutcome] = []
        for action in [sideways, ActorActionFacts(attackState: .swing)] {
            var state = ActorConditionState(
                current: ActorValues(repeating: 100), maximums: ActorValues(repeating: 100)
            )
            state.action = action
            var context = try ConditionEvaluatorFixture.populatedContext()
            context.actors = ActorStateResolution(states: [Self.subject: state])
            context.data = ConditionDataResolution(
                keywords: KeywordStore(plugins: [("Skyrim.esm", file)]), sourcePlugin: "Skyrim.esm"
            )
            var evaluator = ConditionEvaluator(context: context.using(.standard))
            try outcomes.append(evaluator.evaluate(ConditionEvaluatorFixture.comparing(
                functionIndex: 697, 0, 1, parameter1: 0x914E8
            )))
        }
        #expect(outcomes == [.true, .false])
    }

    /// An NPC's race attack carries its `ATKD` keyword as a form; it matches the same keyword.
    @Test func aRaceAttackMatchesItsKeywordForm() throws {
        let file = try KeywordFixture.plugin(keywords: [
            KeywordFixture.recordBytes(formID: 0x914E8, editorID: "PowerAttackTypeSide")
        ])
        var action = ActorActionFacts(attackState: .swing)
        action.attackType = FormID(0x914E8)
        var state = ActorConditionState(
            current: ActorValues(repeating: 100), maximums: ActorValues(repeating: 100)
        )
        state.action = action
        var context = try ConditionEvaluatorFixture.populatedContext()
        context.actors = ActorStateResolution(states: [Self.subject: state])
        context.data = ConditionDataResolution(
            keywords: KeywordStore(plugins: [("Skyrim.esm", file)]), sourcePlugin: "Skyrim.esm"
        )
        var evaluator = ConditionEvaluator(context: context.using(.standard))
        #expect(try evaluator.evaluate(ConditionEvaluatorFixture.comparing(
            functionIndex: 697, 0, 1, parameter1: 0x914E8
        )) == .true)
    }

    @Test func anUnobservedActionFailsWithAReason() throws {
        #expect(try Self.value(569, equals: 0, action: nil).failures == [.unavailableActorState])
    }

    @Test func aDrawnWeaponIsWeaponOrMagicOut() throws {
        #expect(try Self.value(101, equals: 1, action: .still) == .true)
    }

    @Test func theCombatTargetIsReadThroughTheRunOn() throws {
        let target = ConditionEvaluatorFixture.key(ConditionEvaluatorFixture.targetFormID)
        let file = try KeywordFixture.plugin(keywords: [
            KeywordFixture.recordBytes(formID: 0x35D59, editorID: "ActorTypeDragon")
        ])
        let health = ActorValues(repeating: 100)
        var fighter = ActorConditionState(current: health, maximums: health)
        fighter.combatTarget = target
        var dragon = ActorConditionState(current: health, maximums: health)
        dragon.raceKeywords = [FormID(0x35D59)]
        var context = try ConditionEvaluatorFixture.populatedContext()
        context.actors = ActorStateResolution(states: [Self.subject: fighter, target: dragon])
        context.data = ConditionDataResolution(
            keywords: KeywordStore(plugins: [("Skyrim.esm", file)]), sourcePlugin: "Skyrim.esm"
        )
        var evaluator = ConditionEvaluator(context: context.using(.standard))
        let targetID = ConditionEvaluatorFixture.targetFormID
        #expect(try evaluator.evaluate(ConditionEvaluatorFixture.comparing(
            functionIndex: 513, 0, 1, parameter1: targetID
        )) == .true)
        #expect(try evaluator.evaluate(ConditionEvaluatorFixture.comparing(
            functionIndex: 707, 0, 1, parameter1: 0x35D59
        )) == .true)
    }

    @Test func hasKeywordOnAnActorAlsoTestsItsRace() throws {
        let file = try KeywordFixture.plugin(keywords: [
            KeywordFixture.recordBytes(formID: 0x13794, editorID: "ActorTypeNPC"),
            KeywordFixture.recordBytes(formID: 0x35D59, editorID: "ActorTypeDragon")
        ])
        let health = ActorValues(repeating: 100)
        var human = ActorConditionState(current: health, maximums: health)
        human.raceKeywords = [FormID(0x13794)]
        var context = try ConditionEvaluatorFixture.populatedContext()
        context.actors = ActorStateResolution(states: [Self.subject: human])
        context.data = ConditionDataResolution(
            keywords: KeywordStore(plugins: [("Skyrim.esm", file)]), sourcePlugin: "Skyrim.esm"
        )
        var evaluator = ConditionEvaluator(context: context.using(.standard))
        #expect(try evaluator.evaluate(ConditionEvaluatorFixture.comparing(
            functionIndex: 560, 0, 1, parameter1: 0x13794
        )) == .true)
        #expect(try evaluator.evaluate(ConditionEvaluatorFixture.comparing(
            functionIndex: 560, 0, 1, parameter1: 0x35D59
        )) != .true)
    }

    @Test func anNPCHoldsItsWeaponWhileItFights() {
        #expect(WeaponDrawState.ofNPC(.fighting) == .drawn)
        #expect(WeaponDrawState.ofNPC(.searching) == .drawn)
        #expect(WeaponDrawState.ofNPC(.notFighting) == .sheathed)
    }

    @Test func anNPCTakesHalfASecondToDrawAndToSheathe() {
        var draw = NPCWeaponDraw()
        draw.advance(wantsDrawn: false, by: 1)
        #expect(draw.state == .sheathed)
        draw.advance(wantsDrawn: true, by: 0.1)
        #expect(draw.state == .drawing && !draw.state.isWeaponInHand)
        draw.advance(wantsDrawn: true, by: 0.3)
        #expect(draw.state == .drawing)
        draw.advance(wantsDrawn: true, by: 0.3)
        #expect(draw.state == .drawn)
        draw.advance(wantsDrawn: false, by: 0.1)
        #expect(draw.state == .sheathing && draw.state.isWeaponInHand)
        draw.advance(wantsDrawn: false, by: 0.6)
        #expect(draw.state == .sheathed)
    }

    @Test func aDrawOrASheatheThatIsCalledOffGoesBack() {
        var draw = NPCWeaponDraw()
        draw.advance(wantsDrawn: true, by: 0.1)
        draw.advance(wantsDrawn: false, by: 0.1)
        #expect(draw.state == .sheathed)
        draw.advance(wantsDrawn: true, by: 0.1)
        draw.advance(wantsDrawn: true, by: 1)
        draw.advance(wantsDrawn: false, by: 0.1)
        draw.advance(wantsDrawn: true, by: 0.1)
        #expect(draw.state == .drawn)
    }
}
