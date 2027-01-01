// The unique actors that the location records list, which an alias fill finds without
// their cell (docs/skyrim/quests/alias-search.md#find-matching-reference).

public import OpenSkyFormatsESM

/// One `LCUN` or `ACUN` entry.
nonisolated public struct ListedUniqueActor: Equatable, Sendable {
    public let base: ReferenceKey
    public let reference: ReferenceKey
    /// The location whose list holds the entry.
    public let location: ResolvedFormID
    /// Both FormIDs as the location's plugin spells them.
    public let rawBase: FormID
    public let rawReference: FormID

    /// The entries of `locations` in their order, each reference once, without the actors
    /// that `RCUN` takes out of its location.
    static func all(in locations: [ResolvedLocation], index: RecordIndex) -> [Self] {
        var seen: Set<ReferenceKey> = []
        return locations.flatMap { resolved -> [Self] in
            let place = resolved.location
            let key = { (raw: FormID) in
                index.resolvedID(raw, fromPlugin: resolved.sourcePlugin)
                    .map(ReferenceKey.init(resolved:))
            }
            let removed = Set(place.removedUniqueActors.compactMap(key))
            return (place.uniqueActors + place.addedUniqueActors).compactMap { actor in
                guard
                    let base = key(actor.actorBase), let reference = key(actor.actorReference),
                    !removed.contains(reference), seen.insert(reference).inserted
                else { return nil }
                return Self(
                    base: base, reference: reference, location: resolved.id,
                    rawBase: actor.actorBase, rawReference: actor.actorReference
                )
            }
        }
    }
}
