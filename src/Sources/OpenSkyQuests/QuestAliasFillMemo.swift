// The fills that left a quest's alias table empty, or failed, in the quest's current run.
// Aliases fill once, when the quest starts (docs/skyrim/quests/state.md#when-aliases-fill),
// so a later step of the same run reads this result instead of searching again.

import OpenSkyFormatsESM
import OpenSkyQuestsInterface
import OpenSkyWorldState

/// Not saved. A load or a new game restores the store, and a restore drops every entry.
@MainActor
final class QuestAliasFillMemo {
    private struct Run: Hashable {
        let number: UInt32
        let restoreRevision: UInt64
    }

    /// The start-game pass of a new game runs now, which switches the reserved rule off
    /// (docs/skyrim/quests/alias-fills.md#the-pass-of-a-new-game).
    var isNewGamePass = false

    private struct Waiting {
        let quest: ReferenceKey
        let restoreRevision: UInt64
        let job: QuestAliasFillJob
    }

    private var deleted: (revision: UInt64, references: Set<ReferenceKey>)?

    /// The references the store deletes, kept until a deletion changes, because the search
    /// of every quest asks for them.
    func deletedReferences(in store: WorldStateStore) -> Set<ReferenceKey> {
        let revision = store.revision(of: [ReferenceDeletionState.componentKind])
        if let deleted, deleted.revision == revision {
            return deleted.references
        }
        let references = Set(store.sortedDirtyKeys().filter {
            store.component(ReferenceDeletionState.self, for: $0)?.isDeleted == true
        })
        deleted = (revision, references)
        return references
    }

    /// The one fill that goes on in a later frame.
    private var waiting: Waiting?

    private var entries: [ReferenceKey: (run: Run, failure: QuestError?)] = [:]

    /// The result this run already has, or nil when it has none: `.success` for an empty
    /// table, `.failure` for a required alias that stayed empty. A stopped quest has
    /// none, because its fill is the start of a new run.
    func outcome(
        of key: ReferenceKey, state: QuestRuntimeState, store: WorldStateStore
    ) -> Result<Void, QuestError>? {
        guard
            state.isRunning, let entry = entries[key],
            entry.run == Self.run(of: state, store: store)
        else { return nil }
        return entry.failure.map { .failure($0) } ?? .success(())
    }

    /// A failure is kept only for a running quest: a stopped one stays stopped, so its
    /// next start searches again.
    func record(
        _ key: ReferenceKey, state: QuestRuntimeState, store: WorldStateStore,
        failure: QuestError?
    ) {
        guard failure == nil || state.isRunning else { return }
        entries[key] = (Self.run(of: state, store: store), failure)
    }

    func forget(_ key: ReferenceKey) {
        entries[key] = nil
        dropWaitingFill(of: key)
    }

    func keepWaiting(_ job: QuestAliasFillJob, of quest: ReferenceKey, store: WorldStateStore) {
        waiting = Waiting(
            quest: quest, restoreRevision: store.revision(of: []), job: job
        )
    }

    /// The fill of `quest` that waits. A load drops it, so the fill starts again.
    func waitingFill(of quest: ReferenceKey, store: WorldStateStore) -> QuestAliasFillJob? {
        guard
            let waiting, waiting.quest == quest,
            waiting.restoreRevision == store.revision(of: [])
        else { return nil }
        return waiting.job
    }

    /// Drops the waiting fill of `quest`, or of any quest when it is nil.
    func dropWaitingFill(of quest: ReferenceKey? = nil) {
        if quest == nil || waiting?.quest == quest {
            waiting = nil
        }
    }

    /// The run the fill belongs to: the current one, or the one a start makes next.
    private static func run(of state: QuestRuntimeState, store: WorldStateStore) -> Run {
        Run(
            number: state.isRunning ? state.run : state.run &+ 1,
            restoreRevision: store.revision(of: [])
        )
    }
}
