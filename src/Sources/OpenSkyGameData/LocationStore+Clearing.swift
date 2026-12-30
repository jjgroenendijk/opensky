// The boss check that turns a location cleared or not cleared
// (docs/skyrim/quests/cleared-locations.md).

import OpenSkyFormatsCore
public import OpenSkyFormatsESM

/// What the boss check reads of one boss reference.
nonisolated public enum LocationBossState: Equatable, Sendable {
    /// Left out of the count.
    case disabled
    case alive
    case dead

    /// Game hours a death counts for a check with a stamp.
    static let deathHours = 240
    static let deathHoursWhenCleared = 720

    /// A dead boss counts as alive once its death is too old for the check's `stamp`. A
    /// check without a stamp, and a death without an hour, never age.
    public static func afterDeath(at hour: Int?, stamp: Int?, isCleared: Bool) -> Self {
        guard let hour, let stamp else { return .dead }
        return stamp - hour <= (isCleared ? deathHoursWhenCleared : deathHours) ? .dead : .alive
    }
}

nonisolated extension LocationStore {
    /// The locations that list `reference` as a boss.
    public func locations(withBoss reference: ReferenceKey) -> [ResolvedFormID] {
        bossLocations[reference.namingPlayer] ?? []
    }

    /// Whether `location` is cleared by its bosses; nil keeps the state it has, because
    /// no boss counts.
    public func clearedState(
        of location: ResolvedFormID, boss: (ReferenceKey) -> LocationBossState
    ) -> Bool? {
        guard let bossType else { return nil }
        let counted = specialReferences(ofType: bossType, in: location).map(boss)
            .filter { $0 != .disabled }
        return counted.isEmpty ? nil : counted.allSatisfy { $0 == .dead }
    }

    /// Whether `location` itself carries the clearable keyword. Parent locations do not
    /// count here.
    public func isClearable(_ location: ResolvedFormID) -> Bool {
        guard let clearableKeyword, let resolved = self.location(location) else { return false }
        return resolved.location.keywords.keywords.contains { raw in
            resolvedID(raw, fromPlugin: resolved.sourcePlugin).map {
                sameIdentity($0, clearableKeyword)
            } ?? false
        }
    }

    /// Each clearable location by its world marker (`LCTN` `MNAM`), the map marker that
    /// stands for it.
    public func clearableLocationsByMarker() -> [ReferenceKey: ResolvedFormID] {
        var result: [ReferenceKey: ResolvedFormID] = [:]
        for resolved in locations.values where isClearable(resolved.id) {
            guard
                let marker = marker(resolved.location.worldMarker, of: resolved)
            else { continue }
            result[marker] = resolved.id
        }
        return result
    }

    /// The world marker (`LCTN` `MNAM`), where a package goes that names the location.
    public func worldMarker(of id: ResolvedFormID) -> ReferenceKey? {
        location(id).flatMap { marker($0.location.worldMarker, of: $0) }
    }

    /// The reference where the player's last ridden horse waits (`LCTN` `NAM0`).
    public func horseMarker(of id: ResolvedFormID) -> ReferenceKey? {
        location(id).flatMap { marker($0.location.horseMarker, of: $0) }
    }

    /// The marker is in the FormID space of the plugin that wrote the location.
    private func marker(_ raw: FormID?, of resolved: ResolvedLocation) -> ReferenceKey? {
        raw.flatMap { resolvedID($0, fromPlugin: resolved.sourcePlugin) }
            .map(ReferenceKey.init(resolved:))
    }

    static func locations(
        listing type: ReferenceKey?,
        in locations: some Sequence<ResolvedLocation>,
        index: RecordIndex
    ) -> [ReferenceKey: [ResolvedFormID]] {
        guard let type else { return [:] }
        var result: [ReferenceKey: [ResolvedFormID]] = [:]
        for resolved in locations {
            let key = { (raw: FormID) in
                index.resolvedID(raw, fromPlugin: resolved.sourcePlugin)
                    .map(ReferenceKey.init(resolved:))
            }
            let place = resolved.location
            let removed = Set(place.removedSpecialReferences.compactMap(key))
            for special in place.specialReferences + place.addedSpecialReferences
                where key(special.type) == type
            {
                guard let reference = key(special.reference), !removed.contains(reference)
                else { continue }
                result[reference.namingPlayer, default: []].append(resolved.id)
            }
        }
        return result
    }
}
