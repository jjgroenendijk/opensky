// The linked references of a reference: the `XLKR` links of its placement, and the one link
// the game sets in play, on an object a quest alias created at or in another alias.
// See docs/skyrim/scripting/condition-functions.md#linked-references.

import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldState

nonisolated extension ConditionCall {
    /// What `key` links to under `keyword`; nil asks for the link without a keyword. An
    /// alias's link takes the place of the placement's own. A link goes with its target.
    func linkedReferences(
        of key: ReferenceKey, keyword: ReferenceKey? = nil
    ) -> [ReferenceKey] {
        writtenLinks(of: key, keyword: keyword).filter {
            !context.referenceEnable.isDeleted($0)
        }
    }

    private func writtenLinks(of key: ReferenceKey, keyword: ReferenceKey?) -> [ReferenceKey] {
        if keyword == nil, let created = context.aliasResolver?.createdLink(of: key) {
            return [created.namingPlayer]
        }
        guard let store = context.data.keywords, let entry = context.references[key] else {
            return []
        }
        let plugin = ConditionFunctions.ConditionFunctionsData.basePlugin(of: key)
        let resolve = { (id: FormID) in
            store.resolvedID(id, fromPlugin: plugin).map(ReferenceKey.init(resolved:))
        }
        let links = entry.placedReference?.linkedReferences
            ?? entry.placedActor?.details.linkedReferences ?? []
        return links.compactMap { link in
            guard link.keyword.flatMap(resolve) == keyword else { return nil }
            return resolve(link.ref)?.namingPlayer
        }
    }
}
