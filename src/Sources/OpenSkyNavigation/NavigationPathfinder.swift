// Deterministic A* over resident navmesh triangles. The open
// heap and score maps retain capacity across queries. A shared-edge step costs
// centroid -> edge midpoint -> next centroid; the heuristic is straight-line
// centroid distance. Load doors are not crossed here: the route over whole
// navmeshes plans them first (NavigationPathRequest).

public import HeapModule
import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyWorldInterface
import simd

nonisolated enum NavigationPortal: Equatable, Sendable {
    case edge(SIMD3<Float>, SIMD3<Float>)
    /// A ledge edge link: a jump up or a drop down from `source` on the source edge to
    /// `destination` on the target triangle.
    case ledge(source: SIMD3<Float>, destination: SIMD3<Float>)
}

nonisolated public struct NavigationTransition: Equatable, Sendable {
    let target: NavigationTriangleID
    let portal: NavigationPortal
}

nonisolated public struct NavigationCameFrom: Sendable {
    let node: NavigationTriangleID
    let portal: NavigationPortal
}

nonisolated public struct NavigationOpenEntry: Comparable, Sendable {
    public let node: NavigationTriangleID
    public let cost: Float
    public let heuristic: Float

    /// Cost, then heuristic, then triangle: a strict total order, so equal
    /// inputs always expand triangles in the same order.
    public static func < (lhs: Self, rhs: Self) -> Bool {
        if lhs.cost != rhs.cost {
            return lhs.cost < rhs.cost
        }
        if lhs.heuristic != rhs.heuristic {
            return lhs.heuristic < rhs.heuristic
        }
        return lhs.node < rhs.node
    }
}

nonisolated public struct NavigationQueryScratch: Sendable {
    public var openHeap = Heap<NavigationOpenEntry>()
    public var transitions: [NavigationTransition] = []
    public var cameFrom: [NavigationTriangleID: NavigationCameFrom] = [:]
    public var costs: [NavigationTriangleID: Float] = [:]
    public var closed: Set<NavigationTriangleID> = []
    public var corridor: [NavigationTriangleID] = []
    public var corridorTransitions: [NavigationTransition] = []

    public init() {}

    public mutating func reset() {
        // Heap has no removeAll(keepingCapacity:); this form keeps the storage.
        openHeap.removeAll { _ in true }
        transitions.removeAll(keepingCapacity: true)
        cameFrom.removeAll(keepingCapacity: true)
        costs.removeAll(keepingCapacity: true)
        closed.removeAll(keepingCapacity: true)
        corridor.removeAll(keepingCapacity: true)
        corridorTransitions.removeAll(keepingCapacity: true)
    }

    public mutating func push(_ entry: NavigationOpenEntry) {
        openHeap.insert(entry)
    }

    public mutating func pop() -> NavigationOpenEntry? {
        openHeap.popMin()
    }
}

