// Script variables, scenes, cells, weather, and inventory facts through the
// real evaluator. Each function answers from its seam and fails with a reason
// when the seam is empty.

import Foundation
@testable import OpenSkyConditions
@testable import OpenSkyDialogueInterface
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyInventoryInterface
import OpenSkyWorldConditions
import Testing

struct ConditionWorldFactFunctionTests {
    private static let subject = ConditionEvaluatorFixture
        .key(ConditionEvaluatorFixture.subjectFormID)
    private static let target = ConditionEvaluatorFixture
        .key(ConditionEvaluatorFixture.targetFormID)

    private static func evaluate(
        _ function: UInt16,
        equals value: Float,
        parameter1: UInt32 = 0,
        parameter2: UInt32 = 0,
        parameter2Name: String? = nil,
        _ change: (inout ConditionContext) -> Void
    ) throws -> ConditionOutcome {
        var context = try ConditionEvaluatorFixture.populatedContext()
        change(&context)
        var condition = try ConditionEvaluatorFixture.condition(
            comparisonValue: value.bitPattern, functionIndex: function,
            parameter1: parameter1, parameter2: parameter2
        )
        condition.parameter2Name = parameter2Name
        var evaluator = ConditionEvaluator(context: context.using(.standard))
        return evaluator.evaluate(condition)
    }

    @Test func getVMScriptVariableReadsTheParameterObject() throws {
        let variables = ScriptVariableResolution(values: [Self.target: ["::ballin_var": 1]])
        let found = try Self.evaluate(
            630, equals: 1, parameter1: ConditionEvaluatorFixture.targetFormID,
            parameter2Name: "::bAllIn_var"
        ) { $0[resolution: ScriptVariableResolution.self] = variables }
        #expect(found == .true)
        let empty = try Self.evaluate(
            630, equals: 1, parameter1: ConditionEvaluatorFixture.targetFormID,
            parameter2Name: "::bAllIn_var"
        ) { _ in }
        #expect(empty.failures == [.unavailableData(.scriptVariable)])
    }

    @Test func sceneFunctionsReadThePlayingScenes() throws {
        let scene: UInt32 = 0x0300
        let scenes = SceneConditionResolution(
            playing: [FormID(scene): [4]], actors: [Self.subject]
        )
        let set = { (context: inout ConditionContext) in context.scenes = scenes }
        #expect(try Self.evaluate(248, equals: 1, parameter1: scene, set) == .true)
        #expect(try Self.evaluate(248, equals: 0, parameter1: 0x0301, set) == .true)
        #expect(try Self.evaluate(550, equals: 1, parameter1: scene, parameter2: 4, set) == .true)
        #expect(try Self.evaluate(550, equals: 0, parameter1: scene, parameter2: 5, set) == .true)
        #expect(try Self.evaluate(590, equals: 1, set) == .true)
        #expect(try Self.evaluate(590, equals: 1) { _ in }.failures == [.unavailableData(.scene)])
    }

    @Test func cellFunctionsCompareTheLoadedCell() throws {
        let tavern = ReferenceCell(cell: FormID(0x0400), worldspace: nil)
        let outside = ReferenceCell(cell: FormID(0x0401), worldspace: FormID(0x0500))
        let data = { (subject: ReferenceCell, target: ReferenceCell) in
            { (context: inout ConditionContext) in
                context.data = ConditionDataResolution(
                    cells: [Self.subject: subject, Self.target: target]
                )
            }
        }
        #expect(try Self.evaluate(67, equals: 1, parameter1: 0x0400, data(tavern, outside))
            == .true)
        #expect(try Self.evaluate(310, equals: 0, parameter1: 0x0500, data(tavern, outside))
            == .true)
        #expect(try Self.evaluate(310, equals: 1, parameter1: 0x0500, data(outside, tavern))
            == .true)
        let target = ConditionEvaluatorFixture.targetFormID
        #expect(try Self.evaluate(32, equals: 1, parameter1: target, data(tavern, tavern))
            == .true)
        #expect(try Self.evaluate(32, equals: 0, parameter1: target, data(tavern, outside))
            == .true)
        #expect(try Self.evaluate(67, equals: 1, parameter1: 0x0400) { _ in }.failures
            == [.unavailableData(.cell)])
    }

    /// An unloaded reference outdoors has no cell, only its worldspace.
    @Test @MainActor func cellFunctionsReadThePlaceOfAnUnloadedReference() throws {
        let inside = UnloadedPlace(interior: FormID(0x0400), worldspace: nil, location: nil)
        let outside = UnloadedPlace(interior: nil, worldspace: FormID(0x0500), location: nil)
        func data(_ place: UnloadedPlace) -> (inout ConditionContext) -> Void {
            { $0.data.unloadedPlaces = { _ in place } }
        }
        let target = ConditionEvaluatorFixture.targetFormID
        for (place, cell, world, interior) in [
            (inside, Float(1), Float(0), Float(1)), (outside, 0, 1, 0)
        ] {
            let set = data(place)
            #expect(try Self.evaluate(67, equals: cell, parameter1: 0x0400, set) == .true)
            #expect(try Self.evaluate(310, equals: world, parameter1: 0x0500, set) == .true)
            #expect(try Self.evaluate(32, equals: cell, parameter1: target, set) == .true)
            #expect(try Self.evaluate(300, equals: interior, set) == .true)
            #expect(try Self.evaluate(555, equals: 0, set) == .true)
        }
    }

    @Test func referenceIdentityComparesKeys() throws {
        let subject = ConditionEvaluatorFixture.subjectFormID
        let target = ConditionEvaluatorFixture.targetFormID
        #expect(try Self.evaluate(136, equals: 1, parameter1: subject) { _ in } == .true)
        #expect(try Self.evaluate(136, equals: 0, parameter1: target) { _ in } == .true)
        #expect(try Self.evaluate(353, equals: 0) { _ in } == .true)
        #expect(try Self.evaluate(353, equals: 1) { $0.subject = .player } == .true)
    }

    @Test func goldAndEquipmentReadTheInventorySeam() throws {
        let item: UInt32 = 0x0700
        let inventory = InventoryConditionResolution(
            counts: [Self.subject: [ConditionFunctionsInventory.goldItem: 250]],
            equipped: [Self.subject: [FormID(item)]]
        )
        let set = { (context: inout ConditionContext) in context.inventory = inventory }
        #expect(try Self.evaluate(48, equals: 250, set) == .true)
        #expect(try Self.evaluate(182, equals: 1, parameter1: item, set) == .true)
        #expect(try Self.evaluate(182, equals: 0, parameter1: 0x0701, set) == .true)
        #expect(try Self.evaluate(182, equals: 1, parameter1: item) { _ in }.failures
            == [.unavailableData(.inventory)])
    }
}
