// The enable state the location records list for placed references: which start
// disabled and which follow an enable parent (docs/formats/locations.md#packed-arrays).

import Foundation
public import OpenSkyFormatsESM

nonisolated public struct LocationEnableLists: Equatable, Sendable {
    public struct Parent: Equatable, Sendable {
        public let reference: ReferenceKey
        /// Any flags byte other than 0: the reference is enabled while the parent is not.
        public let isOpposite: Bool
    }

    /// `LCID` and `ACID` of every location.
    public private(set) var initiallyDisabled: Set<ReferenceKey> = []
    /// `LCEP` and `ACEP` of every location, by the child reference.
    public private(set) var parents: [ReferenceKey: Parent] = [:]

    public static let empty = LocationEnableLists()

    init(initiallyDisabled: Set<ReferenceKey> = [], parents: [ReferenceKey: Parent] = [:]) {
        self.initiallyDisabled = initiallyDisabled
        self.parents = parents
    }

    init(locations: some Sequence<ResolvedLocation>, index: RecordIndex) {
        for location in locations.sorted(by: { $0.id.description < $1.id.description }) {
            let record = location.location
            let key = { (id: FormID) in
                index.resolvedID(id, fromPlugin: location.sourcePlugin)
                    .map(ReferenceKey.init(resolved:))
            }
            let disabled = record.initiallyDisabledReferences
                + record.addedInitiallyDisabledReferences
            initiallyDisabled.formUnion(disabled.compactMap(key))
            // An entry whose parent does not resolve is dropped, as the game drops it.
            for entry in record.enableParents + record.addedEnableParents {
                guard let child = key(entry.reference), let parent = key(entry.parent) else {
                    continue
                }
                parents[child] = Parent(reference: parent, isOpposite: entry.flags != 0)
            }
        }
    }

    /// Whether a reference that is not loaded counts as disabled. The parent rule
    /// comes first, then the saved state, then the initially disabled list
    /// (docs/engine/quest-state.md#dead-and-disabled-outside-the-loaded-area).
    public func isDisabled(
        _ reference: ReferenceKey,
        loadedParentIsDisabled: (ReferenceKey) -> Bool?,
        savedIsEnabled: (ReferenceKey) -> Bool?
    ) -> Bool {
        if let parent = parents[reference] {
            guard let disabled = loadedParentIsDisabled(parent.reference) else { return false }
            return disabled != parent.isOpposite
        }
        if let enabled = savedIsEnabled(reference) {
            return !enabled
        }
        return initiallyDisabled.contains(reference)
    }
}
