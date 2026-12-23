// Whether an actor stands in water that hurts it, read when a condition asks.
// See docs/skyrim/scripting/condition-functions-states.md#sneaking-sprinting-and-water.

public import OpenSkyConditions
public import OpenSkyFormatsESM

nonisolated public struct ActorWaterResolution: ConditionResolution, Sendable {
    public static let empty = ActorWaterResolution(lookup: nil)

    private let lookup: (@MainActor @Sendable (ReferenceKey) -> Bool?)?

    /// Conditions run on the main actor, as the whole simulation does.
    public init(lookup: (@MainActor @Sendable (ReferenceKey) -> Bool?)?) {
        self.lookup = lookup
    }

    /// Nil for an actor that is not loaded.
    public func isInDangerousWater(_ actor: ReferenceKey) -> Bool? {
        guard let lookup else { return nil }
        return MainActor.assumeIsolated { lookup(actor) }
    }
}
