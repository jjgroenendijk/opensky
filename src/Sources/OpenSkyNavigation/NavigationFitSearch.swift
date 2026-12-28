// The search over circles that turns one section of a corridor into a line round everything in
// its way. See docs/skyrim/ai/path-fitting.md#the-search-over-circles.

import HeapModule
import OpenSkyWorldInterface
import simd

/// One way of standing on a circle, and the cheapest way there.
nonisolated private struct FitNode {
    let circle: Int
    let turn: FitTurn
    let arrival: FitPlace
    let cost: Float
    let previous: Int?
    /// How far the path went round the circle before.
    let arc: Float
}

nonisolated private struct FitOpenEntry: Comparable {
    let total: Float
    let order: Int
    let node: Int
    let cost: Float

    /// Of two equal totals the newer one goes first.
    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.total != rhs.total ? lhs.total < rhs.total : lhs.order > rhs.order
    }
}

/// One circle of a found route: where the path arrives and how far it goes round.
nonisolated struct FitBend {
    let circle: FitCircle
    let turn: FitTurn
    let arrival: FitPlace
    let angle: Float
}

nonisolated struct FitSearch {
    private enum Link {
        /// No line leads there, or none that is worth a try.
        case none
        case refused
        case free(arrival: FitPlace, cost: Float, arc: Float)
    }

    private static let estimateShare: Float = 0.1
    private static let failureLimit = 4
    /// Two centres may differ this share of their distance in height, or `leastRise`.
    private static let riseShare: Float = 1.2
    private static let leastRise: Float = 25

    private let map: FitMap
    private let walk: FitWalk
    private let section: FitSection
    private var nodes: [FitNode?]
    private var open = Heap<FitOpenEntry>()
    private var order = 0

    init(_ section: FitSection, walk: FitWalk) {
        self.section = section
        self.walk = walk
        map = FitMap(section, walk: walk)
        nodes = Array(repeating: nil, count: map.circles.count * 2)
    }

    /// The bends from start to goal, or to the circle nearest the goal when nothing leads there.
    mutating func run() -> (bends: [FitBend], isComplete: Bool) {
        let first = Self.index(FitMap.start, .anticlockwise)
        keep(FitNode(
            circle: FitMap.start, turn: .anticlockwise, arrival: section.start, cost: 0,
            previous: nil, arc: 0
        ))
        var nearest = (node: first, estimate: estimate(FitMap.start))
        while let entry = open.popMin() {
            guard let node = nodes[entry.node], node.cost == entry.cost else { continue }
            guard node.circle != FitMap.goal else { return (bends(to: entry.node), true) }
            let left = estimate(node.circle)
            if left < nearest.estimate {
                nearest = (entry.node, left)
            }
            expand(entry.node)
        }
        return (bends(to: nearest.node), false)
    }

    private static func index(_ circle: Int, _ turn: FitTurn) -> Int {
        circle * 2 + (turn == .anticlockwise ? 0 : 1)
    }

    private func estimate(_ circle: Int) -> Float {
        Self.estimateShare
            * simd_distance(map.circles[circle].center, map.circles[FitMap.goal].center)
    }

    private mutating func keep(_ node: FitNode) {
        let index = Self.index(node.circle, node.turn)
        nodes[index] = node
        order += 1
        open.insert(FitOpenEntry(
            total: node.cost + estimate(node.circle), order: order, node: index, cost: node.cost
        ))
    }

    private mutating func expand(_ index: Int) {
        guard let circle = nodes[index]?.circle else { return }
        tryLinks(from: index, to: FitMap.goal)
        let isLimited = circle == FitMap.start || map.circles[circle].isCorner
        for list in map.corners(after: circle) {
            var failures = 0
            for corner in list where !isLimited || failures < Self.failureLimit {
                failures += tryLinks(from: index, to: corner) ? 0 : 1
            }
        }
        let ways = circle == FitMap.start ? map.startWays : []
        for other in ways + map.obstacles + map.goalWays {
            tryLinks(from: index, to: other)
        }
    }

    /// Tries every line to a circle. False when there was one and each was refused.
    @discardableResult
    private mutating func tryLinks(from index: Int, to circle: Int) -> Bool {
        guard let node = nodes[index], circle != node.circle else { return true }
        let isBack = node.previous.flatMap { nodes[$0]?.circle } == circle
        guard !isBack, risesLittle(from: node.circle, to: circle) else { return true }
        // A start or another point has no direction, so it reaches both ways round a circle.
        var wasRefused = false
        var wasFree = false
        for turn in map.circles[circle].turns {
            switch link(from: node, to: circle, turn) {
            case .none: break
            case .refused: wasRefused = true
            case let .free(arrival, cost, arc):
                wasFree = true
                keep(FitNode(
                    circle: circle, turn: turn, arrival: arrival, cost: cost, previous: index,
                    arc: arc
                ))
            }
        }
        return wasFree || !wasRefused
    }

    private func risesLittle(from first: Int, to second: Int) -> Bool {
        guard !section.isWater else { return true }
        let (from, to) = (map.circles[first], map.circles[second])
        let least = second == FitMap.goal ? FitRules.heightReach : Self.leastRise
        return abs(to.center.z - from.center.z)
            <= max(Self.riseShare * simd_distance(from.flat, to.flat), least)
    }

    private func link(from node: FitNode, to target: Int, _ turn: FitTurn) -> Link {
        let from = map.circles[node.circle]
        let to = map.circles[target]
        guard let tangent = FitTangent(from: from, node.turn, to: to, turn) else { return .none }
        let arrived = SIMD2(node.arrival.position.x, node.arrival.position.y)
        let angle = from.angle(from: arrived, to: tangent.exit, turn: node.turn)
        if from.isCorner, angle > .pi {
            return .none
        }
        let round = node.cost + angle * from.radius
        let known = nodes[Self.index(target, turn)]?.cost ?? .infinity
        let preferred = walk.graph.hasPreferredTriangles ? Float(0) : 1
        guard
            round + preferred * simd_distance(tangent.exit, tangent.entry) < known
        else { return .none }
        guard
            let exit = walk.arc(angle, round: from, node.turn, from: node.arrival),
            walk.hasGoodHeight(exit, at: from),
            let line = walk.line(from: exit, to: tangent.entry),
            sidesAreFree(from: exit, on: node.circle, to: tangent.entry, on: target),
            walk.hasGoodHeight(line.place, at: to),
            isArcWide(angle, round: from, of: node),
            let extra = extraCost(
                from: (node.circle, exit.position), to: (target, line.place.position)
            )
        else { return .refused }
        let cost = round + walk.cost(from: exit.position, line) + extra
        return cost < known ? .free(arrival: line.place, cost: cost, arc: angle) : .none
    }

    private func isArcWide(_ angle: Float, round circle: FitCircle, of node: FitNode) -> Bool {
        guard circle.radius > 0, angle > 0 else { return true }
        return [-walk.sideReach, walk.sideReach].allSatisfy {
            walk.arc(angle, round: circle, node.turn, from: node.arrival, offset: $0) != nil
        }
    }

    private func sidesAreFree(
        from start: FitPlace, on first: Int, to end: SIMD2<Float>, on second: Int
    ) -> Bool {
        let isStart = first == FitMap.start
        let isGoal = second == FitMap.goal
        var wall: FitCircle?
        if isStart, map.circles[second].kind == .wall {
            wall = map.circles[second]
        } else if isGoal, map.circles[first].kind == .wall {
            wall = map.circles[first]
        }
        return walk.sidesAreFree(
            from: start, to: end,
            pulled: (isStart && section.isFirst, isGoal && section.isLast), skipped: wall
        )
    }

    /// What the zones and spots on the line cost; nil when a hard one refuses it.
    private func extraCost(
        from start: (circle: Int, place: SIMD3<Float>), to end: (circle: Int, place: SIMD3<Float>)
    ) -> Float? {
        let ignoresHard = map.ignoresHard(from: start.circle, to: end.circle)
        let crossing = FitCrossing(
            start: start.place, end: end.place, startCircle: map.circles[start.circle],
            endCircle: map.circles[end.circle],
            isFirstToHard: start.circle == FitMap.start
                && map.circles[end.circle].kind == .hard
        )
        var extra: Float = 0
        for index in map.obstacles where index != start.circle && index != end.circle {
            let circle = map.circles[index]
            guard crossing.meets(circle) else { continue }
            guard circle.kind != .hard || ignoresHard else { return nil }
            extra += crossing.extraCost(of: circle)
        }
        return extra
    }

    private func bends(to last: Int) -> [FitBend] {
        var bends: [FitBend] = []
        var next = nodes[last]
        var angle: Float = 0
        while let node = next {
            bends.append(FitBend(
                circle: map.circles[node.circle], turn: node.turn, arrival: node.arrival,
                angle: angle
            ))
            angle = node.arc
            next = node.previous.flatMap { nodes[$0] }
        }
        return bends.reversed()
    }
}

nonisolated extension FitCircle {
    var isCorner: Bool {
        if case .corner = kind {
            return true
        }
        return false
    }
}
