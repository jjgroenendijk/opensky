// The implemented CTDA condition functions: only those answerable from owned state.
// The rest stay unregistered and `ConditionTally` counts them. Indices are raw (the
// Creation Kit adds 4096), from xEdit wbDefinitionsTES5.pas.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyWorldState

/// The short name every family installer uses.
public typealias ConditionFunctions = ConditionFunctionRegistry.Functions

nonisolated extension ConditionFunctionRegistry {
    public enum Functions: Sendable {
        /// The functions the core answers from state it owns: time, reference
        /// identity, globals, and story-event data. The record-data family (`installData`) is core
        /// too; the whole-game registry installs it in its own place.
        public static func installCore(into registry: inout ConditionFunctionRegistry) {
            ConditionFunctions.ConditionFunctionsTime.installTime(&registry)
            installReference(&registry)
            installGlobals(&registry)
            ConditionFunctions.ConditionFunctionsEventData.installEventData(&registry)
            ConditionFunctions.ConditionFunctionsWeather.installWeather(&registry)
            ConditionFunctions.ConditionFunctionsScriptVariables.installScriptVariables(&registry)
            ConditionFunctions.ConditionFunctionsMenuMode.installMenuMode(&registry)
        }

        // MARK: - Reference identity

        public static func installReference(_ registry: inout ConditionFunctionRegistry) {
            // xEdit TES5 condition table: index 35, `GetDisabled`, no parameters.
            // Creation Kit semantics: 1 when the run-on reference is disabled.
            registry.register(ConditionFunction(
                index: 35,
                name: "GetDisabled"
            ) { call in
                guard call.subjectStandIn == nil else { return .success(0) }
                return call.referenceIsDisabled().map(Self.isTrue)
            })

            registry.register(ConditionFunction(
                index: 72,
                name: "GetIsID",
                parameter1: .formID
            ) { call in
                guard let parameter = call.parameter1 else {
                    return .failure(.unresolvedParameter(72))
                }
                if let form = call.formSubject() {
                    return Self.formIsID(form, parameter, call: call)
                }
                // The player has no placement record; its base is the player actor.
                if case .success(.player) = call.referenceKey() {
                    return .success(Self.isTrue(call.namesPlayerBase(parameter.asFormID)))
                }
                return call.reference().map { entry in
                    Self.isTrue(Self.baseForm(of: entry) == parameter.asFormID)
                }
            })
        }

        /// The base object a placement stands for. Both placement records carry it
        /// in their NAME subrecord, decoded as `base`.
        public static func baseForm(of entry: RuntimeReferenceEntry) -> FormID {
            switch entry.record {
            case let .reference(reference): reference.base
            case let .actor(actor): actor.base
            case let .projectile(projectile): projectile.base
            }
        }

        // MARK: - Globals

        public static func installGlobals(_ registry: inout ConditionFunctionRegistry) {
            registry.register(ConditionFunction(
                index: 74,
                name: "GetGlobalValue",
                parameter1: .formID
            ) { call in
                guard let parameter = call.parameter1 else {
                    return .failure(.unresolvedParameter(74))
                }
                return call.global(parameter.asFormID)
            })

            // Index 77 per xEdit; gib.me's list says 76. In Skyrim.esm 76 never appears and
            // 77 carries 1203 parameterless conditions compared against 0-100.
            // See docs/skyrim/formats/conditions.md.
            registry.register(ConditionFunction(
                index: 77,
                name: "GetRandomPercent"
            ) { call in
                .success(Float(call.randomPercent()))
            })
        }

        /// Condition functions return 1 and 0 rather than a Bool, because the
        /// comparison that follows is numeric.
        public static func isTrue(_ value: Bool) -> Float {
            value ? 1 : 0
        }
    }
}
