// Load, fight-group, speech-check, and menu condition functions through the real
// evaluator. Indices are raw (the Creation Kit adds 4096).

import Foundation
@testable import OpenSkyActorsInterface
@testable import OpenSkyConditions
import OpenSkyFeaturesTesting
import OpenSkyFormatsCore
import OpenSkyFormatsESM
@testable import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyWorldConditions
import OpenSkyWorldState
import Testing

struct ConditionActorSituationFunctionTests {
    private static let subject = ConditionEvaluatorFixture
        .key(ConditionEvaluatorFixture.subjectFormID)
    private static let target = ConditionEvaluatorFixture
        .key(ConditionEvaluatorFixture.targetFormID)

    private static func actor(
        level: Int = 1, values: [Int32: Float] = [:],
        activity: ActorCombatActivity = .notFighting
    ) -> ActorConditionState {
        let health = ActorValues(repeating: 100)
        return ActorConditionState(
            current: health, maximums: health, combatActivity: activity,
            generalBaseline: values, level: level
        )
    }

    private static func evaluate(
        _ function: UInt16, equals value: Float, parameter1: UInt32 = 0,
        _ change: (inout ConditionContext) -> Void
    ) throws -> ConditionOutcome {
        var context = try ConditionEvaluatorFixture.populatedContext()
        change(&context)
        var evaluator = ConditionEvaluator(context: context.using(.standard))
        return try evaluator.evaluate(ConditionEvaluatorFixture.condition(
            comparisonValue: value.bitPattern, functionIndex: function, parameter1: parameter1
        ))
    }

