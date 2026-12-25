// Whether a condition runs on an actor at all. Many functions answer 0 for anything else.
// See docs/skyrim/scripting/conditions.md#when-a-function-cannot-answer.

public import OpenSkyFormatsESM
import OpenSkyWorldState

nonisolated extension ConditionCall {
    /// True for a known reference that is no actor. An unknown reference gives false.
    public func isKnownNonActor(_ key: ReferenceKey) -> Bool {
        guard key.namingPlayer != .player, let entry = context.references[key] else {
            return false
        }
        return entry.placedActor == nil
    }
}
