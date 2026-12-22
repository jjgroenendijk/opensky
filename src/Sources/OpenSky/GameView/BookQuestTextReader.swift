// A book's quest text tokens, filled in from the quest a quest alias bound to the book.
// See docs/skyrim/ui/books.md#the-text-the-movie-gets.

import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventory
import OpenSkyInventoryInterface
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
    let inventory: InventoryCoordinator

    /// A book's text with its quest text tokens filled in, from the quest a quest alias bound
    /// to the book.
    func text(_ text: String, source: BookTextSource) -> String {
        guard let runtime = journal.runtime else { return text }
        let owner = source.ownerQuest(
            placed: { [worldState, streamer] in
                streamer.referenceEntry(formID: $0)
                    .flatMap { worldState.component(QuestDisplayName.self, for: $0.key)?.quest }
            },
            held: { [inventory] in
                inventory.runtime?.inventory.copies(of: $0, in: .player).first
            }
        )
        guard let owner, let quest = runtime.quests.quest(owner) else { return text }
        return journalMenu.aliasNaming(runtime: runtime).substituting(text, in: quest)
    }
}