    @Test func overEncumbranceIsReadAndUnweighedFails() throws {
        var heavy = Self.actor()
        heavy.isOverEncumbered = true
        #expect(try Self.evaluate(734, equals: 1) {
            $0.actors = ActorStateResolution(states: [Self.subject: heavy])
        } == .true)
        #expect(try Self.evaluate(734, equals: 0) {
            $0.actors = ActorStateResolution(states: [Self.subject: Self.actor()])
        }.failures == [.unavailableActorState])
    }

    /// The placed subject is a REFR, and water hurts no object.
    @MainActor
    @Test func dangerousWaterAnswersForActorsOnly() throws {
        let water = ActorWaterResolution { _ in true }
        #expect(try Self.evaluate(332, equals: 0) {
            $0[resolution: ActorWaterResolution.self] = water
        } == .true)
        #expect(try Self.evaluate(332, equals: 1) {
            $0[resolution: ActorWaterResolution.self] = water
            $0.subject = .player
        } == .true)
        #expect(try Self.evaluate(332, equals: 1) { $0.subject = .player }
            .failures == [.unavailableActorState])
    }

    @Test func fightingNPCsShareOneGroup() throws {
        var fighting = Self.actor(activity: .fighting)
        fighting.groupMemberCount = 2
        #expect(try Self.evaluate(415, equals: 2) {
            $0.actors = ActorStateResolution(states: [Self.subject: fighting])
        } == .true)
        #expect(try Self.evaluate(415, equals: 0) {
            $0.actors = ActorStateResolution(states: [Self.subject: Self.actor()])
        } == .true)
    }

    @Test func anActorWithNoReactionReadsZero() throws {
        let set = { (context: inout ConditionContext) in
            context.actors = ActorStateResolution(states: [Self.subject: Self.actor()])
        }
        for function: UInt16 in [645, 288, 305, 274, 642] {
            #expect(try Self.evaluate(function, equals: 0, set) == .true)
        }
    }

    @Test func aBumpedActorReadsItsBumpAndAnotherActorDoesNot() throws {
        let set = { (context: inout ConditionContext) in
            context.actors = ActorStateResolution(
                states: [Self.subject: Self.actor(), Self.target: Self.actor()]
            )
            context[resolution: ReactionMomentResolution.self] = .bump(
                of: Self.subject, direction: 270, isSmall: true
            )
        }
        #expect(try Self.evaluate(305, equals: 14, set) == .true)
        #expect(try Self.evaluate(274, equals: 1, set) == .true)
        #expect(try Self.evaluate(642, equals: 270, set) == .true)
        #expect(try Self.evaluate(305, equals: 0) {
            set(&$0)
            $0[resolution: ReactionMomentResolution.self] = ReactionMomentResolution(
                actor: Self.target, action: .swing
            )
        } == .true)
    }

    @Test func theFriendlyHitsOfAnActorAreItsFriendHit() throws {
        var struck = Self.actor()
        struck.friendlyHits = 3
        #expect(try Self.evaluate(288, equals: 3) {
            $0.actors = ActorStateResolution(states: [Self.subject: struck])
        } == .true)
    }

    /// 0 is the left hand, 1 the right, and 2 the voice, which holds no item.
    @Test func theReplacedItemIsReadByHand() throws {
        var armed = Self.actor()
        var hands = ReplacedHandTypes()
        hands.note(left: .shield, right: .sword, isOut: true)
        hands.note(left: .shield, right: .bow, isOut: true)
        armed.action = .still
        armed.action?.replacedHands = hands
        let set = { (context: inout ConditionContext) in
            context.actors = ActorStateResolution(states: [Self.subject: armed])
            context.references = RuntimeReferenceIndex(entries: [])
        }
        #expect(try Self.evaluate(664, equals: 1, parameter1: 1, set) == .true)
        #expect(try Self.evaluate(664, equals: -1, parameter1: 0, set) == .true)
        #expect(try Self.evaluate(664, equals: -1, parameter1: 2, set) == .true)
        // The fixture places the subject as an object, which has no hands.
        #expect(try Self.evaluate(664, equals: 0, parameter1: 1) {
            $0.actors = ActorStateResolution(states: [Self.subject: armed])
        } == .true)
    }

    @Test func theUsedItemKindComesFromTheRecordType() {
        let kinds: [(FourCC, UInt32?)] = [
            ("ALCH", 17), ("INGR", 5), ("ACTI", 0), ("FURN", 22), ("SLGM", 97), ("QUST", nil)
        ]
        for (type, kind) in kinds {
            #expect(UsedItemResolution(item: Self.subject, recordType: type)?.type == kind)
            #expect(UsedItemResolution.kind(of: type) == kind)
        }
    }

    /// `EatingRoot` runs `GetIsUsedItemType` on the food, which is no actor.
    @Test func aUsedFoodReadsItsItemType() throws {
        let food = try #require(UsedItemResolution(item: Self.subject, recordType: "ALCH"))
        let uses = { (context: inout ConditionContext) in
            context[resolution: UsedItemResolution.self] = food
        }
        #expect(try Self.evaluate(247, equals: 1, parameter1: 17, uses) == .true)
        #expect(try Self.evaluate(247, equals: 0, parameter1: 16, uses) == .true)
    }

    @Test func anActorBelowItsRacesInjuredShareIsInjured() throws {
        var hurt = Self.actor()
        hurt.injuredHealthPercent = 0.35
        hurt.current.health = 30
        #expect(try Self.evaluate(645, equals: 1) {
            $0.actors = ActorStateResolution(states: [Self.subject: hurt])
        } == .true)
        hurt.current.health = 40
        #expect(try Self.evaluate(645, equals: 0) {
            $0.actors = ActorStateResolution(states: [Self.subject: hurt])
        } == .true)
    }

    /// The player at level 30 with Speech 50 against a level 10 actor with Speech 20.
    private static func speechContext(
        confidence: Float, gold: Int, _ context: inout ConditionContext
    ) {
        let player = Self.actor(level: 30, values: [SpeechCheckValues.speechcraft: 50])
        let npc = Self.actor(level: 10, values: [
            SpeechCheckValues.speechcraft: 20, SpeechCheckValues.confidence: confidence,
            SpeechCheckValues.morality: 3
        ])
        context.actors = ActorStateResolution(states: [.player: player, Self.subject: npc])
        context[resolution: SpeechCheckResolution.self] = SpeechCheckResolution(
            settings: .fallback,
            playerGold: gold
        )
    }

    @Test func intimidationComparesScarinessAndAFoolhardyActorNeverYields() throws {
        #expect(try Self.evaluate(655, equals: 1) {
            Self.speechContext(confidence: 2, gold: 0, &$0)
        } == .true)
        #expect(try Self.evaluate(655, equals: 0) {
            Self.speechContext(confidence: 4, gold: 0, &$0)
        } == .true)
        #expect(try Self.evaluate(655, equals: 0) { _ in }.failures
            == [.unavailableData(.speech)])
    }

    @Test func aBribeSucceedsWhenThePlayerCanPay() throws {
        let checks = SpeechCheckActors(
            playerLevel: 30, playerSpeech: 50, npcLevel: 10, npcSpeech: 20,
            npcMorality: 3, npcConfidence: 2
        )
        let price = SpeechCheckSettings.fallback.bribeAmount(checks)
        #expect(price > 0)
        #expect(try Self.evaluate(654, equals: 1) {
            Self.speechContext(confidence: 2, gold: Int(price), &$0)
        } == .true)
        #expect(try Self.evaluate(654, equals: 0) {
            Self.speechContext(confidence: 2, gold: Int(price) - 1, &$0)
        } == .true)
    }

    @Test func menuModeAndTheLoadingScreenReadTheInterface() throws {
        let open = { (context: inout ConditionContext) in
            context.menus = MenuConditionResolution(isMenuOpen: true, isLoading: false)
        }
        #expect(try Self.evaluate(36, equals: 1, open) == .true)
        #expect(try Self.evaluate(36, equals: 0, parameter1: 3, open).failures
            == [.unresolvedParameter(36)])
        #expect(try Self.evaluate(358, equals: 0, open) == .true)
        #expect(try Self.evaluate(358, equals: 0) { _ in }.failures == [.unavailableData(.menu)])
    }

    @Test func isAttackTypeNeedsNoObject() throws {
        let file = try KeywordFixture.plugin(keywords: [
            KeywordFixture.recordBytes(formID: 0x800, editorID: "AttackTypeProbe")
        ])
        let store = KeywordStore(plugins: [(name: "base.esm", file: file)])
        #expect(try Self.evaluate(697, equals: 0, parameter1: 0x800) {
            $0.data = ConditionDataResolution(keywords: store, sourcePlugin: "base.esm")
            $0.subject = nil
        } == .true)
    }
}
