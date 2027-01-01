// The fill types of a location alias. The tests of each type are in
// docs/skyrim/quests/alias-fills.md#location-aliases.

import OpenSkyConditions
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyQuestsInterface

nonisolated extension QuestAliasFillPass {
    mutating func fillLocation(_ alias: Quest.Alias) {
        switch alias.fillType {
        case .fromEvent:
            fillLocationFromEvent(alias)
        case .externalAlias:
            let found = externalTable(of: alias).flatMap { table in
                alias.externalAlias.flatMap { table.location(forAlias: UInt32(bitPattern: $0)) }
            }
            settle(alias, with: found, else: .unresolvedLocation)
        case .specificLocation where locations != nil:
            let found = alias.forcedLocation.flatMap {
                locations?.resolve($0, fromPlugin: resolver.pluginName)?.id
            }
            guard let found else {
                fail(alias, .unresolvedLocation)
                return
            }
            settle(alias, with: admits(found, for: alias, testsCleared: false) ? found : nil)
        case .referenceAliasLocation where scope != nil && locations != nil:
            let found = locationOfReference(alias)
            settle(alias, with: found.flatMap {
                admits($0, for: alias, testsCleared: true) ? $0 : nil
            })
        case .none where scope != nil && !alias.matchConditions.conditions.isEmpty:
            settle(alias, with: matchingLocation(alias))
        default:
            skipped.note(.locationAlias)
        }
    }

    private mutating func settle(
        _ alias: Quest.Alias, with location: ResolvedFormID?,
        else reason: QuestAliasSkipKind = .noMatch
    ) {
        guard let location else {
            fail(alias, reason)
            return
        }
        state = state.fillingLocation(alias.id, with: location)
        if let forced = alias.forceIntoAlias, forced >= 0 {
            state = state.fillingLocation(UInt32(bitPattern: forced), with: location)
        }
    }

    private mutating func fillLocationFromEvent(_ alias: Quest.Alias) {
        guard
            let event, let member = eventMember(of: alias), let location = event.location(member)
        else {
            fail(alias, .unresolvedReference)
            return
        }
        let passes = conditionsPass(alias, standingIn: location)
            && admits(location, for: alias, testsCleared: true)
        settle(alias, with: passes ? location : nil)
    }

    private func admits(
        _ location: ResolvedFormID, for alias: Quest.Alias, testsCleared: Bool
    ) -> Bool {
        scope?.admits(location, for: alias, testsCleared: testsCleared) ?? true
    }

    /// The conditions with a stand-in object at the map marker of `location`.
    private func conditionsPass(
        _ alias: Quest.Alias, standingIn location: ResolvedFormID
    ) -> Bool {
        guard let scope, !alias.matchConditions.conditions.isEmpty else { return true }
        return scope.match(alias, quest: quest, filled: state).conditionsPass(
            in: location, at: scope.search.marker(of: location) ?? .zero
        )
    }

    /// The location of the reference `ALFA` holds, or with a `KNAM` keyword the nearest of
    /// it and its parents that has the keyword.
    private func locationOfReference(_ alias: Quest.Alias) -> ResolvedFormID? {
        guard
            let locations, let scope, let raw = alias.aliasReference, raw >= 0,
            let reference = state.reference(forAlias: UInt32(raw)),
            let place = scope.search.location(of: reference)
        else { return nil }
        guard let keyword = alias.keyword else { return place }
        guard let wanted = locations.keyword(keyword, fromPlugin: resolver.pluginName) else {
            return nil
        }
        return locations.nearestLocation(from: place, carrying: wanted)
    }

    /// Find Matching Location: a random match that is not cleared. The cleared matches count
    /// only when no other match exists before the reuse rule. All candidates share one
    /// stand-in, so one without a marker is tested at the last marker before it.
    private mutating func matchingLocation(_ alias: Quest.Alias) -> ResolvedFormID? {
        guard let scope, let locations else { return nil }
        let match = scope.match(alias, quest: quest, filled: state)
        var position = SIMD3<Float>.zero
        let found = locations.orderedLocations.filter { candidate in
            guard scope.admits(candidate, for: alias, testsCleared: true) else { return false }
            position = scope.search.marker(of: candidate) ?? position
            return match.conditionsPass(in: candidate, at: position)
        }
        let open = found.filter { !scope.search.clears($0) }
        let pool = open.isEmpty ? found : open
        guard !alias.flags.contains(.allowReuseInQuest) else { return randomPick(from: pool) }
        let held = Set(state.locationFills.map(\.location))
        return randomPick(from: pool.filter { !held.contains($0) })
    }
}
