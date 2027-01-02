// Per-actor facts plus the record store their FormID parameters resolve
// against: the shared shape of the crime, faction, magic and perk seams.
// See docs/skyrim/scripting/condition-functions.md.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyGameData
import Synchronization

/// A load-order store that a condition's FormID parameter resolves against.
nonisolated public protocol ConditionParameterStore: Sendable {
    func resolvedID(_ id: FormID, fromPlugin pluginName: String) -> ResolvedFormID?
    func containsRecord(_ id: ResolvedFormID) -> Bool
}

/// One fact per actor, snapshotted on the main actor so an evaluator off it
/// never reaches into a live runtime. A nil store means the seam cannot answer,
/// which is a different answer from "this actor has no fact".
nonisolated public struct ActorConditionFacts<Store: ConditionParameterStore, Fact: Sendable>:
    Sendable
{
    /// Behind a reference, because a search copies the resolution for each candidate.
    private final class Contents: Sendable {
        let store: Store?
        let sourcePlugin: String?
        let facts: [ReferenceKey: Fact]
        /// Reads the fact of an actor that `facts` lacks, such as one in an unloaded cell.
        let elsewhere: (@MainActor @Sendable (ReferenceKey) -> Fact?)?
        /// What `elsewhere` gave, which is part of the snapshot from then on.
        let found = Mutex<[ReferenceKey: Fact?]>([:])

        init(
            store: Store?, sourcePlugin: String?, facts: [ReferenceKey: Fact],
            elsewhere: (@MainActor @Sendable (ReferenceKey) -> Fact?)?
        ) {
            self.store = store
            self.sourcePlugin = sourcePlugin
            self.facts = facts
            self.elsewhere = elsewhere
        }
    }

    private let contents: Contents

    public var store: Store? {
        contents.store
    }

    /// The plugin a condition's FormID parameters are spelled against.
    public var sourcePlugin: String? {
        contents.sourcePlugin
    }

    public init(
        store: Store? = nil,
        sourcePlugin: String? = nil,
        facts: [ReferenceKey: Fact] = [:],
        elsewhere: (@MainActor @Sendable (ReferenceKey) -> Fact?)? = nil
    ) {
        contents = Contents(
            store: store, sourcePlugin: sourcePlugin, facts: facts, elsewhere: elsewhere
        )
    }

    public var isAvailable: Bool {
        contents.store != nil
    }

    public var allFacts: [ReferenceKey: Fact].Values {
        contents.facts.values
    }

    /// The parameter as a runtime key, whether or not a record exists for it.
    public func resolvedKey(of formID: FormID) -> ReferenceKey? {
        guard
            let plugin = contents.sourcePlugin,
            let resolved = contents.store?.resolvedID(formID, fromPlugin: plugin)
        else { return nil }
        return ReferenceKey(resolved: resolved)
    }

    /// The parameter as a runtime key. The record must exist, not just resolve,
    /// so "no such record" stays apart from "the actor does not hold it".
    public func key(of formID: FormID) -> ReferenceKey? {
        guard
            let plugin = contents.sourcePlugin,
            let resolved = contents.store?.resolvedID(formID, fromPlugin: plugin),
            contents.store?.containsRecord(resolved) == true
        else { return nil }
        return ReferenceKey(resolved: resolved)
    }

    /// The fact stored for `actor`, whether or not the store is wired.
    public func fact(of actor: ReferenceKey) -> Fact? {
        if let fact = contents.facts[actor] {
            return fact
        }
        guard let elsewhere = contents.elsewhere else { return nil }
        if let known = contents.found.withLock({ $0[actor] }) {
            return known
        }
        let fact = MainActor.assumeIsolated { elsewhere(actor) }
        contents.found.withLock { $0[actor] = .some(fact) }
        return fact
    }

    /// The same facts, with a lookup that goes on in `find`. Only for main-actor reads.
    public func lookingElsewhere(
        _ find: @escaping @MainActor @Sendable (ReferenceKey) -> Fact?
    ) -> Self {
        Self(
            store: contents.store, sourcePlugin: contents.sourcePlugin, facts: contents.facts,
            elsewhere: find
        )
    }
}

nonisolated extension FactionStore: ConditionParameterStore {
    public func containsRecord(_ id: ResolvedFormID) -> Bool {
        faction(id) != nil
    }
}

nonisolated extension PerkStore: ConditionParameterStore {
    public func containsRecord(_ id: ResolvedFormID) -> Bool {
        perk(id) != nil
    }
}

nonisolated extension SpellStore: ConditionParameterStore {
    public func containsRecord(_ id: ResolvedFormID) -> Bool {
        spell(id) != nil
    }
}

nonisolated extension MagicEffectStore: ConditionParameterStore {
    public func containsRecord(_ id: ResolvedFormID) -> Bool {
        effect(id) != nil
    }
}
