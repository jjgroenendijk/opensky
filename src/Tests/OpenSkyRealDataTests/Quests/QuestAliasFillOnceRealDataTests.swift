// Two alias passes on the user's install, in the order of a session start: the start-game
// pass, then the quest scripts. Filling once per run must leave every alias as a fresh fill
// in each pass leaves it. The search covers the persistent
// references, as at the title screen, where no cell is loaded.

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

struct QuestAliasFillOnceRealDataTests {
    /// What one session start leaves: every table, the quests whose fill failed, and the
    /// searches it built.
    private struct Start {
        var tables: [ReferenceKey: QuestAliasState] = [:]
        var failed: Set<ReferenceKey> = []
        var searches = 0
    }

    private final class Counter {
        var searches = 0
    }

    /// The install's quests and world, read once for both starts.
    private struct Install {
        let quests: QuestStore
        let locations: LocationStore
        let persistent: RuntimeReferenceIndex
    }

    @MainActor
    @Test(.enabled(if: RealDataEnvironment.hasDataRoot))
    func fillingOncePerRunKeepsEveryAlias() throws {
        let root = try #require(RealDataEnvironment.dataRoot)
        let plugins = ActivePluginFiles.load(root: root)
        let quests = QuestStore(plugins: plugins)
        let locations = LocationStore(plugins: plugins)
        let install = Install(
            quests: quests, locations: locations,
            persistent: RuntimeReferenceIndex(persistent: locations.persistentPlacements)
        )
        let once = Self.sessionStart(install, freshEachPass: false)
        let everyPass = Self.sessionStart(install, freshEachPass: true)
        #expect(once.tables.count == everyPass.tables.count)
        for (key, table) in everyPass.tables {
            #expect(once.tables[key] == table, "\(key) fills differently")
        }
        #expect(once.failed == everyPass.failed)
        #expect(once.searches <= everyPass.searches)
        print(
            "[INFO] tables \(once.tables.count), failed \(once.failed.count), searches "
                + "\(once.searches) once, \(everyPass.searches) every pass"
        )
    }

    /// `freshEachPass` gives each pass a new runtime over the same store, so no pass
    /// knows what an earlier one filled: the behaviour before fills were kept per run.
    @MainActor
    private static func sessionStart(_ install: Install, freshEachPass: Bool) -> Start {
        let store = WorldStateStore()
        let counter = Counter()
        func makeRuntime() -> QuestRuntime {
            var runtime = QuestRuntime(
                store: store, quests: install.quests, locations: install.locations
            )
            runtime.referenceSearch = {
                counter.searches += 1
                var context = ConditionContext(functions: .standard)
                context.data = ConditionDataResolution(locations: install.locations)
                var search = QuestReferenceSearch(
                    references: .empty, origin: nil, context: context
                )
                search.persistent = install.persistent
                return search
            }
            return runtime
        }
        var start = Start()
        var runtime = makeRuntime()
        _ = runtime.runSessionStart(starter: nil)
        if freshEachPass {
            runtime = makeRuntime()
        }
        start.failed.formUnion(fillRunning(runtime))
        start.tables = runtime.aliasTables()
        start.searches = counter.searches
        return start
    }

    /// What attaching the quest scripts does: fill each running quest that no start gave a
    /// state, counting failures.
    @MainActor
    private static func fillRunning(_ runtime: QuestRuntime) -> Set<ReferenceKey> {
        var failed: Set<ReferenceKey> = []
        let saved = runtime.resolution()
        for entry in runtime.runningQuests() where !saved.hasRuntimeState(entry.quest.formID) {
            do {
                try runtime.fillAliases(of: entry.quest, key: entry.key)
            } catch {
                failed.insert(entry.key)
            }
        }
        return failed
    }
}