nonisolated extension RuntimeNavigationGraph {
    public enum Pathfinder: Sendable {
        static func search(
            _ ends: NavigationProjectedEndpoints,
            _ goal: NavigationSearchGoal,
            graph: RuntimeNavigationGraph,
            scratch: inout NavigationQueryScratch
        ) -> NavigationPathResult {
            let (start, target, query) = (ends.start, ends.target, goal.query)
            scratch.reset()
            scratch.costs[start.triangle] = 0
            let firstHeuristic = heuristic(start.triangle, target: target.triangle, in: graph)
            scratch.push(NavigationOpenEntry(
                node: start.triangle, cost: firstHeuristic, heuristic: firstHeuristic
            ))

            var expanded = 0
            var nearest = NavigationNearest(start.triangle, graph: graph, goal: target.position)
            while let entry = scratch.pop() {
                guard !scratch.closed.contains(entry.node) else { continue }
                scratch.closed.insert(entry.node)
                expanded += 1
                nearest.consider(entry.node)
                if entry.node == target.triangle {
                    return makePath(
                        endpoints: ends, asked: (query, expanded), graph: graph, scratch: &scratch
                    )
                }
                expand(
                    entry.node,
                    toward: goal.with(target: target.triangle),
                    graph: graph,
                    scratch: &scratch
                )
            }
            guard
                let partial = partialEndpoints(
                    to: nearest.node, from: start, query: query, graph: graph
                )
            else { return .miss(.disconnected) }
            return makePath(
                endpoints: partial, asked: (query, expanded), graph: graph, scratch: &scratch
            )
        }

        private static func expand(
            _ node: NavigationTriangleID,
            toward goal: NavigationSearchGoal,
            graph: RuntimeNavigationGraph,
            scratch: inout NavigationQueryScratch
        ) {
            let target = goal.target
            guard let baseCost = scratch.costs[node] else { return }
            graph.transitions(
                from: node, largeActor: goal.query.largeActor, into: &scratch.transitions
            )
            for transition in scratch.transitions
                where !scratch.closed.contains(transition.target)
                && goal.navmeshes?.contains(transition.target.navmesh) != false
            {
                let entersWater = graph.triangle(transition.target)?.flags.contains(.water) == true
                guard
                    goal.query.water.enters(water: entersWater),
                    let step = transitionCost(
                        transition,
                        from: node,
                        in: graph,
                        query: goal.query
                    )
                else { continue }
                let newCost = baseCost + step
                if let oldCost = scratch.costs[transition.target], newCost >= oldCost {
                    continue
                }
                scratch.costs[transition.target] = newCost
                scratch.cameFrom[transition.target] = NavigationCameFrom(
                    node: node, portal: transition.portal
                )
                let estimate = heuristic(transition.target, target: target, in: graph)
                scratch.push(NavigationOpenEntry(
                    node: transition.target,
                    cost: newCost + estimate,
                    heuristic: estimate
                ))
            }
        }

        /// The cost of one step: the flat distance between the two triangle centres, times
        /// the factors of docs/skyrim/ai/navigation.md#search. Nil when an open door refuses it.
        private static func transitionCost(
            _ transition: NavigationTransition,
            from source: NavigationTriangleID,
            in graph: RuntimeNavigationGraph,
            query: NavigationPathQuery
        ) -> Float? {
            guard
                let sourceTriangle = graph.triangle(source),
                let targetTriangle = graph.triangle(transition.target)
            else { return .greatestFiniteMagnitude }
            guard let doors = graph.obstacleCost(entering: transition.target, query: query)
            else { return nil }
            let sourceCenter = sourceTriangle.centroid
            let targetCenter = targetTriangle.centroid
            let flat = simd_distance(sourceCenter.xy, targetCenter.xy)
            var width: Float = 1
            switch transition.portal {
            case let .edge(first, second):
                width = NavigationCost.widthFactor(edgeLength: simd_distance(first.xy, second.xy))
            case .ledge:
                break
            }
            let water: Float = query.water != .walksAndSwims ? 1 : NavigationCost.waterFactor(
                from: sourceTriangle.flags.contains(.water),
                to: targetTriangle.flags.contains(.water)
            )
            let preferred = NavigationCost.preferredFactor(
                from: sourceTriangle.flags.contains(.preferred),
                to: targetTriangle.flags.contains(.preferred), avoids: query.avoidsPreferred
            )
            // An open door's cost comes before the width and avoid zone factors.
            return (flat * water * preferred + doors) * width
                * NavigationCost.avoidFactor(at: targetCenter, zones: query.avoidZones)
        }

        /// The straight distance, scaled so that it never passes the real cost: a preferred
        /// triangle and a wide edge make a step cheap.
        private static func heuristic(
            _ node: NavigationTriangleID,
            target: NavigationTriangleID,
            in graph: RuntimeNavigationGraph
        ) -> Float {
            guard
                let start = graph.triangle(node)?.centroid,
                let finish = graph.triangle(target)?.centroid
            else { return 0 }
            let scale = graph.hasPreferredTriangles
                ? NavigationCost.preferredFactor : NavigationCost.widestEdgeFactor
            return simd_distance(start.xy, finish.xy) * scale
        }

        static func makePath(
            endpoints: NavigationProjectedEndpoints,
            asked: (query: NavigationPathQuery, expanded: Int),
            graph: RuntimeNavigationGraph,
            scratch: inout NavigationQueryScratch
        ) -> NavigationPathResult {
            let (query, expanded) = asked
            scratch.corridor.append(endpoints.target.triangle)
            var current = endpoints.target.triangle
            while current != endpoints.start.triangle {
                guard let previous = scratch.cameFrom[current] else {
                    return .miss(.disconnected)
                }
                scratch.corridorTransitions.append(NavigationTransition(
                    target: current, portal: previous.portal
                ))
                current = previous.node
                scratch.corridor.append(current)
            }
            scratch.corridor.reverse()
            scratch.corridorTransitions.reverse()
            let pulled = NavigationFunnel.pull(NavigationFunnelInput(
                corridor: scratch.corridor,
                transitions: scratch.corridorTransitions,
                start: endpoints.start.position,
                target: endpoints.target.position,
                radius: query.capsuleRadius
            ), graph: graph)
            var path = NavigationPath(
                waypoints: pulled.waypoints,
                doorCrossings: pulled.doorCrossings,
                stats: NavigationPathStats(
                    nodesExpanded: expanded,
                    corridorTriangleCount: scratch.corridor.count
                ),
                corridor: scratch.corridor,
                cellSequences: graph.cellSequences(of: scratch.corridor),
                target: endpoints.goal ?? query.target,
                ledgeCrossings: pulled.ledgeCrossings
            )
            path.isIncomplete = endpoints.isIncomplete
            return .path(path)
        }
    }
}

