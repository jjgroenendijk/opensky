// Cell and worldspace condition functions. They read where each reference is now, loaded or
// not, from `ConditionDataResolution`; a reference with no known place fails.
// See docs/skyrim/scripting/condition-functions.md#places.

import Foundation
import OpenSkyFormatsESM

nonisolated extension ConditionFunctions.ConditionFunctionsData {
    nonisolated public enum ConditionFunctionsPlaces {
        public static func installPlaces(_ registry: inout ConditionFunctionRegistry) {
            registry.register(ConditionFunction(
                index: 67, name: "GetInCell", parameter1: .formID
            ) { call in
                guard let parameter = call.parameter1 else {
                    return .failure(.unresolvedParameter(67))
                }
                return Self.standing(call)
                    .map { ConditionFunctions.isTrue($0.cell == parameter.asFormID) }
            })

            registry.register(ConditionFunction(
                index: 310, name: "GetInWorldspace", parameter1: .formID
            ) { call in
                guard let parameter = call.parameter1 else {
                    return .failure(.unresolvedParameter(310))
                }
                guard call.subjectStandIn == nil else { return .success(0) }
                return Self.standing(call).map {
                    ConditionFunctions.isTrue($0.worldspace == parameter.asFormID)
                }
            })

            registry.register(ConditionFunction(
                index: 32, name: "GetInSameCell", parameter1: .formID
            ) { call in
                guard let other = ConditionFunctions.referenceParameterKey(call) else {
                    return .failure(.unresolvedParameter(32))
                }
                guard let their = Self.standing(of: other, in: call.context.data) else {
                    return .failure(.unavailableData(.cell))
                }
                return Self.standing(call).map { own in
                    ConditionFunctions.isTrue(own.cell != nil && own.cell == their.cell)
                }
            })
        }

        private static func standing(
            _ call: ConditionCall
        ) -> Result<ConditionStanding, ConditionFailure> {
            call.referenceKey().flatMap { key in
                guard let standing = standing(of: key, in: call.context.data) else {
                    return .failure(.unavailableData(.cell))
                }
                return .success(standing)
            }
        }

        private static func standing(
            of key: ReferenceKey, in data: ConditionDataResolution
        ) -> ConditionStanding? {
            data.cell(of: key).map { ($0.cell, $0.worldspace) }
                ?? data.unloadedPlace(of: key).map { ($0.interior, $0.worldspace) }
        }
    }
}

/// The cell and the worldspace a reference is in; no cell for an unloaded one outdoors.
private typealias ConditionStanding = (cell: FormID?, worldspace: FormID?)
