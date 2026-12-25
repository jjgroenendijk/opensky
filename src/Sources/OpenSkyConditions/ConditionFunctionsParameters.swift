// Reference parameters, shared by every feature's condition functions.

public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldState

nonisolated extension ConditionFunctions {
    /// The reference parameter 1 names: an alias fill under `useAliases`, else a FormID.
    /// A null parameter 1 names the other reference of the run-on.
    /// See docs/skyrim/scripting/conditions.md#the-other-reference.
    public static func parameterReference(_ call: ConditionCall) -> ReferenceKey? {
        guard namesReference(call) else { return call.otherReference() }
        return parameterReference(call, call.parameter1)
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
    /// Whether parameter 1 names a reference itself. Under `useAliases` a 0 is alias 0, and
    /// under `usePackData` it is package data 0, so neither is null.
    public static func namesReference(_ call: ConditionCall) -> Bool {
        guard let parameter = call.parameter1 else { return false }
        return parameter.rawValue != 0
            || !call.condition.flags.isDisjoint(with: [.useAliases, .usePackData])
    }

    /// Whether parameter 1, which gave no reference, stands for "no reference": a null one, and
    /// under `useAliases` an empty alias. Without a quest the alias number stays, so only 0 does.
    /// See docs/skyrim/scripting/conditions.md#the-other-reference.
    static func meansNoReference(_ call: ConditionCall) -> Bool {
        guard namesReference(call) else { return true }
        return call.condition.flags.contains(.useAliases)
            && (call.context.aliasQuest != nil || call.parameter1?.rawValue == 0)
    }

    /// Parameter 1 as `parameterKey` reads it, or the other reference when it is null.
    /// See docs/skyrim/scripting/conditions.md#the-other-reference.
    public static func referenceParameterKey(_ call: ConditionCall) -> ReferenceKey? {
        guard namesReference(call) else { return call.otherReference()?.namingPlayer }
        return parameterKey(call, call.parameter1)
    }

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
        return key(of: parameter.asFormID, call)
    }

    /// The reference a FormID of the condition names, also when no loaded cell holds it.
    public static func key(of id: FormID, _ call: ConditionCall) -> ReferenceKey? {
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
