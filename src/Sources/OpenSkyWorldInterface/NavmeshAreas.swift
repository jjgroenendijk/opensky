// Which navmeshes a route can join at all: every link and load door joins two of them. It
// spares the route search a goal that nothing leads to.

import OpenSkyFormatsESM

nonisolated struct NavmeshAreas {
    private let order: [FormID]
    private let index: [FormID: Int]
    private var parents: [Int]

    init(
        nodes: [FormID: NavmeshRouteNode], doors: [FormID: NavmeshRouteDoor],
        holders: [FormID: FormID], pathing: NavmeshPreferredPathing
    ) {
        order = nodes.keys.sorted { $0.rawValue < $1.rawValue }
        index = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
        parents = Array(order.indices)
        for (navmesh, node) in nodes {
            for next in node.edgeLinks + node.preferredEdgeLinks {
                join(navmesh, next)
            }
            for door in node.doors {
                if let far = doors[door].flatMap({ holders[$0.destination] }) {
                    join(navmesh, far)
                }
            }
        }
        for path in pathing.paths {
            for (one, two) in zip(path, path.dropFirst()) {
                join(one, two)
            }
        }
    }

    func numbers() -> [FormID: Int] {
        index.mapValues(root(of:))
    }

    private mutating func join(_ one: FormID, _ two: FormID) {
        guard let first = index[one], let second = index[two] else { return }
        let roots = (root(of: first), root(of: second))
        parents[max(roots.0, roots.1)] = min(roots.0, roots.1)
        parents[first] = min(roots.0, roots.1)
        parents[second] = min(roots.0, roots.1)
    }

    private func root(of place: Int) -> Int {
        var current = place
        while parents[current] != current {
            current = parents[current]
        }
        return current
    }
}
