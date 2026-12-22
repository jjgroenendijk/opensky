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
    /// Whether an actor is at the High process level. Only such an actor holds records.
    private let isHigh: (ReferenceKey) -> Bool
    /// Makes one actor detect again at its next detection update.
    private let detectAgain: (ReferenceKey) -> Void

    init(
        isHigh: @escaping (ReferenceKey) -> Bool = { _ in true },
        detectAgain: @escaping (ReferenceKey) -> Void = { _ in }
    ) {
        self.isHigh = isHigh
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

    /// The full reset of one actor: its own records and every record about it. The actor and
    /// each one that had such a record detect again. It works only for a High actor.
    func reset(actor: ReferenceKey) {
        guard isHigh(actor) else {
            dropAbsentObservers()
            return
        }
        let observers = answers.keys.filter { $0.target == actor }.map(\.observer)
        answers = answers.filter { $0.key.observer != actor && $0.key.target != actor }
        for observer in Set(observers + [actor]).sorted() {
            detectAgain(observer)
        }
    }

    /// An observer that leaves the High level loses its records. A record about an actor
    /// that left stays, and counts again when that actor returns.
    func dropAbsentObservers() {
        let present = Set(answers.keys.map(\.observer)).filter(isHigh)
        answers = answers.filter { present.contains($0.key.observer) }
    }

    /// A relationship rank clears one record: the first actor's about the second.
    func reset(of observer: ReferenceKey, toward target: ReferenceKey) {
        answers[HostilityPair(observer: observer, target: target)] = nil
        detectAgain(observer)
    }
}
