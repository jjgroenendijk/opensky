// The Find Matching Reference fill: the alias's match conditions run on each
// candidate reference, with the candidate as subject. See
// docs/skyrim/quests/alias-search.md.

import Foundation
import OpenSkyConditions
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyQuestsInterface
import OpenSkyWorldState
import simd

/// What the filler needs to run match conditions for one quest: the loaded world,
/// the other quests' alias tables, and the quest's own FormID space.
nonisolated public struct QuestAliasSearchScope: Sendable {
    public var search: QuestReferenceSearch
    public let questKey: ReferenceKey
    public let quests: QuestStore
    public let otherTables: [ReferenceKey: QuestAliasState]
    public let translation: FormIDTranslation?
    /// The references that an alias of another quest holds with "Reserves Reference".
    /// Built once, because the other tables do not change during one quest's fill.
    let reserved: Set<ReferenceKey>
    /// The locations that a location alias of another quest holds with "Reserves".
    let reservedLocations: Set<ResolvedFormID>

    public init(
        search: QuestReferenceSearch, questKey: ReferenceKey, quests: QuestStore,
        otherTables: [ReferenceKey: QuestAliasState], translation: FormIDTranslation?,
        ignoresReserved: Bool = false
    ) {
        self.search = search
        self.questKey = questKey
        self.quests = quests
        self.otherTables = otherTables
        self.translation = translation
        var references: Set<ReferenceKey> = []
        var locations: Set<ResolvedFormID> = []
        for (key, table) in otherTables where key != questKey && !ignoresReserved {
            guard let quest = quests.quest(key: key) else { continue }
            let reserves = { (aliasID: UInt32) in
                quest.alias(id: aliasID)?.flags.contains(.reservesReference) == true
            }
            references.formUnion(table.fills.filter { reserves($0.aliasID) }.map(\.reference))
            locations.formUnion(
                table.locationFills.filter { reserves($0.aliasID) }.map(\.location)
            )
        }
        // The reserved rule never refuses the player.
        reserved = references.subtracting([.player])
        reservedLocations = locations
    }

    /// The location tests of an alias (docs/skyrim/quests/flags.md#alias-flags): without
    /// allow reserved, another quest's reserved location is refused; with `testsCleared`
    /// and without allow cleared, a cleared one is too.
    func admits(_ location: ResolvedFormID, for alias: Quest.Alias, testsCleared: Bool) -> Bool {
        if !alias.flags.contains(.allowReserved), reservedLocations.contains(location) {
            return false
        }
        return !testsCleared || alias.flags.contains(.allowCleared)
            || !search.clears(location)
    }

    /// The same scope over another part of the world.
    func searching(_ search: QuestReferenceSearch) -> Self {
        var scope = self
        scope.search = search
        return scope
    }

    func match(_ alias: Quest.Alias, quest: FormID, filled: QuestAliasState) -> QuestAliasMatch {
        var tables = otherTables
        tables[questKey] = filled
        return QuestAliasMatch(
            alias: alias, quest: quest, search: search, reserved: reserved,
            aliases: QuestAliasResolution(defaults: quests, tables: tables),
            translation: translation
        )
    }
}

/// One list of candidates, the place the tests got to, and the matches so far.
nonisolated struct QuestAliasMatchRound {
    let candidates: [ReferenceKey]
    private(set) var index = 0
    var found: [ReferenceKey] = []

    var isOver: Bool {
        index >= candidates.count
    }

    mutating func next() -> ReferenceKey? {
        guard !isOver else { return nil }
        defer { index += 1 }
        return candidates[index]
    }
}

