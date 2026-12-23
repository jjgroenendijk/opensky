// The story manager and the start-game pass against the user's install, with the shipped
// Skyrim SE masters and the free Creation Club plugins. See docs/skyrim/quests/story-manager.md.

import Foundation
@testable import OpenSkyConditions
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyQuests
@testable import OpenSkyQuestsInterface
import OpenSkyWorldConditions
@testable import OpenSkyWorldState
import Testing

struct StoryManagerRealDataTests {
    /// "Start Game Enabled" quests with no story manager event, on the whole install.
    private static let startGameQuestCount = 443
    private static let skyrimStartGameQuestCount = 299
    /// `ESJA`, jail escape, starts both quests under its tree with no conditions failing.
    private static let escapeQuests = ["EscapeJailAchievementQuest", "EscapeJailQuest"]

    @MainActor
    @Test(.enabled(if: RealDataEnvironment.hasDataRoot))
    func theStartGamePassVisitsEveryFlaggedQuest() throws {
        let root = try #require(RealDataEnvironment.dataRoot)
        let quests = QuestStore(plugins: ActivePluginFiles.load(root: root))
        let flagged = quests.startGameQuests
        #expect(flagged.count == Self.startGameQuestCount)
        #expect(
            flagged.count { quests.sourcePlugin(of: $0) == "Skyrim.esm" }
                == Self.skyrimStartGameQuestCount
        )

        let runtime = QuestRuntime(store: WorldStateStore(), quests: quests)
        let first = runtime.runSessionStart(starter: nil)
        #expect(first.entries.map(\.quest) == flagged)
        #expect(first.entries.contains { $0.editorID == "CWSharedCombatInfos" })
        let started = Set(first.entries.filter { $0.outcome == .started }.map(\.quest))
        #expect(!started.isEmpty)
        let second = runtime.runSessionStart(starter: nil)
        for entry in second.entries where started.contains(entry.quest) {
            #expect(entry.outcome == .alreadyHasState, "\(entry.editorID ?? "?")")
        }
    }

    @MainActor
    @Test(.enabled(if: RealDataEnvironment.hasDataRoot))
    func jailEscapeEventStartsItsQuests() throws {
        let root = try #require(RealDataEnvironment.dataRoot)
        let file = try ESMFile(url: root.dataURL.appending(path: "Skyrim.esm"))
        let quests = QuestStore(file: file, pluginName: "Skyrim.esm")
        let store = WorldStateStore()
        let story = StoryManagerRuntime(
            store: store,
            quests: QuestRuntime(store: store, quests: quests),
            story: StoryManagerStore(plugins: [(name: "Skyrim.esm", file: file)]),
            context: ConditionContext(subject: .player).using(.standard)
        )
        var event = StoryEventData(event: "ESJA")
        event.actor1 = .player
        let walk = story.fire(event)

        #expect(walk.startedQuests.compactMap { quests.quest($0)?.editorID } == Self.escapeQuests)
        #expect(walk.tally.failureTotal == 0)
        for quest in walk.startedQuests {
            #expect(story.state(of: quest)?.isEmpty == false)
        }
        // A second fire finds both quests running, so it starts nothing.
        #expect(story.fire(event).startedQuests.isEmpty)
    }
}
