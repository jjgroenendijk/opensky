// The furniture condition functions read how the subject uses a furniture marker,
// and fail with the furniture domain when no furniture seam is set.

import Foundation
@testable import OpenSkyConditions
import OpenSkyFeaturesTesting
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyWorldConditions
import Testing

struct FurnitureConditionFunctionTests {
    private static let actor = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x0654ED)

    private static func returns(
        _ function: UInt16, _ parameter1: UInt32 = 0, value: Float,
        context: ConditionContext, name: String? = nil
    ) throws -> ConditionOutcome {
        var condition = try ConditionEvaluatorFixture.condition(
            comparisonValue: value.bitPattern, functionIndex: function, parameter1: parameter1
        )
        condition.parameter1Name = name
        var context = context
        context.subject = actor
        var evaluator = ConditionEvaluator(context: context.using(.standard))
        return evaluator.evaluate(condition)
    }

    /// Furniture animation type 1 is a seat, and 2 a bed.
    private static func seated(
        _ state: FurnitureUse.SitState, type: UInt32 = 1
    ) -> ConditionContext {
        var context = ConditionContext()
        context.furniture = FurnitureConditionResolution(
            uses: [actor: FurnitureUse(
                sitState: state, animationType: type, entry: 0x40000, furniture: nil
            )],
            isAvailable: true
        )
        return context
    }

    @Test func getSittingReadsTheSitState() throws {
        #expect(try Self.returns(159, value: 2, context: Self.seated(.readyToSit)).isTrue)
        #expect(try Self.returns(159, value: 3, context: Self.seated(.sitting)).isTrue)
        #expect(
            try Self.returns(159, value: 2, context: Self.seated(.loading)).isTrue,
            "a sit idle that still loads reads as getting ready, never 1"
        )
        var standing = ConditionContext()
        standing.furniture.isAvailable = true
        #expect(try Self.returns(159, value: 0, context: standing).isTrue)
    }

    @Test func aBedAnswersGetSleepingAndAChairGetSitting() throws {
        let bed = Self.seated(.sitting, type: 2)
        #expect(try Self.returns(49, value: 3, context: bed).isTrue)
        #expect(try Self.returns(159, value: 0, context: bed).isTrue)
        #expect(try Self.returns(49, value: 0, context: Self.seated(.sitting)).isTrue)
    }

    @Test func theMarkerTypeAndEntryMatchTheirParameter() throws {
        let context = Self.seated(.readyToSit)
        #expect(try Self.returns(613, 1, value: 1, context: context).isTrue)
        #expect(try !Self.returns(613, 4, value: 1, context: context).isTrue)
        #expect(try Self.returns(614, 0x40000, value: 1, context: context).isTrue)
        #expect(try !Self.returns(614, 0x20000, value: 1, context: context).isTrue)
        #expect(try Self.returns(631, value: 0, context: context).isTrue)
        #expect(try !Self.returns(644, 1, value: 1, context: context).isTrue)
        #expect(try Self.returns(644, 1, value: 1, context: Self.seated(.sitting)).isTrue)
    }

    /// `IsEnteringInteractionQuick` reads 1 only during an instant entry, from sit state 1 to 3.
    @Test func theQuickEntryFlagReadsOneWhileTheActorGetsIn() throws {
        for (state, value) in [
            (FurnitureUse.SitState.loading, Float(1)),
            (.sitting, 1),
            (.readyToStand, 0)
        ] {
            var context = Self.seated(state)
            context.furniture.uses[Self.actor]?.isQuickEntry = true
            #expect(try Self.returns(631, value: value, context: context).isTrue)
        }
    }

    /// A sit step's recorded furniture answers the type test before the actor sits;
    /// `GetSitting` and `IsInFurnitureState` still need the seat.
    @Test func theRecordedFurnitureAnswersTheTypeBeforeTheActorSits() throws {
        var context = ConditionContext()
        context.furniture = FurnitureConditionResolution(
            records: [Self.actor: FurnitureUse(
                sitState: .notSitting, animationType: 1, entry: 0, furniture: nil
            )],
            isAvailable: true
        )
        #expect(try Self.returns(613, 1, value: 1, context: context).isTrue)
        #expect(try Self.returns(159, value: 0, context: context).isTrue)
        #expect(try Self.returns(644, 1, value: 0, context: context).isTrue)
    }

    @Test(arguments: [(FurnitureExit.normal, 0, 0), (.quick, 0, 1), (.instant, 1, 0)])
    func anExitMarksOneFunction(exit: FurnitureExit, instant: Int, quick: Int) throws {
        var use = FurnitureUse(sitState: .readyToStand, animationType: 1, entry: 0, furniture: nil)
        use.exit = exit
        var context = ConditionContext()
        context.furniture = FurnitureConditionResolution(uses: [Self.actor: use], isAvailable: true)
        #expect(try Self.returns(637, value: Float(instant), context: context).isTrue)
        #expect(try Self.returns(703, value: Float(quick), context: context).isTrue)
    }

    @Test func noFurnitureSeamFailsHonestly() throws {
        let outcome = try Self.returns(159, value: 0, context: ConditionContext())
        #expect(outcome.failures == [.unavailableData(.furniture)])
    }

    @Test func aGraphVariableReadsZeroForAnActorWithoutAGraph() throws {
        var context = ConditionContext()
        #expect(try Self.returns(675, value: 0, context: context, name: "bInJumpState").isTrue)
        context[resolution: GraphVariableResolution.self].values[Self.actor] = ["bInJumpState": 1]
        #expect(try !Self.returns(675, value: 0, context: context, name: "bInJumpState").isTrue)
    }

    @Test func aFloatGraphVariableReadsTheActorsFloats() throws {
        var context = ConditionContext()
        #expect(try Self.returns(447, value: 0, context: context, name: "Speed").isTrue)
        context[resolution: GraphVariableResolution.self].floats[Self.actor] = ["Speed": 2.5]
        #expect(try Self.returns(447, value: 2.5, context: context, name: "Speed").isTrue)
        #expect(try Self.returns(447, value: 0, context: context, name: "Direction").isTrue)
    }

    @Test func aRunningGraphAnswersBeforeTheListedTable() throws {
        var context = ConditionContext()
        context[resolution: GraphVariableResolution.self].values[Self.actor] = ["iState": 1]
        context[resolution: GraphVariableResolution.self].graphs[Self.actor] = StubGraph(
            ints: ["iState": 3],
            floats: [:]
        )
        #expect(try Self.returns(675, value: 3, context: context, name: "iState").isTrue)
        #expect(try Self.returns(675, value: 0, context: context, name: "iMissing").isTrue)
    }

    /// A door has no actor graph, so its own graph answers. An actor's graph goes first.
    @MainActor
    @Test func anObjectAnswersFromItsOwnGraph() throws {
        var context = ConditionContext()
        let key = Self.actor
        context[resolution: GraphVariableResolution.self].objectGraph = { reference in
            reference == key ? StubGraph(ints: ["iState": 2], floats: ["fOpen": 0.5]) : nil
        }
        #expect(try Self.returns(675, value: 2, context: context, name: "iState").isTrue)
        #expect(try Self.returns(447, value: 0.5, context: context, name: "fOpen").isTrue)
        context[resolution: GraphVariableResolution.self].graphs[key] = StubGraph(
            ints: ["iState": 3], floats: [:]
        )
        #expect(try Self.returns(675, value: 3, context: context, name: "iState").isTrue)
        #expect(try Self.returns(447, value: 0, context: context, name: "fOpen").isTrue)
    }

    @Test func theCurrentFurnitureIsComparedByReferenceAndByBase() throws {
        let chair = ConditionEvaluatorFixture.subjectFormID
        let other = ConditionEvaluatorFixture.targetFormID
        var context = try ConditionEvaluatorFixture.populatedContext()
        context.furniture = FurnitureConditionResolution(
            uses: [Self.actor: FurnitureUse(
                sitState: .sitting, animationType: 1, entry: 0x10000,
                furniture: ConditionEvaluatorFixture.key(chair)
            )],
            isAvailable: true
        )
        let file = try ESMFile(data: ESMFixture.tes4() + ESMFixture.topGroup(
            "FURN", contents: ESMFixture.record(
                "FURN", formID: ConditionEvaluatorFixture.subjectBase, data: Data()
            )
        ))
        context.data = ConditionDataResolution(
            keywords: KeywordStore(index: RecordIndex(
                plugins: [("Skyrim.esm", file)], recordTypes: ["FURN"]
            )),
            sourcePlugin: "Skyrim.esm"
        )
        #expect(try Self.returns(162, chair, value: 1, context: context).isTrue)
        #expect(try Self.returns(162, other, value: 0, context: context).isTrue)
        let base = ConditionEvaluatorFixture.subjectBase
        #expect(try Self.returns(163, base, value: 1, context: context).isTrue)
        #expect(try Self.returns(
            163,
            ConditionEvaluatorFixture.targetBase,
            value: 0,
            context: context
        ).isTrue)
        for function: UInt16 in [637, 703] {
            #expect(try Self.returns(function, value: 0, context: context).isTrue)
        }
    }
}

private struct StubGraph: GraphVariableReading {
    let ints: [String: Int]
    let floats: [String: Float]

    func graphVariableInt(_ name: String) -> Int? {
        ints[name]
    }

    func graphVariableFloat(_ name: String) -> Float? {
        floats[name]
    }
}
