// The reactions `FactionCoordinator` keeps per ordered actor pair, and the resets that
// clear them. See docs/skyrim/ai/hostility.md.

import OpenSkyFactionsInterface
import OpenSkyFormatsESM
import OpenSkyGameData

nonisolated struct HostilityPair: Hashable, Sendable {
    let observer: ReferenceKey
    let target: ReferenceKey
}

/// What the records say about a pair. The stored hostility is not part of it, so a fight
/// that starts or stops needs no new derivation.
nonisolated struct HostilityPairAnswer: Equatable, Sendable {
    let derived: HostilityDecision
    let factionReaction: ActorReaction
}

/// A class, because the faction and relationship runtimes report their writes to it.
@MainActor
final class HostilityPairCache {
    private var restoreRevision: UInt64?
    private var answers: [HostilityPair: HostilityPairAnswer] = [:]
    /// Runs the next detection pass of one actor at once, or of every actor with nil.
    private let detectAgain: (ReferenceKey?) -> Void

    init(detectAgain: @escaping (ReferenceKey?) -> Void = { _ in }) {
        self.detectAgain = detectAgain
    }

    subscript(pair: HostilityPair) -> HostilityPairAnswer? {
        get { answers[pair] }
        set { answers[pair] = newValue }
    }

    /// Drops every answer after a new game or a load.
    func expire(restoreRevision current: UInt64) {
        guard restoreRevision != current else { return }
        resetAll()
        restoreRevision = current
    }

    func resetAll() {
        answers.removeAll(keepingCapacity: true)
    }

    /// The full reset of one actor: its own records and every record about it.
    func reset(actor: ReferenceKey) {
        guard !answers.isEmpty else { return }
        answers = answers.filter { $0.key.observer != actor && $0.key.target != actor }
        detectAgain(nil)
    }

    /// A relationship rank clears one record: the first actor's about the second.
    func reset(of observer: ReferenceKey, toward target: ReferenceKey) {
        answers[HostilityPair(observer: observer, target: target)] = nil
        detectAgain(observer)
    }
}
