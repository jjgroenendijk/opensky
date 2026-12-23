// The fill types of a reference alias. Which flag rules each one obeys is in
// docs/skyrim/quests/alias-search.md#flags-by-fill-type.

import OpenSkyConditions
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyQuestsInterface
import OpenSkyWorldState

nonisolated extension QuestAliasFillPass {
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
        case .none where scope != nil && !alias.matchConditions.conditions.isEmpty:
            fillMatching(alias)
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
        let isFree = scope.map { !isReserved(key, for: alias) && !$0.search.deletes(key) } ?? true
        settle(alias, with: isFree && conditionsPass(alias, on: key) ? key : nil)
    }

    private mutating func fillFromEvent(_ alias: Quest.Alias) {
        // A start without an event is not the quest's fault, so it never fails the start.
        guard let event, let member = eventMember(of: alias) else {
            skipped.note(.unsupportedFillType(alias.fillType))
            return
        }
        guard let key = event.reference(member) else {
            fail(alias, .unresolvedReference)
            return
        }
        let passes = !isReserved(key, for: alias) && conditionsPass(alias, on: key)
        settle(alias, with: passes ? key : nil)
    }

    /// `ALUA`: the actor in memory first, then the first location list entry with that base,
    /// which decides also when a rule refuses it.
    private func uniqueActor(of alias: Quest.Alias) -> ReferenceKey? {
        guard
            let locations, conditionsPass(alias, on: .player),
            let base = alias.uniqueActor.flatMap({ ReferenceKey.resolve($0, using: resolver) }),
            let key = locations.persistentActorReferences[base]
                ?? scope?.search.loadedActor(ofBase: base)
                ?? locations.listedUniqueActorReferences[base]
        else { return nil }
        guard let scope else { return key }
        guard !scope.search.deletes(key), !isReserved(key, for: alias) else { return nil }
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
        let candidates = locations.specialReferences(ofType: type, in: place).filter { key in
            guard alias.flags.contains(.allowReuseInQuest) || !state.holds(key) else {
                return false
            }
            guard let search = scope?.search else { return true }
            if search.references[key] != nil, search.deletes(key) {
                return false
            }
            return admitsState(of: key, for: alias) && !isReserved(key, for: alias)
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
        let state = scope.search.state(of: key)
        return (!state.isDead || alias.flags.contains(.allowDead))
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
    /// alias only when every step that applies has run.
    private mutating func fillMatching(_ alias: Quest.Alias) {
        guard let scope else { return }
        let loaded = loadedCandidates ?? scope.search.searchedReferences()
        loadedCandidates = loaded
        let match = scope.match(alias, quest: quest, filled: state)
        var placed = matches(of: match, in: loaded)
        var outside: QuestReferenceSearch?
        var stored: [ReferenceKey] = []
        if !alias.flags.contains(.matchInLoadedArea) {
            outside = scope.search.outsideLoadedArea()
            if let outside {
                placed += outsideMatches(
                    alias, outside: outside, candidates: outside.searchedReferences(),
                    loaded: Set(placed)
                )
            }
            if let listed = scope.search.listedOutsideMemory() {
                let match = scope.searching(listed).match(alias, quest: quest, filled: state)
                stored = matches(of: match, in: listed.searchedReferences())
            }
        }
        let found: ReferenceKey? = if alias.flags.contains(.matchClosest) {
            match.closest(of: placed, outside: outside)
        } else {
            randomPick(from: placed + stored)
        }
        if found == nil, outside == nil, !alias.flags.contains(.matchInLoadedArea) {
            skipped.note(.noMatch)
            return
        }
        settle(alias, with: found)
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
