// The one place that answers "what is in this quest alias now?". A value type,
// so a condition on a cell build queue reads a snapshot. A VMAD property names an
// alias by number and a CIS1/CIS2 override by name, so there are two lookups.
// See docs/skyrim/quests/state.md.

import Foundation
public import OpenSkyConditions
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyWorldState
import Synchronization

nonisolated public struct QuestAliasResolution: Sendable {
    private let defaults: QuestStore
    private let tables: [ReferenceKey: QuestAliasState]
    private let givenKeywords = GivenKeywords()

    public static let empty = QuestAliasResolution(defaults: .empty, tables: [:])

    public init(defaults: QuestStore?, tables: [ReferenceKey: QuestAliasState] = [:]) {
        self.defaults = defaults ?? .empty
        self.tables = tables
    }

    /// Resolution over a snapshot's alias components, for a consumer running
    /// off the main actor where the live store is unreachable.
    init(defaults: QuestStore?, snapshot: WorldStateSnapshot) {
        var tables: [ReferenceKey: QuestAliasState] = [:]
        for entry in snapshot.entries {
            guard let state = entry.delta.component(QuestAliasState.self) else { continue }
            tables[entry.key] = state
        }
        self.init(defaults: defaults, tables: tables)
    }

    /// Filled table of the quest `id` names, empty when the quest defines
    /// aliases nothing has filled, and nil when no quest is named at all.
    public func table(for id: FormID) -> QuestAliasState? {
        guard defaults.quest(id) != nil else { return nil }
        guard let key = defaults.key(for: id) else { return .empty }
        return tables[key] ?? .empty
    }

    /// Whether any quest's alias holds `key`, so the quest still needs it.
    public func holds(_ key: ReferenceKey) -> Bool {
        tables.values.contains { $0.holds(key) }
    }

    /// The flags of every alias that holds `key`. A stopped quest clears its table, so
    /// only running quests count, as the Essential and Protected flags need.
    public func aliasFlags(holding key: ReferenceKey) -> Quest.AliasFlags {
        var flags: Quest.AliasFlags = []
        for (questKey, table) in tables where table.holds(key) {
            guard let quest = defaults.quest(key: questKey) else { continue }
            for fill in table.fills where fill.reference == key {
                flags.formUnion(quest.alias(id: fill.aliasID)?.flags ?? [])
            }
        }
        return flags
    }

    /// The reference counts as having its aliases' keywords while it is in them.
    public func aliasGivesKeyword(_ keyword: ResolvedFormID, to reference: ReferenceKey) -> Bool {
        givenKeywords.list(build: keywordsByReference)[reference]?.contains(keyword) == true
    }

    private func keywordsByReference() -> [ReferenceKey: Set<ResolvedFormID>] {
        var given: [ReferenceKey: Set<ResolvedFormID>] = [:]
        for (questKey, table) in tables where !table.fills.isEmpty {
            guard let quest = defaults.quest(key: questKey) else { continue }
            let resolver = defaults.sourceResolver(of: quest.formID)
            for fill in table.fills {
                let keywords = quest.alias(id: fill.aliasID)?.keywords.keywords ?? []
                guard !keywords.isEmpty else { continue }
                given[fill.reference, default: []].formUnion(keywords.compactMap(resolver.resolve))
            }
        }
        return given
    }

    /// The spells the aliases that hold `reference` give it (`ALSP`).
    public func aliasSpells(of reference: ReferenceKey) -> Set<ReferenceKey> {
        var spells: Set<ReferenceKey> = []
        for (questKey, table) in tables where table.holds(reference) {
            guard let quest = defaults.quest(key: questKey) else { continue }
            let resolver = defaults.sourceResolver(of: quest.formID)
            for fill in table.fills where fill.reference == reference {
                let given = quest.alias(id: fill.aliasID)?.spells ?? []
                spells.formUnion(
                    given.compactMap { resolver.resolve($0).map(ReferenceKey.init(resolved:)) }
                )
            }
        }
        return spells
    }

    /// The reference of the alias that `key` was created at or in. The quest's table is
    /// saved and is cleared at its end, and so is this link.
    public func createdLink(of key: ReferenceKey) -> ReferenceKey? {
        for (questKey, table) in tables where table.holds(key) {
            guard let quest = defaults.quest(key: questKey) else { continue }
            for fill in table.fills where fill.reference == key {
                guard
                    let alias = quest.alias(id: fill.aliasID),
                    alias.fillType == .createReferenceToObject, let place = alias.createAt
                else { continue }
                return table.reference(forAlias: place & 0xFFFF)
            }
        }
        return nil
    }

    /// The filled table of the quest stored under `key`, empty when nothing filled it.
    public func table(forKey key: ReferenceKey) -> QuestAliasState {
        tables[key] ?? .empty
    }

    /// Reference filling one alias by number, or nil when it is empty.
    public func reference(alias aliasID: UInt32, in id: FormID) -> ReferenceKey? {
        table(for: id)?.reference(forAlias: aliasID)
    }

    /// Location filling one alias by number, or nil when it is empty.
    public func location(alias aliasID: UInt32, in id: FormID) -> ResolvedFormID? {
        table(for: id)?.location(forAlias: aliasID)
    }

    /// Alias ID one authored alias name stands for on the quest `id` names.
    ///
    /// Name matching is case-insensitive for the reason editor-ID lookup is:
    /// an alias name is written by hand into a CIS1 string and into a script,
    /// and the Creation Kit has never treated those as case-sensitive.
    public func aliasID(named name: String, in id: FormID) -> UInt32? {
        guard let quest = defaults.quest(id) else { return nil }
        let wanted = name.lowercased()
        return quest.aliases.first { $0.name?.lowercased() == wanted }?.id
    }

    /// Reference filling the alias `name` stands for, which is what a CIS1 or
    /// CIS2 override on a condition resolves to.
    func reference(aliasNamed name: String, in id: FormID) -> ReferenceKey? {
        guard let aliasID = aliasID(named: name, in: id) else { return nil }
        return reference(alias: aliasID, in: id)
    }

    /// The names of an alias and its quest. Nil for one that no record has, and empty for one
    /// whose record has no name.
    public func names(alias aliasID: UInt32, questKey: ReferenceKey) -> (
        alias: String?, quest: String?
    ) {
        let alias = defaults.quest(key: questKey)?.alias(id: aliasID)
        return (alias.map { $0.name ?? "" }, questName(questKey))
    }

    public func questName(_ key: ReferenceKey) -> String? {
        defaults.quest(key: key).map { $0.editorID ?? "" }
    }

    /// Quests with a filled table in this resolution.
    public var filledQuestCount: Int {
        tables.count { !$0.value.isEmpty }
    }

    /// Filled aliases across every quest.
    public var filledAliasCount: Int {
        tables.values.reduce(0) { $0 + $1.count }
    }
}

nonisolated extension QuestAliasResolution: ConditionResolution, ConditionAliasResolving {}

nonisolated extension ConditionContext {
    /// The one seam filled quest aliases come through. Separate
    /// from `quests` because the two answer different questions and a caller
    /// may legitimately have one and not the other.
    public var aliases: QuestAliasResolution {
        _read { yield self[resolution: QuestAliasResolution.self] }
        set {
            self[resolution: QuestAliasResolution.self] = newValue
            aliasResolver = newValue
        }
    }
}

/// The keywords that the aliases give, built on the first question, because a search asks
/// about every candidate.
nonisolated private final class GivenKeywords: Sendable {
    private let built = Mutex<[ReferenceKey: Set<ResolvedFormID>]?>(nil)

    func list(
        build: () -> [ReferenceKey: Set<ResolvedFormID>]
    ) -> [ReferenceKey: Set<ResolvedFormID>] {
        built.withLock { built in
            if let list = built { return list }
            let list = build()
            built = list
            return list
        }
    }
}
