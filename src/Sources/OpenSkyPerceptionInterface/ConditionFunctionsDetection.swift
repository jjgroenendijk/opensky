// Perception condition functions, each a pure read of the `detection` seam.
// Raw stored indices from xEdit dev-4.1.6 Core/wbDefinitionsTES5.pas: 1
// `GetDistance`, 27 `GetLineOfSight`, 45 `GetDetected`. Each asks the run-on
// reference about the parameter, because detection is not symmetric. Misses stay
// distinct: `.unresolvedParameter`, `.unresolvedReference`, and
// `.unavailableDetection` (an untracked pair is not an undetected one).

import Foundation
public import OpenSkyConditions
public import OpenSkyFormatsESM

nonisolated public enum ConditionFunctionsDetection {
    public static func installDetection(_ registry: inout ConditionFunctionRegistry) {
        registry.register(ConditionFunction(
            index: 1,
            name: "GetDistance",
            parameter1: .formID
        ) { call in
            // With no target the distance is 0
            // (docs/skyrim/scripting/condition-functions-unloaded.md#where-the-actor-is).
            guard ConditionFunctions.referenceParameterKey(call) != nil else { return .success(0) }
            let standIn = call.subjectStandIn
            return Self.detectionPair(call, index: 1) { context, subject, other in
                standIn.map { context.detection.distance(from: $0.position, to: other) }
                    ?? context.detection.distance(from: subject, to: other)
            }
        })

        // OpenSky traces the line against static collision only; see
        // `PerceptionWorld.perceptionHasLineOfSight(from:to:)` for why actors do
        // not block it.
        registry.register(ConditionFunction(
            index: 27,
            name: "GetLineOfSight",
            parameter1: .formID
        ) { call in
            Self.detectionPair(call, index: 27) { context, subject, other in
                context.detection.pair(observer: subject, target: other)
                    .map { ConditionFunctions.isTrue($0.hasLineOfSight) }
                    ?? (context.detection.isUnloadedActor(subject) ? 0 : nil)
            }
        })

        // True for a value above 0: a value of 0 is a noticed sound, not a detected target.
        registry.register(ConditionFunction(
            index: 45,
            name: "GetDetected",
            parameter1: .formID
        ) { call in
            Self.detectionPair(call, index: 45) { context, subject, other in
                context.detection.pair(observer: subject, target: other)
                    .map { ConditionFunctions.isTrue($0.isDetected) }
                    ?? (context.detection.isUnloadedActor(subject) ? 0 : nil)
                    ?? context.detection.detection(ofUnloaded: other, by: subject)
                    .map(ConditionFunctions.isTrue)
            }
        })
    }

    /// One pair read: resolve the run-on's reference, resolve parameter 1 onto a
    /// second reference, then let `read` answer about the two of them.
    ///
    /// A nil from `read` is `.unavailableDetection` — the two references
    /// resolved and the perception pass simply carries nothing about them.
    public static func detectionPair(
        _ call: ConditionCall,
        index: UInt16,
        read: (ConditionContext, ReferenceKey, ReferenceKey) -> Float?
    ) -> Result<Float, ConditionFailure> {
        guard let other = ConditionFunctions.referenceParameterKey(call) else {
            return .failure(.unresolvedParameter(index))
        }
        return call.referenceKey().flatMap { subject in
            guard let value = read(call.context, subject, other) else {
                return .failure(.unavailableDetection)
            }
            return .success(value)
        }
    }
}
