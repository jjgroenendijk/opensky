// Record-data reads for the form natives: form-list entries and `KWDA` keywords.

import OpenSkyActorsInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyQuestsInterface
import OpenSkyWorldState

extension PapyrusWorldStateBridge.FormLists {
    func pluginFormListEntries(of key: ReferenceKey) -> [ReferenceKey?]? {
        guard
            let formListStore = bridge.stores.formListStore,
            case let .plugin(plugin, objectID) = key,
            let resolved = formListStore.formList(ResolvedFormID(
                plugin: plugin,
                objectID: objectID
            ))
        else { return nil }
        return resolved.list.entries.map { entry in
            entry
                .flatMap { formListStore.resolvedID($0, fromPlugin: resolved.sourcePlugin) }
                .map(ReferenceKey.init(resolved:))
        }
    }

    /// The base form of a placed reference, read in its plugin's space.
    func resolvedBase(of reference: ReferenceKey) -> ReferenceKey? {
        guard
            let keywordStore = bridge.stores.keywordStore,
            let base = bridge.baseObject(of: reference) else { return nil }
        let space = if case let .plugin(plugin, _) = reference {
            plugin
        } else {
            FormIDResolver.loadOrderSpaceName
        }
        return keywordStore.resolvedID(base, fromPlugin: space).map(ReferenceKey.init(resolved:))
    }

    /// On a reference this is the condition function `HasKeyword`: the base's list, each alias
    /// it fills, and an actor's race now. On an actor base it is the record's own list
    /// (docs/skyrim/scripting/condition-functions.md). Nil without keyword data.
    public func formHasKeyword(_ form: ReferenceKey, keyword: ReferenceKey) -> Bool? {
        guard let store = bridge.stores.keywordStore else { return nil }
        guard case let .plugin(plugin, objectID) = keyword else { return false }
        let wanted = ResolvedFormID(plugin: plugin, objectID: objectID)
        if bridge.questRuntime?.aliasResolution().aliasGivesKeyword(wanted, to: form) == true {
            return true
        }
        if let actor = bridge.worldState.actor(withTemporaryBase: form) {
            return actorLists(of: actor).map { contains(wanted, in: $0.own, store) } ?? false
        }
        if let lists = actorLists(of: form) {
            return contains(wanted, in: lists.own + lists.race, store)
        }
        return keywordedForm(form, in: store).map { store.formHasKeyword(wanted, on: $0) } ?? false
    }

    private func contains(
        _ keyword: ResolvedFormID, in list: [FormID], _ store: KeywordStore
    ) -> Bool {
        guard let keyword = store.keyword(keyword)?.id else { return false }
        return list.contains {
            store.resolvedID($0, fromPlugin: FormIDResolver.loadOrderSpaceName) == keyword
        }
    }

    /// The keywords of an actor's record, a leveled one's from its roll, and of its race now.
    /// Nil for anything else, and for an actor whose race is not known.
    private func actorLists(of key: ReferenceKey) -> (own: [FormID], race: [FormID])? {
        guard
            let values = bridge.natives.actor.actorValueRuntime?(),
            let holder = bridge.actorValues.actorHolder(for: key) else { return nil }
        let baseline = values.baseline(of: holder)
        guard baseline.race != nil else { return nil }
        return (baseline.actorKeywords, baseline.raceKeywords)
    }

    /// A placed reference's base, read in its plugin's space; a generated one's base is in
    /// load-order space.
    private func keywordedForm(_ form: ReferenceKey, in store: KeywordStore) -> ResolvedFormID? {
        guard let base = bridge.baseObject(of: form) else {
            guard case let .plugin(plugin, objectID) = form else { return nil }
            return ResolvedFormID(plugin: plugin, objectID: objectID)
        }
        let space = if case let .plugin(plugin, _) = form {
            plugin
        } else {
            FormIDResolver.loadOrderSpaceName
        }
        return store.resolvedID(base, fromPlugin: space)
    }
}
