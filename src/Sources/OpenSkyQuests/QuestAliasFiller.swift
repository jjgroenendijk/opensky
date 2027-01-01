// The alias fill pass: turns one quest's authored aliases into the table of world
// references its scripts, conditions, and journal text read. It is pure, so the
// fill rules are unit-testable without a store or an actor.
// The rules of each fill type are in docs/skyrim/quests/alias-fills.md; the reference types
// are in `QuestAliasFiller+References.swift` and the location types in
// `QuestAliasFiller+Locations.swift`.

import Foundation
public import OpenSkyConditions
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyQuestsInterface
import OpenSkyWorldState

/// Fills one quest's aliases. The rules are in docs/skyrim/quests/alias-fills.md.
nonisolated public enum QuestAliasFiller: Sendable {
    /// Runs the pass over `quest.aliases` in file order, up to the first required alias it
    /// cannot fill: the game stops there, and the failed start discards the fills before it.
    /// - Parameter resolver: resolver of the plugin that defines `quest`, for ALFR keys.
    /// - Parameter event: the story event that starts the quest, for the event fill.
    /// - Parameter scope: the loaded world for the match-condition fills. Nil skips them.
    /// - Parameter running: the running quests' alias tables, for the external alias fill.
    public static func fill(
        _ quest: Quest,
        resolver: FormIDResolver,
        locations: LocationStore? = nil,
        event: StoryEventData? = nil,
        scope: QuestAliasSearchScope? = nil,
        translation: FormIDTranslation? = nil,
        running: [ReferenceKey: QuestAliasState] = [:]
    ) -> QuestAliasFillResult {
        var job = QuestAliasFillJob(aliases: quest.aliases, pass: QuestAliasFillPass(
            resolver: resolver, locations: locations, event: event, scope: scope,
            quest: quest.formID, translation: translation, running: running
        ))
        _ = job.run { true }
        return job.pass.result
    }
}

/// Accumulating state of one pass, so `QuestAliasFiller.fill` stays a statement per
/// documented rule rather than one long function.
nonisolated struct QuestAliasFillPass {
    let resolver: FormIDResolver
    let locations: LocationStore?
    let event: StoryEventData?
    var scope: QuestAliasSearchScope?
    let quest: FormID
    let translation: FormIDTranslation?
    var running: [ReferenceKey: QuestAliasState]
    var state = QuestAliasState()
    var creations: [QuestAliasCreation] = []
    var skipped = QuestAliasTally()
    var unfilledRequired: [UInt32] = []
    /// The loaded references the match searches walk, built at the first search.
    var loadedCandidates: [ReferenceKey]?
    /// A Find Matching Reference search that waits for a later frame.
    var progress: QuestAliasSearchProgress?
    /// Every pick of the pass draws from one sequence.
    var random: ConditionRandom

    init(
        resolver: FormIDResolver, locations: LocationStore?, event: StoryEventData?,
        scope: QuestAliasSearchScope?, quest: FormID, translation: FormIDTranslation?,
        running: [ReferenceKey: QuestAliasState]
    ) {
        self.resolver = resolver
        self.locations = locations
        self.event = event
        self.scope = scope
        self.quest = quest
        self.translation = translation
        self.running = running
        random = scope?.search.context.random ?? ConditionRandom()
    }

    var result: QuestAliasFillResult {
        QuestAliasFillResult(
            state: state,
            skipped: skipped,
            unfilledRequired: unfilledRequired,
            creations: creations
        )
    }

    /// Returns false when the time ran out inside the search of this alias.
    mutating func fill(_ alias: Quest.Alias, hasTime: () -> Bool) -> Bool {
        if alias.category != .reference {
            fillLocation(alias)
        } else if searchesMatches(alias) {
            return fillMatching(alias, hasTime: hasTime)
        } else {
            fillReference(alias)
        }
        return true
    }

    /// Stores what an implemented fill found, and stops the start when a required alias
    /// found nothing.
    mutating func settle(
        _ alias: Quest.Alias, with key: ReferenceKey?, else reason: QuestAliasSkipKind = .noMatch
    ) {
        guard let key else {
            fail(alias, reason)
            return
        }
        store(alias.id, key)
        // Last writer wins: a later alias forcing the same target overwrites this.
        if let forced = alias.forceIntoAlias, forced >= 0 {
            store(UInt32(bitPattern: forced), key)
        }
    }

    mutating func fail(_ alias: Quest.Alias, _ reason: QuestAliasSkipKind) {
        skipped.note(reason)
        if !alias.flags.contains(.optional) {
            unfilledRequired.append(alias.id)
        }
    }

    private mutating func store(_ aliasID: UInt32, _ key: ReferenceKey) {
        state = state.filling(aliasID, with: key)
    }

    /// A uniform pick, each entry with the same chance.
    mutating func randomPick<Element>(from list: [Element]) -> Element? {
        guard !list.isEmpty else { return nil }
        return list[Int(random.next() % UInt64(list.count))]
    }

    /// The alias conditions with one fixed subject. Without a loaded world nothing can
    /// answer them, so they pass.
    func conditionsPass(_ alias: Quest.Alias, on subject: ReferenceKey) -> Bool {
        guard let scope, !alias.matchConditions.conditions.isEmpty else { return true }
        return scope.match(alias, quest: quest, filled: state).conditionsPass(on: subject)
    }

    /// External Alias: `ALEQ` names the other quest and `ALEA` its alias. A quest that does
    /// not run has empty aliases.
    func externalTable(of alias: Quest.Alias) -> QuestAliasState? {
        guard
            let raw = alias.externalQuest,
            let other = ReferenceKey.resolve(raw, using: resolver)
        else { return nil }
        return running[other]
    }

    /// The event member `ALFD` names.
    func eventMember(of alias: Quest.Alias) -> StoryEventData.Member? {
        alias.eventData.flatMap {
            StoryEventData.Member(rawValue: UInt16(truncatingIfNeeded: $0))
        }
    }
}
