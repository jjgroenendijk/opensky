// A book's quest text tokens, filled in from the quest a quest alias bound to the book.
// See docs/skyrim/ui/books.md#the-text-the-movie-gets.

import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMenus
import OpenSkyQuests
import OpenSkyQuestsInterface
import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldState

/// The session parts a book's quest text reads.
struct BookQuestTextReader {
    let journal: JournalCoordinator
    let journalMenu: JournalMenuController
    let worldState: WorldStateStore
    let streamer: CellStreamer

    /// A book's text with its quest text tokens filled in, from the quest a quest alias bound
    /// to the book's reference.
    func text(_ text: String, item: FormID, reference: FormID?) -> String {
        guard let runtime = journal.runtime else { return text }
        let bound = worldState.sortedDirtyKeys().compactMap { key in
            worldState.component(QuestDisplayName.self, for: key).map { (key, $0.quest) }
        }
        let owner = BookQuestText.ownerQuest(
            reference: reference.flatMap { streamer.referenceEntry(formID: $0)?.key },
            item: item,
            owners: Dictionary(uniqueKeysWithValues: bound),
            base: { [worldState, streamer] key in
                worldState.component(ReferenceSpawnState.self, for: key)?.base
                    ?? streamer.referenceEntry(key: key)?.placedReference?.base
            }
        )
        guard let owner, let quest = runtime.quests.quest(owner) else { return text }
        return journalMenu.aliasNaming(runtime: runtime).substituting(text, in: quest)
    }
}
