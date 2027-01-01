// Base forms a condition runs on in place of a placed reference: the weapon, item,
// spell, or enchantment tab of a perk effect. `HasKeyword`, `GetIsID`, and `IsInList`
// read them. See docs/skyrim/progression/perks.md.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyWorldState

/// One base form standing in as a run-on subject.
nonisolated public struct ConditionFormSubject: Equatable, Sendable {
    public let id: ResolvedFormID
    /// The keywords of a magic item's effects. A spell or an enchantment has no `KWDA`,
    /// so `HasKeyword` reads these. Nil reads the form's own `KWDA`.
    public let effectKeywords: Set<ReferenceKey>?

    public init(id: ResolvedFormID, effectKeywords: Set<ReferenceKey>? = nil) {
        self.id = id
        self.effectKeywords = effectKeywords
    }

    /// The key a run-on names this form by.
    public var key: ReferenceKey {
        ReferenceKey(resolved: id)
    }
}

/// The base forms bound for one evaluation, by the key a run-on names.
nonisolated public struct FormSubjectResolution: ConditionResolution, Sendable {
    public static let empty = FormSubjectResolution(forms: [])

    public let forms: [ReferenceKey: ConditionFormSubject]

    public init(forms: [ConditionFormSubject]) {
        self.forms = Dictionary(forms.map { ($0.key, $0) }) { first, _ in first }
    }
}

nonisolated extension ConditionCall {
    /// The base form the run-on names, or nil when it names a placed reference.
    public func formSubject() -> ConditionFormSubject? {
        guard case let .success(key) = referenceKey() else { return nil }
        return context[resolution: FormSubjectResolution.self].forms[key]
    }

    /// The record a reference was placed with, and the plugin its FormID is spelled in. The
    /// player's is `Player`.
    public func placedBase(of key: ReferenceKey) -> (form: FormID, plugin: String)? {
        if key.namingPlayer == .player {
            return (FormID(0x7), FormIDResolver.loadOrderSpaceName)
        }
        return context.references[key].map { entry in
            (
                ConditionFunctions.baseForm(of: entry),
                ConditionFunctions.ConditionFunctionsData.basePlugin(of: entry.key)
            )
        }
    }

    /// `parameter` as a form in the load-order stores, or nil when it does not resolve.
    func resolvedParameter(_ parameter: Condition.Parameter) -> ResolvedFormID? {
        guard let sourcePlugin = context.data.sourcePlugin else { return nil }
        return context.data.keywords?.resolvedID(parameter.asFormID, fromPlugin: sourcePlugin)
    }
}

nonisolated extension ConditionFunctions {
    /// `HasKeyword` on a base form: its effects' keywords, or its own `KWDA`.
    static func formHasKeyword(
        _ form: ConditionFormSubject,
        keyword: ResolvedFormID,
        store: KeywordStore
    ) -> Result<Float, ConditionFailure> {
        if let effectKeywords = form.effectKeywords {
            return .success(isTrue(effectKeywords.contains(ReferenceKey(resolved: keyword))))
        }
        guard let answer = store.hasKeyword(keyword, on: form.id) else {
            return .failure(.unavailableData(.keyword))
        }
        return .success(isTrue(answer))
    }

    /// `HasKeyword` on a placed reference: an alias that holds it gives keywords, else its
    /// base's `KWDA`.
    public static func referenceHasKeyword(
        _ key: ReferenceKey,
        keyword: ResolvedFormID,
        store: KeywordStore,
        call: ConditionCall
    ) -> Result<Float, ConditionFailure> {
        if call.context.aliasResolver?.aliasGivesKeyword(keyword, to: key) == true {
            return .success(1)
        }
        guard let placed = call.placedBase(of: key) else {
            return .failure(.unresolvedReference(call.condition.runOn))
        }
        guard
            let base = store.resolvedID(placed.form, fromPlugin: placed.plugin),
            let answer = store.hasKeyword(keyword, on: base)
        else { return .failure(.unavailableData(.keyword)) }
        return .success(isTrue(answer))
    }

    /// Whether `base` is an entry of the list itself, or one that a script added.
    public static func isListed(
        _ base: ResolvedFormID, in listID: ResolvedFormID, store: FormListStore,
        data: ConditionDataResolution
    ) -> Bool {
        let added = data.addedListEntries[ReferenceKey(resolved: listID)] ?? []
        return store.containsDirectly(base, in: listID)
            || added.contains(ReferenceKey(resolved: base))
    }

    /// `GetIsID` on a base form. Plugin names compare without case.
    static func formIsID(
        _ form: ConditionFormSubject,
        _ parameter: Condition.Parameter,
        call: ConditionCall
    ) -> Result<Float, ConditionFailure> {
        guard let wanted = call.resolvedParameter(parameter) else {
            return .failure(.unavailableData(.keyword))
        }
        return .success(isTrue(ReferenceKey(resolved: wanted) == form.key))
    }
}
