// Picks one ambient idle for an actor from a marker's IDLA list or from the
// related-idle tree, and records why every other candidate lost. The rules
// and their sources: docs/skyrim/animation/idle-runtime.md.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyWorldInterface

nonisolated enum IdleSelectionOrder: Equatable, Sendable {
    /// Any passing candidate, picked at random.
    case random
    /// The first passing candidate at or after the marker's next index.
    case sequence
}

nonisolated public struct IdleSelection: Sendable {
    public let chosen: ResolvedRecord<IdleAnimation>?
    public let trace: [IdleCandidateTrace]
    /// Index of the marker entry that won, or nil for a tree or no choice.
    public let chosenEntry: Int?
}

nonisolated public struct IdleSelector {
    typealias Children = (ResolvedFormID) -> [ResolvedRecord<IdleAnimation>]
    /// The failing condition's name, or nil when the conditions pass.
    typealias Check = (IdleAnimation) -> String?

    private let children: Children
    private let check: Check
    /// Whether the actor uses the tree an idle is in. Tested once, where a walk starts.
    private let usesTree: (ResolvedFormID) -> Bool

    init(
        children: @escaping Children, usesTree: @escaping (ResolvedFormID) -> Bool = { _ in true },
        check: @escaping Check
    ) {
        self.children = children
        self.usesTree = usesTree
        self.check = check
    }

    /// `behavior` is the root behavior file of the actor, lowercased. Nil uses no tree.
    init(store: IdleStore, behavior: String?, check: @escaping Check) {
        self.init(
            children: { id in store.forest.children(of: id).compactMap { store.idles.record($0) } },
            usesTree: { behavior != nil && store.treeFile(of: $0) == behavior },
            check: check
        )
    }

    /// A marker's IDLA list. `random` gets the passing count and returns an
    /// index below it, so a test can pin the choice.
    func select(
        entries: [ResolvedRecord<IdleAnimation>],
        order ordering: (kind: IdleSelectionOrder, start: Int),
        played: Set<ResolvedFormID>,
        random: (Int) -> Int
    ) -> IdleSelection {
        let (order, startIndex) = ordering
        let first = entries.isEmpty ? 0 : ((startIndex % entries.count) + entries.count)
            % entries.count
        let visitOrder = order == .sequence
            ? Array(first ..< entries.count) + Array(0 ..< first)
            : Array(entries.indices)
        var results: [Int: Walk] = [:]
        for index in visitOrder {
            let entry = entries[index]
            if played.contains(entry.id) {
                results[index] = Walk(chosen: nil, trace: [trace(entry, 0, .alreadyPlayed)])
                continue
            }
            let walk = start(at: entry)
            results[index] = walk
            if order == .sequence, walk.chosen != nil {
                break
            }
        }
        let playable = visitOrder.filter { results[$0]?.chosen != nil }
        let winner: Int? = switch order {
        case .sequence: playable.first
        case .random: playable.isEmpty
            ? nil : playable[min(max(random(playable.count), 0), playable.count - 1)]
        }
        let traces = visitOrder.flatMap { index in
            guard let result = results[index] else {
                return notReached(entries[index], depth: 0)
            }
            return index == winner ? result.trace : demoted(result.trace)
        }
        return IdleSelection(
            chosen: winner.flatMap { results[$0]?.chosen },
            trace: traces,
            chosenEntry: winner
        )
    }

    /// The related-idle tree: the first passing root in sibling order, then the
    /// deepest passing child below it.
    public func select(roots: [ResolvedRecord<IdleAnimation>]) -> IdleSelection {
        var traces: [IdleCandidateTrace] = []
        for (index, root) in roots.enumerated() {
            let walk = start(at: root)
            traces += walk.trace
            if let chosen = walk.chosen {
                traces += roots.dropFirst(index + 1).flatMap { notReached($0, depth: 0) }
                return IdleSelection(chosen: chosen, trace: traces, chosenEntry: nil)
            }
        }
        return IdleSelection(chosen: nil, trace: traces, chosenEntry: nil)
    }

    /// Every passing idle with an event, depth first: a node, then its children in
    /// sibling order. A failing node hides everything below it. Flight path builders read
    /// the tree this way (docs/skyrim/world/dragon-landing.md#candidates).
    public func passing(roots: [ResolvedRecord<IdleAnimation>]) -> [ResolvedRecord<IdleAnimation>] {
        roots.filter { usesTree($0.id) }.flatMap(passing(below:))
    }

    private func passing(below node: ResolvedRecord<IdleAnimation>)
        -> [ResolvedRecord<IdleAnimation>]
    {
        guard check(node.record) == nil else { return [] }
        let own = node.record.animationEvent?.isEmpty == false ? [node] : []
        return own + children(node.id).flatMap(passing(below:))
    }

    private struct Walk {
        let chosen: ResolvedRecord<IdleAnimation>?
        let trace: [IdleCandidateTrace]
    }

    private func start(at node: ResolvedRecord<IdleAnimation>) -> Walk {
        guard usesTree(node.id) else {
            return Walk(chosen: nil, trace: [trace(node, 0, .rejected("behavior graph"))])
        }
        return walk(node, depth: 0)
    }

    /// A passing node hands over to its first playable child; it plays itself
    /// only when no child does.
    private func walk(_ node: ResolvedRecord<IdleAnimation>, depth: Int) -> Walk {
        let below = children(node.id)
        if let failure = check(node.record) {
            return Walk(
                chosen: nil,
                trace: [trace(node, depth, .rejected(failure))]
                    + below.flatMap { notReached($0, depth: depth + 1) }
            )
        }
        var childTraces: [IdleCandidateTrace] = []
        for (index, child) in below.enumerated() {
            let result = walk(child, depth: depth + 1)
            childTraces += result.trace
            if let chosen = result.chosen {
                childTraces += below.dropFirst(index + 1)
                    .flatMap { notReached($0, depth: depth + 1) }
                return Walk(chosen: chosen, trace: [trace(node, depth, .passed)] + childTraces)
            }
        }
        guard node.record.animationEvent?.isEmpty == false else {
            return Walk(chosen: nil, trace: [trace(node, depth, .noAnimation)] + childTraces)
        }
        return Walk(chosen: node, trace: [trace(node, depth, .chosen)] + childTraces)
    }

    private func notReached(
        _ node: ResolvedRecord<IdleAnimation>,
        depth: Int
    ) -> [IdleCandidateTrace] {
        [trace(node, depth, .notReached)]
            + children(node.id).flatMap { notReached($0, depth: depth + 1) }
    }

    private func demoted(_ traces: [IdleCandidateTrace]) -> [IdleCandidateTrace] {
        traces.map {
            $0.verdict == .chosen
                ? IdleCandidateTrace(
                    id: $0.id, editorID: $0.editorID, depth: $0.depth, verdict: .passed
                )
                : $0
        }
    }

    private func trace(
        _ node: ResolvedRecord<IdleAnimation>,
        _ depth: Int,
        _ verdict: IdleCandidateTrace.Verdict
    ) -> IdleCandidateTrace {
        IdleCandidateTrace(
            id: node.id, editorID: node.record.editorID, depth: depth, verdict: verdict
        )
    }
}
