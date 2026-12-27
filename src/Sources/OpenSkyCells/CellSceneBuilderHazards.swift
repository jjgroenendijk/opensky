// `PHZD` placed hazards and `PGRE` trap runes of one cell, kept only while their enable
// state allows. Trap hazards hang off an `XESP` parent the trap script enables, so they
// share the reference resolver. See docs/skyrim/physics/traps.md and
// docs/skyrim/formats/hazards.md.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyWorldState

/// One enabled `PHZD` or `PGRE` of a built cell.
nonisolated public struct CellHazard: Equatable, Sendable {
    public let key: ReferenceKey
    /// The `HAZD` it places, or the `PROJ` of a `PGRE`, resolved through the load order.
    public let hazardKey: ReferenceKey?
    public let position: SIMD3<Float>
    public let enableParent: EnableParent?
    /// A `PGRE` trap rune rather than a `PHZD` hazard.
    public var isRune: Bool
    /// `XOWN`, else the cell's owner. A rune spares the members of an owning faction.
    public var owner: ReferenceKey?
    /// The reference's angles, radians.
    public var rotation = SIMD3<Float>.zero
    /// `XSCL`: the model's size only, never the radius or the collision.
    public var scale: Float = 1
}

/// The enabled hazards and runes of a cell, and their entries in its reference index, so
/// their scripts attach as any placed reference's do.
nonisolated public struct CellHazards {
    public var hazards: [CellHazard] = []
    public var entries: [RuntimeReferenceEntry] = []
}

nonisolated extension CellSceneBuilder.CellHazardBuilder {
    /// The enabled `PHZD` and `PGRE` records every plugin stores under `cell`.
    nonisolated public func collectHazards(
        in cell: FoundCell,
        resolved: EffectiveReferences,
        parentPool: EnableParentPool = EnableParentPool()
    ) -> CellHazards {
        let placed = (["PHZD", "PGRE"] as [FourCC])
            .flatMap { type in
                owner.recordIndex.mergingLater(
                    (
                        basePlaced(type, in: cell.children),
                        owner.recordIndex.laterChildren(of: FormID(cell.formID), type: type)
                    ),
                    formID: \.formID
                ) {
                    try $0.record.decode(PlacedProjectile.init(record:))
                } failed: { _ in }
            }
        let byFormID = owner.referenceBuilder.states.entriesByFormID(resolved.entries)
        let enable = owner.referenceBuilder.enableResolver(
            entries: byFormID,
            pool: parentPool,
            deltas: resolved.deltas
        )
        var result = CellHazards()
        for placed in placed {
            guard
                let key = ReferenceKey.resolve(placed.formID, using: owner.formIDResolver),
                enable.isEnabled(
                    key: key,
                    initiallyDisabled: placed.isInitiallyDisabled,
                    link: placed.enableParent
                )
            else { continue }
            var hazard = CellHazard(
                key: key,
                hazardKey: ReferenceKey.resolve(placed.base, using: owner.formIDResolver),
                position: placed.placement.position,
                enableParent: placed.enableParent,
                isRune: placed.recordType == "PGRE"
            )
            hazard.owner = (placed.owner ?? cell.cell.owner)
                .flatMap { ReferenceKey.resolve($0, using: owner.formIDResolver) }
            hazard.rotation = placed.placement.rotation
            hazard.scale = placed.scale.isFinite && placed.scale > 0 ? placed.scale : 1
            result.hazards.append(hazard)
            result.entries.append(RuntimeReferenceEntry(
                key: key, formID: placed.formID, isPersistent: false, record: .projectile(placed)
            ))
        }
        return result
    }

    /// The first plugin's live records of `type`; one that does not decode is skipped.
    nonisolated private func basePlaced(
        _ type: FourCC, in cellChildren: ESMGroup?
    ) -> [PlacedProjectile] {
        guard
            let cellChildren,
            let children = owner.records.childrenOrSkip(cellChildren) else { return [] }
        var hazards: [PlacedProjectile] = []
        for case let .group(group) in children {
            guard let records = owner.records.childrenOrSkip(group) else { continue }
            for case let .record(record) in records
                where record.type == type && !record.isDeleted
            {
                if let placed = attempt({ try PlacedProjectile(record: record) }) {
                    hazards.append(placed)
                }
            }
        }
        return hazards
    }
}
