// Immutable reference enable and deletion seam for condition evaluation. A package selector
// passes snapshot answers without reaching into the main-actor store.

public import OpenSkyFormatsESM

nonisolated public struct ReferenceEnableResolution: Sendable {
    public static let empty = ReferenceEnableResolution(states: [:])

    private let states: [ReferenceKey: ReferenceEnableState]
    private let deleted: Set<ReferenceKey>

    public init(
        states: [ReferenceKey: ReferenceEnableState], deleted: Set<ReferenceKey> = []
    ) {
        self.states = states
        self.deleted = deleted
    }

    public init(snapshot: WorldStateSnapshot) {
        var states: [ReferenceKey: ReferenceEnableState] = [:]
        var deleted: Set<ReferenceKey> = []
        for entry in snapshot.entries {
            states[entry.key] = entry.delta.component(ReferenceEnableState.self)
            if entry.delta.component(ReferenceDeletionState.self)?.isDeleted == true {
                deleted.insert(entry.key)
            }
        }
        self.init(states: states, deleted: deleted)
    }

    public subscript(key: ReferenceKey) -> ReferenceEnableState? {
        states[key]
    }

    /// Whether the reference was deleted during play.
    public func isDeleted(_ key: ReferenceKey) -> Bool {
        deleted.contains(key)
    }
}
