// Location condition functions, measured across the active load order before
// registration. All reads go through `ConditionDataResolution`.

import Foundation
import OpenSkyFormatsESM
import OpenSkyGameData

nonisolated extension ConditionFunctions.ConditionFunctionsData {
    nonisolated public enum ConditionFunctionsDataLocations {
        public static func installLocationData(_ registry: inout ConditionFunctionRegistry) {
            installDirectLocations(&registry)
            installLocationAliases(&registry)
            ConditionFunctions.installSameLocation(&registry)
            installCellFacts(&registry)
        }

        private static func installCellFacts(_ registry: inout ConditionFunctionRegistry) {
            // xEdit index 300, `IsInInterior`, no parameters. Loaded or not
            // (docs/skyrim/scripting/condition-functions-unloaded.md#where-the-actor-is).
            registry.register(ConditionFunction(index: 300, name: "IsInInterior") { call in
                call.referenceKey().flatMap { reference in
                    let data = call.context.data
                    guard
                        let interior = data.isInInterior(reference)
                        ?? data.unloadedPlace(of: reference).map({ $0.interior != nil })
                    else {
                        return .failure(.unavailableData(.location))
                    }
                    return .success(ConditionFunctions.isTrue(interior))
                }
            })
            // xEdit index 555, `HasLoaded3D`, no parameters. Returns 1 when the reference
            // is drawn, which OpenSky reads as: it is in a loaded cell. With no object it
            // gives 0 (docs/skyrim/scripting/condition-functions-unloaded.md#no-object-at-all).
            registry.register(ConditionFunction(index: 555, name: "HasLoaded3D") { call in
                guard case let .success(reference) = call.referenceKey() else {
                    return .success(0)
                }
                return .success(
                    ConditionFunctions.isTrue(call.context.data.isInInterior(reference) != nil)
                )
            })
        }

        private static func installDirectLocations(
            _ registry: inout ConditionFunctionRegistry
        ) {
            // xEdit index 359, `GetInCurrentLoc`, parameter 1 `ptLocation`.
            // Returns 1 when the current location is the supplied location or a
            // child of it. (<https://ck.uesp.net/wiki/GetInCurrentLoc>)
            registry.register(ConditionFunctions.locationParameterFunction(
                index: 359,
                name: "GetInCurrentLoc",
                answer: { store, current, parameter in
                    ConditionFunctions.isTrue(store.isWithin(current, ancestor: parameter))
                }
            ))

            // xEdit index 565, `GetIsEditorLocation`, parameter 1 `ptLocation`.
            // Same containment rule as `GetIsEditorLocAlias`, with a Location
            // parameter. (<https://ck.uesp.net/wiki/GetIsEditorLocation>)
            registry.register(ConditionFunctions.locationParameterFunction(
                index: 565,
                name: "GetIsEditorLocation",
                location: { call in ConditionFunctions.editorLocation(call) },
                answer: { store, editor, parameter in
                    ConditionFunctions.isTrue(store.isWithin(editor, ancestor: parameter))
                }
            ))

            // xEdit index 444, `GetInCurrentLocFormList`, parameter 1 `ptFormList`.
            // Returns 1 when the current location or a parent is a location leaf in
            // the supplied list. (<https://ck.uesp.net/wiki/GetInCurrentLocFormList>)
            registry.register(ConditionFunction(
                index: 444,
                name: "GetInCurrentLocFormList",
                parameter1: .formID
            ) { call in
                guard let parameter = call.parameter1 else {
                    return .failure(.unresolvedParameter(444))
                }
                guard
                    let lists = call.context.data.formLists,
                    let sourcePlugin = call.context.data.sourcePlugin,
                    let listID = lists.resolvedID(parameter.asFormID, fromPlugin: sourcePlugin),
                    let flattened = lists.flattened(listID)
                else { return .failure(.unavailableData(.formList)) }
                return ConditionFunctions.currentLocation(call).flatMap { store, current in
                    guard let answer = store.isWithinAny(current, locations: flattened.entries)
                    else { return .failure(.unavailableData(.location)) }
                    return .success(ConditionFunctions.isTrue(answer))
                }
            })

            // xEdit index 562, `LocationHasKeyword`, parameter 1 `ptKeyword`.
            // Returns 1 when the current location carries the keyword; OpenSky's
            // store follows the established parent inheritance rule.
            // (<https://ck.uesp.net/wiki/LocationHasKeyword>)
            registry.register(ConditionFunction(
                index: 562,
                name: "LocationHasKeyword",
                parameter1: .formID
            ) { call in
                guard let parameter = call.parameter1 else {
                    return .failure(.unresolvedParameter(562))
                }
                return ConditionFunctions.currentLocation(call).flatMap { store, current in
                    guard
                        let sourcePlugin = call.context.data.sourcePlugin,
                        let keyword = store.keyword(
                            parameter.asFormID,
                            fromPlugin: sourcePlugin
                        )
                    else { return .failure(.unavailableData(.keyword)) }
                    return .success(ConditionFunctions.isTrue(store.hasKeyword(
                        keyword,
                        in: current
                    )))
                }
            })
        }

        private static func installLocationAliases(
            _ registry: inout ConditionFunctionRegistry
        ) {
            // xEdit index 360, `GetInCurrentLocAlias`, parameter 1 `ptAlias`.
            // Returns 1 when current location is the filled location or its child.
            // (<https://ck.uesp.net/wiki/GetInCurrentLocAlias>)
            registry.register(ConditionFunctions.locationAliasFunction(
                index: 360,
                name: "GetInCurrentLocAlias",
                answer: { store, current, alias in
                    ConditionFunctions.isTrue(store.isWithin(current, ancestor: alias))
                }
            ))

            // xEdit index 567, `GetIsEditorLocAlias`, parameter 1 `ptAlias`.
            // Returns 1 when editor location is the filled location or its child.
            // (<https://ck.uesp.net/wiki/GetIsEditorLocAlias>)
            registry.register(ConditionFunctions.locationAliasFunction(
                index: 567,
                name: "GetIsEditorLocAlias",
                location: { call in ConditionFunctions.editorLocation(call) },
                answer: { store, editor, alias in
                    ConditionFunctions.isTrue(store.isWithin(editor, ancestor: alias))
                }
            ))

            // xEdit index 605, `LocAliasIsLocation`: parameter 1 `ptAlias`,
            // parameter 2 `ptLocation`. True only for the exact filled location.
            // (<https://ck.uesp.net/wiki/LocAliasIsLocation>)
            registry.register(ConditionFunction(
                index: 605,
                name: "LocAliasIsLocation",
                parameter1: .integer,
                parameter2: .formID
            ) { call in
                guard let aliasParameter = call.parameter1, let locationParameter = call.parameter2
                else { return .failure(.unresolvedParameter(605)) }
                guard
                    let store = call.context.data.locations,
                    let alias = call.aliasLocation(aliasParameter),
                    store.location(alias) != nil,
                    let sourcePlugin = call.context.data.sourcePlugin,
                    let location = store.resolvedID(
                        locationParameter.asFormID,
                        fromPlugin: sourcePlugin
                    ),
                    store.location(location) != nil
                else { return .failure(.unavailableData(.location)) }
                return .success(ConditionFunctions.isTrue(alias == location))
            })

            // xEdit index 610, `LocAliasHasKeyword`: parameter 1 `ptAlias`,
            // parameter 2 `ptKeyword`. The CK page is empty; the name and typed
            // signature are the available contract, and parent inheritance is the
            // same `LocationStore` rule used by `LocationHasKeyword`.
            registry.register(ConditionFunction(
                index: 610,
                name: "LocAliasHasKeyword",
                parameter1: .integer,
                parameter2: .formID
            ) { call in
                guard let aliasParameter = call.parameter1, let keywordParameter = call.parameter2
                else { return .failure(.unresolvedParameter(610)) }
                guard
                    let store = call.context.data.locations,
                    let alias = call.aliasLocation(aliasParameter),
                    store.location(alias) != nil,
                    let sourcePlugin = call.context.data.sourcePlugin,
                    let keyword = store.keyword(
                        keywordParameter.asFormID,
                        fromPlugin: sourcePlugin
                    )
                else { return .failure(.unavailableData(.location)) }
                return .success(ConditionFunctions.isTrue(store.hasKeyword(keyword, in: alias)))
            })
        }
    }
}
