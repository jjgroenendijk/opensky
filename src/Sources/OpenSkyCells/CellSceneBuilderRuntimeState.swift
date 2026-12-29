// Applies runtime state during a cell build: the single point where plugin data meets
// the `WorldStateSnapshot`. Rendering and collision use the same effective placements,
// so a moved object's mesh and collider agree. Deltas come from a dictionary built once
// per build. See docs/opensky/saves/runtime-state.md.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyWorldState

/// One cell's references as a build should place them: the index entries every
/// placement keeps, the deltas that applied to them, and the effective set that
/// reaches render and collision.
nonisolated public struct EffectiveReferences: Sendable {
    /// Index entries for every reference the plugin placed, including ones
    /// runtime state hides: an object a script disabled still exists.
    public let entries: [RuntimeReferenceEntry]
    /// This build's snapshot, flattened for repeated lookup.
    public let deltas: [ReferenceKey: ReferenceStateDelta]
    /// What render and collision both place. Both read this one array, so a
    /// moved object's collision shape follows its mesh.
    public let references: [PlacedReference]

    /// The FormIDs of the references that ride a vehicle.
    public var vehicleFollowers: Set<UInt32> {
        Set(entries.compactMap { entry in
            deltas[entry.key]?.component(ReferenceVehicleLink.self) == nil
                ? nil : entry.formID.rawValue
        })
    }

    /// The FormIDs of the references that a script fades in or out.
    public var fadingReferences: Set<UInt32> {
        Set(entries.compactMap { entry in
            deltas[entry.key]?.component(ReferenceFadeState.self) == nil
                ? nil : entry.formID.rawValue
        })
    }

    /// The motion types scripts set, by the FormID each reference was placed under.
    public var motionTypes: [FormID: ReferenceMotionType] {
        entries.reduce(into: [:]) { types, entry in
            types[entry.formID] = deltas[entry.key]?.component(ReferenceMotionType.self)
        }
    }
}

nonisolated extension CellSceneBuilder.CellReferenceStateBuilder {
    /// Keys `entries` by the FormID a placement was authored under.
    nonisolated public func entriesByFormID(
        _ entries: [RuntimeReferenceEntry]
    ) -> [FormID: RuntimeReferenceEntry] {
        var result: [FormID: RuntimeReferenceEntry] = [:]
        result.reserveCapacity(entries.count)
        for entry in entries {
            result[entry.formID] = entry
        }
        return result
    }

    /// Indexes `refs`, adds spawned objects for `location`, and resolves them against
    /// `state`, shared by exterior and interior builds. Spawns join before
    /// `applyRuntimeState`, so a moved or hidden drop follows the same rules.
    /// `parentPool` holds references outside the cell an `XESP` link may name.
    nonisolated public func effectiveReferences(
        _ references: (refs: [PlacedReference], collected: [CollectedReference]),
        state: WorldStateSnapshot,
        location: CellSceneLocation,
        worldspace: String? = nil,
        parentPool: EnableParentPool = EnableParentPool(),
        counts: inout BuildCounts
    ) -> EffectiveReferences {
        let (refs, collected) = references
        let spawned = owner.actorBuilder.spawns.spawnedReferences(
            in: location,
            worldspace: worldspace,
            state: state,
            counts: &counts
        )
        let deltas = state.deltasByKey()
        let placed = relocating(refs, into: (location, worldspace), deltas: deltas)
        let entries = owner.referenceBuilder
            .referenceEntries(refs: placed, collected: collected) + spawned.entries
        return EffectiveReferences(
            entries: entries,
            deltas: deltas,
            references: applyRuntimeState(
                refs: placed + spawned.references,
                entries: entries,
                deltas: deltas,
                parentPool: parentPool,
                counts: &counts
            )
        )
    }

    /// The references a build places, with runtime deltas. Disabled or deleted ones are
    /// dropped and counted; a transform override replaces DATA and XSCL. References with
    /// no entry in `entries` (unresolvable FormID) pass through.
    nonisolated public func applyRuntimeState(
        refs: [PlacedReference],
        entries: [RuntimeReferenceEntry],
        deltas: [ReferenceKey: ReferenceStateDelta],
        parentPool: EnableParentPool = EnableParentPool(),
        counts: inout BuildCounts
    ) -> [PlacedReference] {
        guard !refs.isEmpty else { return refs }
        let entriesByFormID = entriesByFormID(entries)
        let enable = owner.referenceBuilder.enableResolver(
            entries: entriesByFormID,
            pool: parentPool,
            deltas: deltas
        )
        var effective: [PlacedReference] = []
        effective.reserveCapacity(refs.count)
        for ref in refs {
            guard let entry = entriesByFormID[ref.formID] else {
                effective.append(ref)
                continue
            }
            let resolved = ReferenceState(baseline: entry).applying(deltas[entry.key])
            if enable.hasUnresolvedParent(entry) {
                counts.unresolvedEnableParents += 1
            }
            guard !resolved.deletion.isDeleted else {
                counts.runtimeDeleted += 1
                CellSceneBuilder.logger.info(
                    "REFR \(ref.formID.description, privacy: .public): deleted at runtime, skipped"
                )
                continue
            }
            guard enable.isEnabled(entry) else {
                if resolved.overriddenKinds.contains(.enableState) {
                    counts.runtimeDisabled += 1
                } else {
                    counts.baselineDisabled += 1
                }
                continue
            }
            // An attached child goes with its parent's model
            // (docs/skyrim/formats/placed-references.md).
            if let parentID = ref.details.links["XATR"], let parent = entriesByFormID[parentID] {
                let parentState = ReferenceState(baseline: parent).applying(deltas[parent.key])
                guard !parentState.deletion.isDeleted, enable.isEnabled(parent) else {
                    counts.runtimeDisabled += 1
                    continue
                }
            }
            var placed = ref
            let damage = deltas[entry.key]?.component(ReferenceDamageModel.self)
            placed.modelOverride = damage?.path ?? ref.modelOverride
            placed.damageStage = damage?.stage
            if resolved.overriddenKinds.contains(.transform) {
                placed.placement = resolved.transform.placement
                placed.scale = resolved.transform.scale
            }
            effective.append(placed)
        }
        return effective
    }

    /// `entry`'s plugin baseline with this build's delta laid over it. The
    /// baseline is re-derived from the decoded record, never cached, so it
    /// cannot go stale against a reloaded plugin.
    nonisolated func resolvedRuntimeState(
        for entry: RuntimeReferenceEntry,
        deltas: [ReferenceKey: ReferenceStateDelta]
    ) -> ReferenceState {
        ReferenceState(baseline: entry).applying(deltas[entry.key])
    }
}
