// The three perception condition functions through the real evaluator.
// Indices are raw on-disk numbers (Creation Kit minus 4096); see the
// ConditionFunctionsDetection.swift header.

import Foundation
@testable import OpenSkyConditions
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyPerceptionInterface
import OpenSkyWorldConditions
import simd
import Testing

struct ConditionDetectionFunctionTests {
    private static let getDistance: UInt16 = 1
    private static let getLineOfSight: UInt16 = 27
    private static let getDetected: UInt16 = 45

    private static let observerKey = ConditionEvaluatorFixture.key(
        ConditionEvaluatorFixture.subjectFormID
    )
    private static let targetKey = ConditionEvaluatorFixture.key(
        ConditionEvaluatorFixture.targetFormID
    )

    /// A pair the observer has detected through a clear sight line, standing
    /// 300 units apart along +X.
    private static func detectingContext(
        value: Float = 40,
        hasLineOfSight: Bool = true,
        placesTarget: Bool = true
    ) throws -> ConditionContext {
        var context = try ConditionEvaluatorFixture.populatedContext()
        var pair = DetectionPairState(value: value)
        pair.hasLineOfSight = hasLineOfSight
        var positions: [ReferenceKey: SIMD3<Float>] = [observerKey: SIMD3(0, 0, 0)]
        if placesTarget {
            positions[targetKey] = SIMD3(300, 0, 0)
        }
        context.detection = DetectionResolution(
            pairs: [DetectionPairKey(observer: observerKey, target: targetKey): pair],
            positions: positions
        )
        return context
    }

    /// `functionIndex <comparison> value`, with parameter 1 naming the target
    /// placement and the run-on naming the observer.
    private static func evaluate(
        _ functionIndex: UInt16,
        _ comparison: UInt8,
        _ value: Float,
        parameter1: UInt32 = ConditionEvaluatorFixture.targetFormID,
        runOn: UInt32 = 0,
        context: ConditionContext
    ) throws -> (outcome: ConditionOutcome, tally: ConditionTally) {
        var evaluator = ConditionEvaluator(context: context.using(.standard))
        let outcome = try evaluator.evaluate(ConditionEvaluatorFixture.comparing(
            functionIndex: functionIndex,
            comparison,
            value,
            runOn: runOn,
            parameter1: parameter1
        ))
        return (outcome, evaluator.tally)
    }

    // MARK: - Registration

    @Test func theThreeFunctionsAreRegisteredAtTheirXEditIndices() {
        let registry = ConditionFunctionRegistry.standard
        #expect(registry[Self.getDistance]?.name == "GetDistance")
        #expect(registry[Self.getLineOfSight]?.name == "GetLineOfSight")
        #expect(registry[Self.getDetected]?.name == "GetDetected")
        // The Creation Kit spells each one 4096 higher.
        #expect(registry[Self.getDistance]?.creationKitIndex == 4097)
        #expect(registry[Self.getLineOfSight]?.creationKitIndex == 4123)
        #expect(registry[Self.getDetected]?.creationKitIndex == 4141)
        // All three take a reference in parameter 1 and nothing in parameter 2.
        #expect(registry[Self.getDetected]?.parameter1 == .formID)
        #expect(registry[Self.getDetected]?.parameter2 == .unused)
    }

    // MARK: - Answers

    /// A stand-in is measured from its own place, and it is alive, enabled, and in no
    /// worldspace.
    @Test(arguments: [(UInt16(1), Float(260)), (46, 0), (35, 0), (310, 0)])
    func aStandInAnswersAsABlankObject(function: UInt16, answer: Float) throws {
        var context = try Self.detectingContext()
        context.data.standIn = ConditionStandIn(
            key: Self.observerKey, location: nil, position: SIMD3(40, 0, 0)
        )
        #expect(try Self.evaluate(function, 0, answer, context: context).outcome == .true)
    }