/// One alias's match against the search, with the alias table filled so far.
nonisolated struct QuestAliasMatch {
    let alias: Quest.Alias
    let quest: FormID
    let search: QuestReferenceSearch
    var reserved: Set<ReferenceKey>
    let aliases: QuestAliasResolution
    let translation: FormIDTranslation?

    /// The candidates that pass the match conditions and the alias flags, in order. One
    /// evaluator serves the whole list: only the subject changes, so the context is not
    /// copied per candidate. A stored candidate is tested before its conditions, any other
    /// one after them (docs/skyrim/quests/alias-search.md#find-matching-reference).
    func matches(_ candidates: [ReferenceKey], held: (ReferenceKey) -> Bool) -> [ReferenceKey] {
        var round = QuestAliasMatchRound(candidates: candidates)
        _ = search(&round, held: held) { true }
        return round.found
    }

    /// The time is checked after this many candidates.
    static let candidatesPerCheck = 5

    /// Goes on with `round`. `known` answers a candidate without a test. Returns false when
    /// the time ran out before the last candidate.
    func search(
        _ round: inout QuestAliasMatchRound, held: (ReferenceKey) -> Bool,
        known: (ReferenceKey) -> Bool? = { _ in nil }, hasTime: () -> Bool
    ) -> Bool {
        var evaluator = evaluator()
        while let candidate = round.next() {
            if known(candidate) ?? admits(candidate, held: held, with: &evaluator) {
                round.found.append(candidate)
            }
            let isCheckDue = round.index.isMultiple(of: Self.candidatesPerCheck)
            if isCheckDue, !round.isOver, !hasTime() {
                return false
            }
        }
        return true
    }

    private func admits(
        _ candidate: ReferenceKey, held: (ReferenceKey) -> Bool,
        with evaluator: inout ConditionEvaluator
    ) -> Bool {
        guard candidate != .player, !search.deletes(candidate) else { return false }
        let passes = search.isOutsideMemory
            ? isAllowedOutsideMemory(candidate) && conditionsPass(on: candidate, with: &evaluator)
            : conditionsPass(on: candidate, with: &evaluator) && isAllowed(candidate)
        return passes && (alias.flags.contains(.allowReuseInQuest) || !held(candidate))
    }

    /// The flag rules of a reference in memory: reserved, dead, disabled, destroyed.
    private func isAllowed(_ candidate: ReferenceKey) -> Bool {
        let flags = alias.flags
        return (flags.contains(.allowReserved) || !reserved.contains(candidate))
            && (flags.contains(.allowDead) || !search.countsAsDead(candidate)
                || search.respawnIsDue(candidate))
            && (flags.contains(.allowDisabled) || !search.disables(candidate))
            && (flags.contains(.allowDestroyed) || !search.destroys(candidate))
    }

    /// The flag rules of a stored reference: dead, disabled, reserved.
    private func isAllowedOutsideMemory(_ candidate: ReferenceKey) -> Bool {
        let flags = alias.flags
        return (flags.contains(.allowDead) || !search.countsAsDead(candidate))
            && (flags.contains(.allowDisabled) || !search.disables(candidate))
            && (flags.contains(.allowReserved) || !reserved.contains(candidate))
    }

    func conditionsPass(on candidate: ReferenceKey) -> Bool {
        var evaluator = evaluator()
        return conditionsPass(on: candidate, with: &evaluator)
    }

    /// The conditions with a stand-in object in `location`, at `position`, as subject.
    func conditionsPass(in location: ResolvedFormID, at position: SIMD3<Float>) -> Bool {
        var evaluator = evaluator()
        evaluator.context.data.standIn = ConditionStandIn(location: location, position: position)
        return conditionsPass(on: ConditionStandIn.blankKey, with: &evaluator)
    }

    private func conditionsPass(
        on candidate: ReferenceKey, with evaluator: inout ConditionEvaluator
    ) -> Bool {
        let conditions = alias.matchConditions.conditions
        guard !conditions.isEmpty else { return true }
        evaluator.context.subject = candidate
        if search.isOutsideMemory {
            evaluator.context.data.standIn = ConditionStandIn(
                key: candidate, location: search.listedActorLocations[candidate]
            )
        }
        return evaluator.evaluate(conditions).isTrue
    }

    private func evaluator() -> ConditionEvaluator {
        var context = search.context
        context.target = nil
        context.aliasQuest = quest
        context.aliases = aliases
        context.formIDTranslation = translation
        return ConditionEvaluator(context: context)
    }

    /// The match nearest to the player, the first found on a tie. `outside` places the
    /// matches the loaded area does not hold.
    func closest(
        of matches: [ReferenceKey], outside: QuestReferenceSearch? = nil
    ) -> ReferenceKey? {
        guard let origin = search.origin else { return matches.first }
        let distance = { (key: ReferenceKey) -> Float in
            (search.position(of: key) ?? outside?.position(of: key))
                .map { simd_distance($0, origin) } ?? .infinity
        }
        return matches.min { distance($0) < distance($1) }
    }
}