nonisolated struct NavigationProjectedEndpoints {
    let start: NavigationProjection
    let target: NavigationProjection
    /// The goal the path keeps, when a partial path moved it to the path's end.
    var goal: SIMD3<Float>?
    var isIncomplete = false
}

nonisolated extension RuntimeNavigationGraph {
    /// The state of each cell under `corridor`, so a change of one makes the path outdated.
    func cellSequences(of corridor: [NavigationTriangleID]) -> [CellSceneLocation: UInt64] {
        var sequences: [CellSceneLocation: UInt64] = [:]
        for node in corridor {
            guard
                let cell = mesh(containing: node)?.cell, let sequence = installedCells[cell]
            else { continue }
            sequences[cell] = sequence
        }
        return sequences
    }

    func triangle(_ node: NavigationTriangleID) -> RuntimeNavigationTriangle? {
        mesh(containing: node)?.triangle(node.triangle)
    }

    func transitions(
        from node: NavigationTriangleID,
        largeActor: Bool = false,
        into result: inout [NavigationTransition]
    ) {
        result.removeAll(keepingCapacity: true)
        guard let mesh = mesh(containing: node), let triangle = mesh.triangle(node.triangle) else {
            return
        }
        let linkFlags: [NavmeshGeometry.TriangleFlags] = [
            .edge01Link, .edge12Link, .edge20Link
        ]
        for edge in 0 ..< 3 {
            let neighbor = triangle.neighbors[edge]
            guard neighbor >= 0 else { continue }
            let target: NavigationTriangleID
            var isLedge = false
            if triangle.flags.contains(linkFlags[edge]) {
                guard mesh.edgeLinks.indices.contains(Int(neighbor)) else { continue }
                let link = mesh.edgeLinks[Int(neighbor)]
                guard link.triangle >= 0 else { continue }
                target = NavigationTriangleID(
                    navmesh: link.navmesh, triangle: Int(link.triangle)
                )
                switch link.type {
                case .portal: isLedge = false
                case .ledgeDown: isLedge = true
                // A ledge is stored twice; its up side is never climbed (navigation.md).
                case .ledgeUp, .enableDisablePortal, nil: continue
                }
            } else {
                target = NavigationTriangleID(navmesh: node.navmesh, triangle: Int(neighbor))
            }
            guard
                let targetTriangle = self.triangle(target),
                targetTriangle.isWalkable(largeActor: largeActor)
            else { continue }
            let edgeVertices = Self.edge(edge, of: triangle)
            if isLedge {
                let from = (edgeVertices.0 + edgeVertices.1) / 2
                result.append(NavigationTransition(
                    target: target,
                    portal: .ledge(
                        source: from,
                        destination: NavigationGeometry.closestPoint(on: targetTriangle, to: from)
                    )
                ))
                continue
            }
            result.append(NavigationTransition(
                target: target,
                portal: .edge(edgeVertices.0, edgeVertices.1)
            ))
        }
        result.sort(by: Self.transitionPrecedes)
    }

    static func edge(
        _ index: Int,
        of triangle: RuntimeNavigationTriangle
    ) -> (SIMD3<Float>, SIMD3<Float>) {
        switch index {
        case 0: (triangle.vertices.first, triangle.vertices.second)
        case 1: (triangle.vertices.second, triangle.vertices.third)
        default: (triangle.vertices.third, triangle.vertices.first)
        }
    }

    private static func transitionPrecedes(
        _ lhs: NavigationTransition,
        _ rhs: NavigationTransition
    ) -> Bool {
        if lhs.target != rhs.target {
            return lhs.target < rhs.target
        }
        switch (lhs.portal, rhs.portal) {
        case let (.ledge(leftFrom, _), .ledge(rightFrom, _)):
            return (leftFrom.x, leftFrom.y, leftFrom.z) < (rightFrom.x, rightFrom.y, rightFrom.z)
        case (.edge, .ledge):
            return true
        case (.ledge, .edge):
            return false
        case let (.edge(leftFirst, leftSecond), .edge(rightFirst, rightSecond)):
            if leftFirst != rightFirst {
                return (leftFirst.x, leftFirst.y, leftFirst.z)
                    < (rightFirst.x, rightFirst.y, rightFirst.z)
            }
            return (leftSecond.x, leftSecond.y, leftSecond.z)
                < (rightSecond.x, rightSecond.y, rightSecond.z)
        }
    }
}

