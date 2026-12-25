// GetIsCurrentPackage and the package-data functions read `ActorPackageFacts`; an
// actor that runs no package reads 0, and an unwired context fails with a reason.

import Foundation
@testable import OpenSkyConditions
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyWorldConditionFunctions
import OpenSkyWorldInterface
import Testing

struct ConditionPackageFunctionTests {
    /// The core functions and this family's, the set these tests run on.
    static let registry: ConditionFunctionRegistry = {
        var registry = ConditionFunctionRegistry()
        ConditionFunctions.installCore(into: &registry)
        ConditionFunctionsPackage.installPackage(&registry)
        return registry
    }()

    private static let subject = ConditionEvaluatorFixture
        .key(ConditionEvaluatorFixture.subjectFormID)
    private static let package = FormID(0x0001_2345)

    private static func outcome(
        _ function: UInt16, equals value: Float, parameter1: UInt32 = 0,
        facts: [ReferenceKey: ActorPackageFacts]?
    ) throws -> ConditionOutcome {
        var context = try ConditionEvaluatorFixture.populatedContext()
        context.packages = PackageConditionResolution(facts: facts)
        var evaluator = ConditionEvaluator(context: context.using(Self.registry))
        return try evaluator.evaluate(ConditionEvaluatorFixture.comparing(
            functionIndex: function, 0, value, parameter1: parameter1
        ))
    }

    private static let running: [ReferenceKey: ActorPackageFacts] = [
        subject: ActorPackageFacts(
            package: package,
            dataInputs: [
                0: .location(Package.Location(rawKind: 0, value: 0x1234, radius: 300)),
                1: .integer(7),
                2: .float(2.5),
                3: .topic(FormID(0))
            ],
            withinLocations: [0]
        )
    ]

    @Test func theRunningPackageIsTheCurrentOne() throws {
        #expect(try Self
            .outcome(161, equals: 1, parameter1: 0x0001_2345, facts: Self.running) == .true)
        #expect(try Self
            .outcome(161, equals: 0, parameter1: 0x0001_0999, facts: Self.running) == .true)
        #expect(try Self.outcome(161, equals: 0, parameter1: 0x0001_2345, facts: [:]) == .true)
    }

    @Test func numericDataReadsTheInput() throws {
        #expect(try Self.outcome(612, equals: 7, parameter1: 1, facts: Self.running) == .true)
        #expect(try Self.outcome(612, equals: 2.5, parameter1: 2, facts: Self.running) == .true)
        #expect(try Self.outcome(612, equals: 0, parameter1: 0, facts: Self.running) == .true)
    }

    @Test func anEmptyTopicIsNullDataAndAPlaceIsNot() throws {
        #expect(try Self.outcome(611, equals: 1, parameter1: 3, facts: Self.running) == .true)
        #expect(try Self.outcome(611, equals: 0, parameter1: 0, facts: Self.running) == .true)
        #expect(try Self.outcome(611, equals: 1, parameter1: 9, facts: Self.running) == .true)
    }

    @Test func withinLocationReadsTheActorsPlace() throws {
        #expect(try Self.outcome(325, equals: 1, parameter1: 0, facts: Self.running) == .true)
        #expect(try Self.outcome(325, equals: 0, parameter1: 1, facts: Self.running) == .true)
    }

    @Test func thePackageFlagAnswersInteractions() throws {
        let vendor: [ReferenceKey: ActorPackageFacts] = [
            Self.subject: ActorPackageFacts(
                package: Self.package, interruptFlags: 0x200
            )
        ]
        #expect(try Self.outcome(503, equals: 1, facts: vendor) == .true)
        #expect(try Self.outcome(503, equals: 0, facts: [:]) == .true)
    }

    @Test func theProcedureNumberIsTheStepOfThePackage() throws {
        let finished: [ReferenceKey: ActorPackageFacts] = [
            Self.subject: ActorPackageFacts(package: Self.package, step: .done)
        ]
        #expect(try Self.outcome(143, equals: 17, facts: finished) == .true)
        #expect(try Self.outcome(143, equals: -1, facts: Self.running) == .true)
        #expect(try Self.outcome(143, equals: 0, facts: [:]) == .true)
    }

    @Test func theFeedFunctionsReadTheFeedingPackage() throws {
        for step in [PackageStepNumber.vampireFeed, .cannibalFeed, .running] {
            let facts = [Self.subject: ActorPackageFacts(package: FormID(0), step: step)]
            #expect(try Self.outcome(
                226, equals: step == .vampireFeed ? 1 : 0, facts: facts
            ) == .true)
            #expect(try Self.outcome(
                227, equals: step == .cannibalFeed ? 1 : 0, facts: facts
            ) == .true)
        }
        #expect(PackageStepNumber.vampireFeed.rawValue == 29)
        #expect(PackageStepNumber.cannibalFeed.rawValue == 50)
        #expect(try Self.outcome(226, equals: 0, facts: [:]) == .true)
    }

    @Test func aPackageOfTheGameReplacesTheActorsOwnAndADeadActorHasNone() throws {
        let target = ConditionEvaluatorFixture.key(ConditionEvaluatorFixture.targetFormID)
        let own = PackageConditionResolution(facts: Self.running)
        let examines = own.with(gameSteps: [Self.subject: .examineBody, target: .travel]) {
            $0 == target
        }
        let facts = try #require(examines.facts(of: Self.subject))
        #expect(facts?.step == .examineBody && facts?.package == FormID(0))
        #expect(examines.facts(of: target) == .some(nil))
        let unwired = PackageConditionResolution(facts: nil)
            .with(gameSteps: [Self.subject: .travel]) { _ in false }
        #expect(unwired.facts(of: Self.subject) == nil)
    }

    @Test func anUnwiredContextFailsWithAReason() throws {
        #expect(try Self.outcome(161, equals: 0, facts: nil)
            .failures == [.unavailableData(.package)])
    }
}
