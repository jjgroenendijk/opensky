// Whether an actor's path may use a door, from the door's state and its lock
// (docs/engine/navigation.md#search).

public import OpenSkyFormatsESM

nonisolated public enum ActorDoorRule: Sendable {
    /// A missing, disabled, or deleted door is refused. An unlocked door passes. A locked
    /// door passes only for an actor that carries its key.
    public static func mayPass(
        isPresent: Bool, isLocked: Bool, key: FormID?, carries: (FormID) -> Bool
    ) -> Bool {
        guard isPresent else { return false }
        guard isLocked else { return true }
        return key.map(carries) ?? false
    }
}
