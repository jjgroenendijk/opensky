// Alias display names on references: set when a reference enters an alias with `ALDN` or
// flag 0x4000, removed on leaving under flag 0x20000 (docs/skyrim/quests/flags.md#alias-flags).

public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyQuestsInterface
import OpenSkyWorldState

extension QuestRuntime {
    /// Names the references that entered the quest's reference aliases between `old` and
    /// `new`, and unnames those that left.
    func renameAliases(of quest: Quest, old: QuestAliasState, new: QuestAliasState, run: UInt32) {
        for alias in quest.aliases where alias.category == .reference {
            let before = old.reference(forAlias: alias.id)
            let after = new.reference(forAlias: alias.id)
            guard before != after else { continue }
            if let before {
                unname(before, leaving: alias, of: quest)
            }
            if let after {
                name(after, entering: alias, of: quest, run: run)
            }
        }
    }

    /// The display name of a reference, or nil when no alias gave it one.
    public func displayName(of reference: ReferenceKey) -> QuestDisplayName? {
        store.component(QuestDisplayName.self, for: reference)
    }

    /// The first name applied wins. Only a name from an earlier run of this quest is bound
    /// to the current run.
    private func name(
        _ reference: ReferenceKey, entering alias: Quest.Alias, of quest: Quest, run: UInt32
    ) {
        guard
            reference != .player,
            alias.displayName != nil || alias.flags.contains(.usesStoredText)
        else { return }
        if
            let current = displayName(of: reference), current.quest != quest.formID
            || current.run == run
        {
            return
        }
        let name = QuestDisplayName(
            message: message(of: alias, in: quest),
            quest: quest.formID,
            run: run
        )
        store.set(name, for: reference)
    }

    /// The run is not compared, so a name from an earlier run goes too.
    private func unname(_ reference: ReferenceKey, leaving alias: Quest.Alias, of quest: Quest) {
        guard
            alias.flags.contains(.clearsNameWhenRemoved),
            let message = message(of: alias, in: quest),
            let current = displayName(of: reference),
            current.quest == quest.formID, current.message == message
        else { return }
        store.reset(.questDisplayName, for: reference)
    }

    private func message(of alias: Quest.Alias, in quest: Quest) -> FormID? {
        alias.displayName.map { quests.translation(of: quest.formID)?($0) ?? $0 }
    }
}
