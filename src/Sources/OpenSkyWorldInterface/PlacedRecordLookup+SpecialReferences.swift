// What the placed references of plugins after the master files change in the ref type lists
// of locations (docs/skyrim/quests/alias-fills.md#location-alias-reference).

import OpenSkyFormatsCore
import OpenSkyFormatsESM
public import OpenSkyGameData

nonisolated extension PlacedRecordLookup {
    /// One change per reference with an `XLRL`, in FormID order.
    public func specialReferenceChanges() -> [SpecialReferenceChange] {
        index.placedAfterMasters().compactMap { child, isHeldByMaster in
            let found = child.record
            guard
                let key = resolver.resolve(found.formID).map(ReferenceKey.init(resolved:)),
                let details = placedDetails(of: found),
                let location = details.links["XLRL"].flatMap(resolver.resolve)
            else { return nil }
            let types = found.record.isDeleted ? [] : details.locationRefTypes
            return SpecialReferenceChange(
                reference: key, location: location,
                types: Set(
                    types.compactMap { resolver.resolve($0) }
                        .map(ReferenceKey.init(resolved:))
                ),
                replacesEntry: isHeldByMaster, isPersistent: child.isPersistent
            )
        }
    }

    private func placedDetails(of found: LoadOrderRecord) -> PlacedReferenceDetails? {
        found.record.type == "ACHR"
            ? attempt { try found.decode(PlacedActor.init(record:)) }?.details
            : attempt { try found.decode(PlacedReference.init(record:)) }?.details
    }
}