    @Test func getDistanceMeasuresBetweenTheRunOnAndTheParameter() throws {
        let context = try Self.detectingContext()
        #expect(try Self.evaluate(Self.getDistance, 0, 300, context: context).outcome == .true)
        // Symmetric: asking from the other side gives the same number.
        #expect(try Self.evaluate(
            Self.getDistance, 0, 300,
            parameter1: ConditionEvaluatorFixture.subjectFormID, runOn: 1, context: context
        ).outcome == .true)
        // Greater-than against a shorter distance, so the comparison itself is
        // exercised rather than only equality.
        #expect(try Self.evaluate(Self.getDistance, 2, 100, context: context).outcome == .true)
    }

    @Test func getDetectedAndGetLineOfSightReadThePair() throws {
        let detected = try Self.detectingContext()
        #expect(try Self.evaluate(Self.getDetected, 0, 1, context: detected).outcome == .true)
        #expect(try Self.evaluate(
            Self.getLineOfSight, 0, 1, context: detected
        ).outcome == .true)

        // The smallest value above 0 is a detected target. A value of 0 is a noticed
        // sound, not a detection. The sight line is a separate fact and stays true.
        let faint = try Self.detectingContext(value: 1)
        #expect(try Self.evaluate(Self.getDetected, 0, 1, context: faint).outcome == .true)
        let heard = try Self.detectingContext(value: 0)
        #expect(try Self.evaluate(Self.getDetected, 0, 0, context: heard).outcome == .true)
        #expect(try Self.evaluate(
            Self.getLineOfSight, 0, 1, context: heard
        ).outcome == .true)

        // Blocked: no sight line, and detection through the wall alone.
        let blocked = try Self.detectingContext(hasLineOfSight: false)
        #expect(try Self.evaluate(
            Self.getLineOfSight, 0, 0, context: blocked
        ).outcome == .true)
    }

    @Test func detectionIsAskedInOneDirectionOnly() throws {
        // Run-on 1 makes the *target* the observer, and the pass tracks no such
        // pair. That is a reason-tagged false, not a "not detected".
        let context = try Self.detectingContext()
        let result = try Self.evaluate(
            Self.getDetected, 0, 0,
            parameter1: ConditionEvaluatorFixture.subjectFormID, runOn: 1, context: context
        )
        #expect(!result.outcome.isTrue)
        #expect(result.outcome.failures == [.unavailableDetection])
        #expect(result.tally.unavailableDetection == 1)
        #expect(!result.tally.isClean)
    }

    // MARK: - Misses

    @Test func anEmptySeamIsAReasonTaggedFalseRatherThanAnUndetectedActor() throws {
        let context = try ConditionEvaluatorFixture.populatedContext()
        #expect(context.detection.isEmpty)
        for index in [Self.getDetected, Self.getLineOfSight, Self.getDistance] {
            let result = try Self.evaluate(index, 0, 0, context: context)
            #expect(!result.outcome.isTrue)
            #expect(result.outcome.failures == [.unavailableDetection])
        }
    }

    @Test func aParameterNamingNoReferenceIsATalliedParameterMiss() throws {
        let context = try Self.detectingContext()
        let result = try Self.evaluate(
            Self.getDetected, 0, 1, parameter1: 0x00DE_AD00, context: context
        )
        #expect(!result.outcome.isTrue)
        #expect(result.outcome.failures == [.unresolvedParameter(Self.getDetected)])
        #expect(result.tally.unresolvedParameters == [Self.getDetected: 1])
    }

    /// `PlayerRef` has no placed entry in the index, and still names the player.
    @Test func thePlayerAsTheParameterReadsThePairWithThePlayer() throws {
        var context = try ConditionEvaluatorFixture.populatedContext()
        let pair = DetectionPairState(value: 1)
        context.detection = DetectionResolution(
            pairs: [DetectionPairKey(observer: Self.observerKey, target: .player): pair],
            positions: [:]
        )
        let result = try Self.evaluate(
            Self.getDetected, 0, 1, parameter1: FormID.playerReference.rawValue, context: context
        )
        #expect(result.outcome == .true)
    }

    @Test func anUnplacedReferenceMakesTheDistanceUnavailableRatherThanZero() throws {
        let context = try Self.detectingContext(placesTarget: false)
        let result = try Self.evaluate(Self.getDistance, 0, 0, context: context)
        #expect(!result.outcome.isTrue)
        #expect(result.outcome.failures == [.unavailableDetection])
        // The pair itself is still tracked, so the other two still answer.
        #expect(try Self.evaluate(Self.getDetected, 0, 1, context: context).outcome == .true)
    }

    // MARK: - References the pass does not follow

    private static func standingContext(
        _ space: ReferenceStanding.Space?, unloadedObserver: Bool = false
    ) throws -> ConditionContext {
        var context = try ConditionEvaluatorFixture.populatedContext()
        context.detection.standings = { key in
            key == observerKey
                ? ReferenceStanding(
                    position: .zero, space: .land(FormID(0x3C)), isUnloadedActor: unloadedObserver
                )
                : ReferenceStanding(position: SIMD3(0, 500, 0), space: space)
        }
        return context
    }

    @Test @MainActor func aLoadedActorCanDetectAnUnloadedOne() throws {
        for (space, answer, expected) in [
            (ReferenceStanding.Space.land(FormID(0x3C)), true, Float(1)),
            (.land(FormID(0x3C)), false, 0), (.interior(FormID(0x40)), true, 0)
        ] {
            var context = try ConditionEvaluatorFixture.populatedContext()
            context.detection.standings = { key in
                ReferenceStanding(
                    position: .zero, space: key == Self.observerKey ? .land(FormID(0x3C)) : space,
                    isUnloadedActor: key != Self.observerKey
                )
            }
            #expect(
                try !Self.evaluate(Self.getDetected, 0, expected, context: context)
                    .outcome.isTrue,
                "no pass"
            )
            context.detection.detectsUnloaded = { _, _ in answer }
            #expect(try Self.evaluate(Self.getDetected, 0, expected, context: context)
                .outcome == .true)
        }
    }

    @Test @MainActor func aReferenceNobodyWatchesStillHasADistance() throws {
        let near = try Self.standingContext(.land(FormID(0x3C)))
        #expect(try Self.evaluate(Self.getDistance, 0, 500, context: near).outcome == .true)
    }

    /// The parameter names a reference that no loaded cell holds.
    @Test @MainActor func aTargetThatIsNotLoadedStillHasADistance() throws {
        for (space, expected) in [
            (ReferenceStanding.Space.land(FormID(0x3C)), Float(500)),
            (.interior(FormID(0x40)), .greatestFiniteMagnitude)
        ] {
            var context = try Self.standingContext(space)
            let resolver = FormIDResolver(pluginName: "Skyrim.esm", masters: [])
            context.formIDTranslation = FormIDTranslation(source: resolver, target: resolver)
            #expect(try Self.evaluate(
                Self.getDistance, 0, expected, parameter1: 0x0999, context: context
            ).outcome == .true)
        }
    }

    /// The largest number, so "more than 5000" is true for an actor in another world.
    @Test @MainActor func anotherSpaceAndADeletedTargetAreAsFarAsANumberCanSay() throws {
        for space in [ReferenceStanding.Space.land(FormID(0x3D)), .interior(FormID(0x3C)), nil] {
            let context = try Self.standingContext(space)
            #expect(try Self.evaluate(
                Self.getDistance, 0, .greatestFiniteMagnitude, context: context
            ).outcome == .true)
        }
    }

    @Test func withNoTargetTheDistanceIsZero() throws {
        #expect(try Self.evaluate(
            Self.getDistance, 0, 0, parameter1: 0xDEAD, context: Self.detectingContext()
        ).outcome == .true)
    }

    @Test @MainActor func anUnloadedActorSeesAndDetectsNothing() throws {
        let context = try Self.standingContext(.land(FormID(0x3C)), unloadedObserver: true)
        for function in [Self.getLineOfSight, Self.getDetected] {
            #expect(try Self.evaluate(function, 0, 0, context: context).outcome == .true)
        }
    }
}
