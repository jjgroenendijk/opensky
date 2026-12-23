// The story manager part of an import. Only the mark of the start-game pass maps; the rest is
// counted. See docs/opensky/saves/ess-import.md.

import Foundation
import OpenSkyFormatsESM
import OpenSkyFormatsESS
import OpenSkyQuestsInterface

nonisolated extension ESSImporter {
    func importStoryManager() {
        let table: ESSStoryManagerTable
        do {
            guard let decoded = try file.storyManager() else { return }
            table = decoded
        } catch {
            report.update("story manager") { $0.skip("story manager table: \(error)") }
            return
        }
        var state = StoryManagerState()
        state.isNewGamePassDone = table.isNewGamePassDone
        add(state, to: .player)
        report.update("story manager") { category in
            category.imported = 1
            category.drop("queued event whose members have no name", count: table.queuedEvents)
            category.drop("quest that starts", count: table.startingQuests.count)
            category.drop("quest that stops", count: table.stoppingQuests.count)
            category.drop("pending quest fragment", count: table.pendingFragments)
        }
    }
}
