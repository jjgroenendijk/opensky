// The persistent placements an `XESP` link may name. A parent is persistent, and it
// can be an object or an actor (CK wiki, "Enable Parent"). See docs/skyrim/physics/traps.md.

public import OpenSkyFormatsESM
import OpenSkyWorldState

nonisolated public struct EnableParentPool: Sendable {
    public var references: [FormID: PlacedReference]
    public var actors: [FormID: PlacedActor]

    public init(
        references: [FormID: PlacedReference] = [:],
        actors: [FormID: PlacedActor] = [:]
    ) {
        self.references = references
        self.actors = actors
    }
}

nonisolated extension CellSceneBuilder.CellReferenceBuilder {
    /// Finds a parent in the build's own `entries` first, then in `pool`.
    func enableResolver(
        entries: [FormID: RuntimeReferenceEntry],
        pool: EnableParentPool,
        deltas: [ReferenceKey: ReferenceStateDelta]
    ) -> EnableParentResolver {
        EnableParentResolver(deltas: deltas) { formID in
            if let entry = entries[formID] {
                return entry
            }
            if let reference = pool.references[formID] {
                return runtimeEntry(
                    formID: formID, isPersistent: true, record: .reference(reference)
                )
            }
            return pool.actors[formID].flatMap {
                runtimeEntry(
                    formID: formID,
                    isPersistent: true,
                    record: .actor($0)
                )
            }
        }
    }
}
