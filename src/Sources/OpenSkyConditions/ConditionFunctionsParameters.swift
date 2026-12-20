// Reference parameters, shared by every feature's condition functions.

public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldState

nonisolated extension ConditionFunctions {
    /// The reference parameter 1 names: an alias fill under `useAliases`, else a FormID.
    /// A null parameter 1 names the other reference of the run-on.
    /// See docs/skyrim/scripting/conditions.md#the-other-reference.
    public static func parameterReference(_ call: ConditionCall) -> ReferenceKey? {
        guard let parameter = call.parameter1, parameter.rawValue != 0 else {
            return call.otherReference()
        }
        return parameterReference(call, parameter)
    }

    /// The same resolution for either parameter word. `GetFactionRankDifference`
    /// takes its faction from #1 and its actor from #2.
    public static func parameterReference(
        _ call: ConditionCall,
        _ parameter: Condition.Parameter?
    ) -> ReferenceKey? {
        guard let parameter else { return nil }
        if call.condition.flags.contains(.useAliases) {
            return call.aliasReference(parameter)
        }
        if let entry = call.referenceEntry(parameter.asFormID) {
            return entry.key
        }
        // `PlayerRef` has no placed entry in the index, but it is a valid actor parameter.
        return call.namesPlayer(parameter.asFormID) ? .player : nil
    }
}

nonisolated extension ConditionFunctions {
    /// The reference a parameter names, even when it is not resident: an alias fill,
    /// an indexed placement, or the FormID resolved to its key. `PlayerRef` is `.player`.
    public static func parameterKey(
        _ call: ConditionCall,
        _ parameter: Condition.Parameter?
    ) -> ReferenceKey? {
        guard let parameter else { return nil }
        if call.condition.flags.contains(.useAliases) {
            return call.aliasReference(parameter)
        }
        let id = parameter.asFormID
        if let entry = call.referenceEntry(id) {
            return entry.key.namingPlayer
        }
        if
            let target = call.context.formIDTranslation?.target,
            let key = ReferenceKey.resolve(id, using: target)
        {
            return key.namingPlayer
        }
        guard
            let plugin = call.context.data.sourcePlugin,
            let resolved = call.context.data.keywords?.resolvedID(id, fromPlugin: plugin)
        else { return nil }
        return ReferenceKey(resolved: resolved).namingPlayer
    }
}
