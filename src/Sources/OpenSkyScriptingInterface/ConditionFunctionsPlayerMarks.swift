// The marks a faction keeps about the player: 193 `GetPCExpelled`, 195
// `GetPCFactionMurder`, 197 `GetPCEnemyofFaction`, and 199 `GetPCFactionAttack`. They need
// no run-on. See docs/skyrim/scripting/condition-functions.md#factions-and-crime.

import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyWorldState

nonisolated extension ScriptedReferenceState {
    /// The player as an enemy of this faction since `day` of `GameClock.daysPassed`.
    public mutating func setPlayerEnemy(_ isEnemy: Bool, day: Float?) {
        setFlag(ScriptedStateName.playerEnemy, isEnemy ? true : nil)
        setValue(ScriptedStateName.playerEnemyDay, isEnemy ? day : nil)
    }

    /// Whether the enemy mark still holds on `day`: it ends 24 game hours after it was set.
    public func isPlayerEnemy(day: Float?) -> Bool {
        guard flag(ScriptedStateName.playerEnemy) == true else { return false }
        guard let day, let since = value(ScriptedStateName.playerEnemyDay) else { return true }
        return day - since < 1
    }
}

nonisolated extension ConditionFunctionsScriptState {
    static func installPlayerMarks(_ registry: inout ConditionFunctionRegistry) {
        registerFlag(193, "GetPCExpelled", ScriptedStateName.playerExpelled, &registry)
        registerFlag(195, "GetPCFactionMurder", ScriptedStateName.playerMurder, &registry)
        registerFlag(199, "GetPCFactionAttack", ScriptedStateName.playerAttack, &registry)
        register(197, "GetPCEnemyofFaction", into: &registry) { state, clock in
            state.isPlayerEnemy(day: clock?.daysPassed)
        }
    }

    private static func registerFlag(
        _ index: UInt16, _ name: String, _ flag: String,
        _ registry: inout ConditionFunctionRegistry
    ) {
        register(index, name, into: &registry) { state, _ in state.flag(flag) == true }
    }

    /// One mark of the parameter faction; no faction gives 0.
    private static func register(
        _ index: UInt16, _ name: String, into registry: inout ConditionFunctionRegistry,
        read: @escaping @Sendable (ScriptedReferenceState, GameClock?) -> Bool
    ) {
        registry.register(ConditionFunction(
            index: index, name: name, parameter1: .formID
        ) { call in
            guard let parameter = call.parameter1 else {
                return .failure(.unresolvedParameter(index))
            }
            guard !parameter.asFormID.isNull else { return .success(0) }
            guard let faction = ConditionFunctions.parameterKey(call, parameter) else {
                return .failure(.unresolvedParameter(index))
            }
            return scriptState(call, of: faction)
                .map { ConditionFunctions.isTrue(read($0, call.context.clock)) }
        })
    }
}
