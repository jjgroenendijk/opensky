// Islands: the bodies that contacts and joints connect rest together and wake together.
// See docs/skyrim/physics/rest.md#which-bodies-rest-together.

nonisolated extension DynamicBodySolver {
    /// Puts each island whose bodies are all still to rest, and wakes the sleepers of an island
    /// that has a body awake. `ties` are the pairs of bodies that touch or share a joint.
    static func updateRest(_ bodies: inout [DynamicBody], ties: [(Int, Int)], dt: Float) {
        guard bodies.contains(where: { !$0.isSleeping }) else { return }
        for index in bodies.indices where !bodies[index].isSleeping {
            let body = bodies[index]
            bodies[index].rest.advance(body, by: dt)
        }
        for island in islands(count: bodies.count, ties: ties) {
            guard island.contains(where: { !bodies[$0].isSleeping }) else { continue }
            if island.allSatisfy({ bodies[$0].rest.isStill && bodies[$0].definition.mayRest }) {
                for index in island {
                    bodies[index].putToRest()
                }
            } else {
                for index in island where bodies[index].isSleeping {
                    bodies[index].wake()
                }
            }
        }
    }

    /// The groups of connected indices, each in ascending order.
    private static func islands(count: Int, ties: [(Int, Int)]) -> [[Int]] {
        var parent = Array(0 ..< count)
        func root(of index: Int) -> Int {
            var index = index
            while parent[index] != index {
                parent[index] = parent[parent[index]]
                index = parent[index]
            }
            return index
        }
        for (first, second) in ties {
            let (one, other) = (root(of: first), root(of: second))
            parent[max(one, other)] = min(one, other)
        }
        var groups = [[Int]](repeating: [], count: count)
        for index in 0 ..< count {
            groups[root(of: index)].append(index)
        }
        return groups.filter { !$0.isEmpty }
    }
}

nonisolated extension DynamicBody {
    /// Stops the body where it is.
    public mutating func putToRest() {
        isSleeping = true
        linearVelocity = .zero
        angularVelocity = .zero
    }
}
