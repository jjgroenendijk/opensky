// The list of the global wildcards (`FLAG_IS_GLOBAL_WILDCARD`) of a whole character. It is
// built once, by one walk over the nodes of the root graph and every file it refers to.
// Rules: docs/skyrim/animation/behavior-state-machines.md#global-wildcards.

import Foundation
import OpenSkyFormatsAnimation

/// A global wildcard and the machines that lead to it.
nonisolated struct BehaviorGlobalWildcardRoute {
    struct Step {
        /// The behavior references from the root down to the graph that holds `machine`. A
        /// path, not an instance, so every actor over the same file shares the route.
        let holderPath: [String]
        let machine: HKXPointerTarget
        /// The state that leads on. For the last step, the wildcard's own machine, it is the
        /// wildcard's target.
        let stateId: Int
    }

    let eventName: String
    let info: HKBStateMachineTransitionInfo
    /// Outermost first.
    let steps: [Step]
}

/// Which graph a shared list is for.
nonisolated struct BehaviorGlobalWildcardKey: Hashable {
    let root: HKXPointerTarget?
    let followsReferences: Bool
}

nonisolated struct BehaviorGlobalWildcardList {
    let routes: [BehaviorGlobalWildcardRoute]
    /// Lowercased event name -> indices into `routes`, in order.
    let routesByEvent: [String: [Int]]

    init(routes: [BehaviorGlobalWildcardRoute]) {
        self.routes = routes
        routesByEvent = Dictionary(grouping: routes.indices) {
            routes[$0].eventName.lowercased()
        }
    }

    func routes(on event: String) -> [BehaviorGlobalWildcardRoute] {
        (routesByEvent[event.lowercased()] ?? []).map { routes[$0] }
    }
}

/// The walk that finds the wildcards: depth first, each node and each file once, so the first
/// path to a machine is the only one.
nonisolated struct BehaviorGlobalWildcardWalk {
    private struct Place: Hashable {
        let holderPath: [String]
        let node: HKXPointerTarget
    }

    /// Where the walk is: the graph, and the way to it.
    private struct Position {
        let graph: BehaviorGraphInstance
        var holderPath: [String] = []
        var steps: [BehaviorGlobalWildcardRoute.Step] = []

        func below(_ machine: HKXPointerTarget, state stateId: Int) -> Self {
            var next = self
            next.steps.append(.init(holderPath: holderPath, machine: machine, stateId: stateId))
            return next
        }
    }

    private var visited: Set<Place> = []
    private var files: Set<String> = []
    private var routes: [BehaviorGlobalWildcardRoute] = []

    static func list(from root: BehaviorGraphInstance) -> BehaviorGlobalWildcardList {
        var walk = Self()
        walk.visit(root.root, at: Position(graph: root))
        return BehaviorGlobalWildcardList(routes: walk.routes)
    }

    private mutating func visit(_ target: HKXPointerTarget?, at position: Position) {
        let graph = position.graph
        guard
            let target,
            visited.insert(Place(holderPath: position.holderPath, node: target)).inserted,
            let node = graph.compiledNode(at: target) else { return }
        if let machine = node.object as? HKBStateMachine {
            visit(machine, at: target, position)
        } else if let name = (node.object as? HKBBehaviorReferenceGenerator)?.behaviorName {
            guard
                files.insert(BehaviorGraphInstance.ChildGraphs.referenceKey(name)).inserted,
                let child = graph.childGraphs.referencedGraph(named: name) else { return }
            visit(child.root, at: Position(
                graph: child, holderPath: position.holderPath + [name], steps: position.steps
            ))
        } else {
            for child in node.children {
                visit(child, at: position)
            }
        }
    }

    /// The states in array order, disabled ones too.
    private mutating func visit(
        _ machine: HKBStateMachine, at target: HKXPointerTarget, _ position: Position
    ) {
        let graph = position.graph
        for info in Self.ownWildcards(of: machine, in: graph) {
            guard let name = graph.events.name(at: info.eventId) else { continue }
            routes.append(BehaviorGlobalWildcardRoute(
                eventName: name, info: info,
                steps: position.below(target, state: info.toStateId).steps
            ))
        }
        for case let state? in machine.states {
            guard
                let info = graph.object(at: state, as: HKBStateMachineStateInfo.self),
                let generator = info.generator else { continue }
            visit(generator, at: position.below(target, state: info.stateId))
        }
    }

    /// One wildcard for each event: the one with the highest priority, and the first on a tie.
    private static func ownWildcards(
        of machine: HKBStateMachine, in graph: BehaviorGraphInstance
    ) -> [HKBStateMachineTransitionInfo] {
        guard
            let target = machine.wildcardTransitions,
            let array = graph.object(at: target, as: HKBStateMachineTransitionInfoArray.self)
        else { return [] }
        var kept: [HKBStateMachineTransitionInfo] = []
        for info in array.transitions
            where info.flags & BehaviorTransitionFlag.globalWildcard != 0
        {
            guard let index = kept.firstIndex(where: { $0.eventId == info.eventId }) else {
                kept.append(info)
                continue
            }
            if info.priority > kept[index].priority {
                kept[index] = info
            }
        }
        return kept
    }
}
