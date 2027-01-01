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
        // The fixture places the subject as an object, and an object has no knock state.
        #expect(try Self.value(725, equals: -1, action: .still) == .true)
    }

    /// An attack without race attack data has no type.
    @Test func anAttackWithoutATypeMatchesNoKeyword() throws {
        let file = try KeywordFixture.plugin(keywords: [
            KeywordFixture.recordBytes(formID: 0x914E8, editorID: "PowerAttackTypeSide")
        ])
        var sideways = ActorActionFacts(attackState: .swing)
        sideways.attackType = FormID(0x914E8)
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

    /// A race attack carries its `ATKD` keyword as a form; it matches the same keyword.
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
        fighter.combatTargets = [target]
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

    /// The first target has no such keyword; another one of the group has it.
    @Test func anyTargetOfTheGroupGivesTheKeyword() throws {
        let file = try KeywordFixture.plugin(keywords: [
            KeywordFixture.recordBytes(formID: 0x35D59, editorID: "ActorTypeDragon")
        ])
        let keys = [UInt32(0xA1), 0xA2].map { ConditionEvaluatorFixture.key($0) }
        let health = ActorValues(repeating: 100)
        var fighter = ActorConditionState(current: health, maximums: health)
        fighter.combatTarget = keys[0]
        fighter.combatTargets = Set(keys)
        var human = ActorConditionState(current: health, maximums: health)
        human.raceKeywords = []
        var dragon = human
        dragon.actorKeywords = [FormID(0x35D59)]
        var context = try ConditionEvaluatorFixture.populatedContext()
        context.data = ConditionDataResolution(
            keywords: KeywordStore(plugins: [("Skyrim.esm", file)]), sourcePlugin: "Skyrim.esm"
        )
        for (second, expected) in [(dragon, true), (human, false)] {
            context.actors = ActorStateResolution(
                states: [Self.subject: fighter, keys[0]: human, keys[1]: second]
            )
            var evaluator = ConditionEvaluator(context: context.using(.standard))
            #expect(try evaluator.evaluate(ConditionEvaluatorFixture.comparing(
                functionIndex: 707, 0, 1, parameter1: 0x35D59
            )).isTrue == expected)
        }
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

    @Test func theMarksOfTheClipsEndADrawAndASheathe() {
        var draw = NPCWeaponDraw()
        let asked1 = draw.advance(wantsDrawn: false, clip: .playing)
        #expect(!asked1)
        #expect(draw.state == .sheathed)
        let asked2 = draw.advance(wantsDrawn: true, clip: .playing)
        #expect(asked2, "the graph is asked")
        #expect(draw.state == .drawing && !draw.state.isWeaponInHand)
        let asked3 = draw.advance(wantsDrawn: true, clip: .playing)
        #expect(!asked3)
        let asked4 = draw.advance(wantsDrawn: true, clip: .refused)
        #expect(asked4, "and asked again")
        draw.hear("weaponDraw")
        let asked5 = draw.advance(wantsDrawn: true, clip: .playing)
        #expect(!asked5)
        #expect(draw.state == .drawn)
        let asked6 = draw.advance(wantsDrawn: false, clip: .playing)
        #expect(asked6)
        #expect(draw.state == .sheathing && draw.state.isWeaponInHand)
        draw.hear("BeginWeaponSheathe")
        let asked7 = draw.advance(wantsDrawn: false, clip: .playing)
        #expect(!asked7)
        #expect(draw.state == .sheathed)
    }

    @Test func aDrawThatIsCalledOffTurnsIntoASheathe() {
        var draw = NPCWeaponDraw()
        _ = draw.advance(wantsDrawn: true, clip: .playing)
        let asked8 = draw.advance(wantsDrawn: false, clip: .playing)
        #expect(asked8)
        #expect(draw.state == .sheathing)
        let asked9 = draw.advance(wantsDrawn: true, clip: .playing)
        #expect(asked9)
        #expect(draw.state == .drawing)
        _ = draw.advance(wantsDrawn: true, clip: .missing)
        #expect(draw.state == .drawn, "a graph without the clip has nothing to wait for")
    }

    /// A new graph puts the weapon away in its first update, so the actor must draw again.
    @Test func aGraphThatPutsTheWeaponAwayIsAskedToDrawAgain() {
        var draw = NPCWeaponDraw()
        _ = draw.advance(wantsDrawn: true, clip: .missing)
        _ = draw.advance(wantsDrawn: true, clip: .missing)
        #expect(draw.state == .drawn)
        draw.hear("weaponSheathe")
        #expect(draw.state == .sheathed)
        let asks = draw.advance(wantsDrawn: true, clip: .playing)
        #expect(asks)
        #expect(draw.state == .drawing)
        _ = draw.advance(wantsDrawn: false, clip: .playing)
        draw.hear("weaponSheathe")
        _ = draw.advance(wantsDrawn: false, clip: .playing)
        #expect(draw.state == .sheathed)
    }
}
