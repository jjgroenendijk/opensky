// The fill types of a reference alias. Which flag rules each one obeys is in
// docs/skyrim/quests/alias-search.md#flags-by-fill-type.

import OpenSkyConditions
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyQuestsInterface
import OpenSkyWorldState

nonisolated extension QuestAliasFillPass {
    /// Whether a Find Matching Reference search fills this reference alias.
    func searchesMatches(_ alias: Quest.Alias) -> Bool {
        alias.fillType == .none && scope != nil && !alias.matchConditions.conditions.isEmpty
    }

    mutating func fillReference(_ alias: Quest.Alias) {
        switch alias.fillType {
        case .specificReference:
            fillSpecific(alias)
        case .uniqueActor where locations != nil:
            settle(alias, with: uniqueActor(of: alias))
        case .locationAliasReference where locations != nil:
            settle(alias, with: locationReference(of: alias))
        case .externalAlias:
            let found = externalTable(of: alias).flatMap { table in
                alias.externalAlias.flatMap { table.reference(forAlias: UInt32(bitPattern: $0)) }
            }
            settle(alias, with: found.flatMap { conditionsPass(alias, on: $0) ? $0 : nil })
        case .fromEvent:
            fillFromEvent(alias)
        case .createReferenceToObject:
            noteCreation(alias)
        case .nearAlias:
            fillNear(alias)
        default:
            // Filled by script, or nothing here can answer it: never a start failure.
            skipped.note(.unsupportedFillType(alias.fillType))
        }
    }

    private mutating func fillSpecific(_ alias: Quest.Alias) {
        guard
            let key = alias.forcedReference
                .flatMap({ ReferenceKey.resolve($0, using: resolver)?.namingPlayer })
        else {
            fail(alias, .unresolvedReference)
            return
        }
        let isFree = alias.flags.contains(.allowReserved) || scope.map {
            !isReserved(key, for: alias)
                && (!$0.search.deletes(key) || $0.search.respawnIsDue(key))
        } ?? true
        settle(alias, with: isFree && conditionsPass(alias, on: key) ? key : nil)
    }

    private mutating func fillFromEvent(_ alias: Quest.Alias) {
        guard
            let event, let member = eventMember(of: alias), let key = event.reference(member)
        else {
            fail(alias, .unresolvedReference)
            return
        }
        let passes = !isReserved(key, for: alias) && conditionsPass(alias, on: key)
        settle(alias, with: passes ? key : nil)
    }

    /// `ALUA`: the actor in memory first, when its base is Unique, then the first location list
    /// entry with that base,
    /// which decides also when a rule refuses it.
    private func uniqueActor(of alias: Quest.Alias) -> ReferenceKey? {
        guard
            let locations, conditionsPass(alias, on: .player),
            let base = alias.uniqueActor.flatMap({ ReferenceKey.resolve($0, using: resolver) })
        else { return nil }
        let inMemory = (locations.persistentActorReferences[base]
            ?? scope?.search.loadedActor(ofBase: base))
            .flatMap { scope?.search.hasUniqueBase($0) == false ? nil : $0 }
        guard let key = inMemory ?? locations.listedUniqueActorReferences[base] else { return nil }
        guard let scope else { return key }
        guard inMemory == nil || !scope.search.deletes(key), !isReserved(key, for: alias)
        else { return nil }
        return admitsState(of: key, for: alias) ? key : nil
    }

    /// `ALFA` names a location alias and `ALRT` the ref type of the location's own lists.
    private mutating func locationReference(of alias: Quest.Alias) -> ReferenceKey? {
        guard
            let locations, conditionsPass(alias, on: .player),
            let raw = alias.aliasReference, raw >= 0,
            let place = state.location(forAlias: UInt32(raw)),
            let type = alias.referenceType.flatMap({ ReferenceKey.resolve($0, using: resolver) })
        else { return nil }
        let changes = scope?.search.listChangesInMemory() ?? []
        let candidates = locations.specialReferences(
            ofType: type, in: place, changes: changes
        ).filter { key in
            guard alias.flags.contains(.allowReuseInQuest) || !state.holds(key) else {
                return false
            }
            guard let search = scope?.search else { return true }
            return admits(search.listEntryState(of: key), for: alias)
                && !isReserved(key, for: alias)
                && (alias.flags.contains(.allowDestroyed) || !search.destroys(key))
        }
        return randomPick(from: candidates)
    }

    private func isReserved(_ key: ReferenceKey, for alias: Quest.Alias) -> Bool {
        !alias.flags.contains(.allowReserved) && scope?.reserved.contains(key) == true
    }

    /// The dead and disabled rules, for a reference that may be loaded or not.
    private func admitsState(of key: ReferenceKey, for alias: Quest.Alias) -> Bool {
        guard let scope else { return true }
        return admits(scope.search.state(of: key), for: alias)
    }

    private func admits(
        _ state: (isDead: Bool, isDisabled: Bool), for alias: Quest.Alias
    ) -> Bool {
        (!state.isDead || alias.flags.contains(.allowDead))
            && (!state.isDisabled || alias.flags.contains(.allowDisabled))
    }

    /// `ALCA` low 16 bits name the target alias. An empty target leaves this alias empty,
    /// and a leveled list is rolled here, where an empty roll fails the alias.
    private mutating func noteCreation(_ alias: Quest.Alias) {
        guard let base = alias.createdObject, let at = alias.createAt else {
            skipped.note(.unsupportedFillType(alias.fillType))
            return
        }
        guard
            conditionsPass(alias, on: .player),
            let anchor = state.reference(forAlias: at & 0xFFFF)
        else {
            fail(alias, .noMatch)
            return
        }
        let translated = translation?(base) ?? base
        guard let rolled = scope.map({ $0.search.rolls(translated) }) ?? translated else {
            fail(alias, .noMatch)
            return
        }
        creations.append(QuestAliasCreation(
            aliasID: alias.id,
            base: rolled,
            anchor: anchor,
            isInsideAnchor: at & Quest.Alias.createInFlag != 0,
            levelModifier: alias.createLevel.map(Int32.init(bitPattern:)),
            startsDisabled: alias.flags.contains(.createdDisabled)
        ))
    }
}