/// The factors of the path cost (docs/skyrim/ai/navigation.md#search).
nonisolated enum NavigationCost {
    /// `fPreferredTriangleMultiplier`: a step into a preferred triangle.
    static let preferredFactor: Float = 0.01
    /// `fAvoidPreferredTriangleMultiplier`: a step inside preferred triangles, for a
    /// request that avoids them.
    static let avoidPreferredFactor: Float = 3
    /// `fAvoidPreferredTriangleCrossingMultiplier`: a step into one from outside.
    static let avoidPreferredCrossingFactor: Float = 10

    /// The factor of a step for one triangle flag: the crossing factor when the two
    /// triangles differ in it, either way, times the inside factor when the target has it.
    static func flagFactor(
        from source: Bool, to target: Bool, inside: Float, crossing: Float
    ) -> Float {
        (source != target ? crossing : 1) * (target ? inside : 1)
    }

    static func preferredFactor(from source: Bool, to target: Bool, avoids: Bool) -> Float {
        avoids
            ? flagFactor(
                from: source, to: target,
                inside: avoidPreferredFactor, crossing: avoidPreferredCrossingFactor
            )
            : flagFactor(from: source, to: target, inside: preferredFactor, crossing: 1)
    }

    /// `fWaterTriangleCostMultiplier`: a step inside water.
    static let waterFactor: Float = 4
    /// `fWaterTriangleCrossingCostMultiplier`: a step between land and water, either way.
    static let waterCrossingFactor: Float = 5
    /// `fMaxEdgeLength`: an edge this long or longer has the lowest width factor.
    static let widestEdge: Float = 512
    static let widestEdgeFactor: Float = 0.5

    /// From 1 for an edge of no length down to 0.5 for an edge of 512 units or more.
    static func widthFactor(edgeLength: Float) -> Float {
        (1 + simd_clamp(1 - edgeLength / widestEdge, 0, 1)) * 0.5
    }

    /// 1 plus each zone's share at the point the step moves to.
    static func avoidFactor(at point: SIMD3<Float>, zones: [NavigationAvoidZone]) -> Float {
        zones.reduce(1) { $0 + $1.extra(at: point) }
    }

    static func waterFactor(from sourceIsWater: Bool, to targetIsWater: Bool) -> Float {
        flagFactor(
            from: sourceIsWater, to: targetIsWater, inside: waterFactor,
            crossing: waterCrossingFactor
        )
    }
}

nonisolated extension SIMD3<Float> {
    fileprivate var xy: SIMD2<Float> {
        SIMD2(x, y)
    }
}