nonisolated extension QuestAliasFillPass {
    /// Find Matching Reference. The steps and their order are in
    /// docs/skyrim/quests/alias-search.md#find-matching-reference. A miss fails a required
    /// alias only when every step that applies has run. Returns false when the time ran out.
    mutating func fillMatching(_ alias: Quest.Alias, hasTime: () -> Bool) -> Bool {
        guard let scope else { return true }
        let loaded = loadedCandidates ?? scope.search.searchedReferences()
        loadedCandidates = loaded
        let isLimited = alias.flags.contains(.matchInLoadedArea)
        let outside = isLimited ? nil : scope.search.outsideLoadedArea()
        let listed = isLimited ? nil : scope.search.listedOutsideMemory()
        var search = progress ?? QuestAliasSearchProgress(candidates: loaded)
        progress = nil
        while search.step != .done {
            let place = switch search.step {
            case .loaded: scope.search
            case .outside: outside
            case .listed, .done: listed
            }
            guard test(alias, in: &search, of: place, hasTime: hasTime) else {
                progress = search
                return false
            }
            switch search.step {
            case .loaded:
                search.advance(to: .outside, candidates: outside?.searchedReferences() ?? [])
            case .outside:
                search.advance(to: .listed, candidates: listed?.searchedReferences() ?? [])
                if listed != nil, !hasTime() {
                    progress = search
                    return false
                }
            case .listed, .done:
                search.advance(to: .done)
            }
        }
        let found: ReferenceKey? = if alias.flags.contains(.matchClosest) {
            scope.match(alias, quest: quest, filled: state)
                .closest(of: search.placed, outside: outside)
        } else {
            randomPick(from: search.placed + search.stored)
        }
        if found == nil, outside == nil, !isLimited {
            skipped.note(.noMatch)
        } else {
            settle(alias, with: found)
        }
        return true
    }

    /// Tests the candidates of one search step in its part of the world, `place`. Returns
    /// false when the time ran out.
    private func test(
        _ alias: Quest.Alias, in search: inout QuestAliasSearchProgress,
        of place: QuestReferenceSearch?, hasTime: () -> Bool
    ) -> Bool {
        guard let scope, let place else { return true }
        let (held, inMemory, matched) = (state, scope.search.references, search.loaded)
        let isOutside = search.step == .outside
        return scope.searching(place).match(alias, quest: quest, filled: state).search(
            &search.round, held: { held.holds($0) },
            known: { isOutside && inMemory[$0] != nil ? matched.contains($0) : nil },
            hasTime: hasTime
        )
    }

    /// Near alias: a random reference whose untagged linked reference is the near alias's
    /// one. Only near type 0, "Linked Ref Child", finds anything.
    private mutating func fillNear(_ alias: Quest.Alias) {
        guard let scope else {
            skipped.note(.unsupportedFillType(alias.fillType))
            return
        }
        guard
            let near = alias.nearAlias, near >= 0, (alias.nearType ?? 0) == 0,
            let parent = state.reference(forAlias: UInt32(near))
        else {
            fail(alias, .noMatch)
            return
        }
        let match = scope.match(alias, quest: quest, filled: state)
        var children = matches(of: match, in: scope.search.linkedChildren(of: parent))
        if let outside = scope.search.outsideLoadedArea() {
            let known = Set(children)
            children += outsideMatches(
                alias, outside: outside, candidates: outside.linkedChildren(of: parent),
                loaded: known
            ).filter { !known.contains($0) }
        }
        settle(alias, with: randomPick(from: children))
    }

    /// The matches outside the loaded area, in its order. A loaded reference keeps the
    /// verdict its live state gave in `loaded`, so it is listed again only when it matched.
    private func outsideMatches(
        _ alias: Quest.Alias, outside: QuestReferenceSearch, candidates: [ReferenceKey],
        loaded: Set<ReferenceKey>
    ) -> [ReferenceKey] {
        guard let scope else { return [] }
        let loadedIndex = scope.search.references
        let match = scope.searching(outside).match(alias, quest: quest, filled: state)
        let unloaded = Set(matches(of: match, in: candidates.filter { loadedIndex[$0] == nil }))
        return candidates.filter { unloaded.contains($0) || loaded.contains($0) }
    }

    private func matches(
        of match: QuestAliasMatch, in candidates: [ReferenceKey]
    ) -> [ReferenceKey] {
        let held = state
        return match.matches(candidates) { held.holds($0) }
    }
}
