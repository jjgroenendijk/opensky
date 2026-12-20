// The nodes of a target that feed a particle array.
// Rules: docs/skyrim/formats/art-objects.md#particle-arrays.

public import OpenSkyFormatsMesh
public import simd

/// A posed skeleton in world space: each node's name, parent index, and position.
nonisolated public struct ParticleArrayNodes: Equatable, Sendable {
    public let names: [String]
    /// -1 for a root.
    public let parents: [Int]
    public let positions: [SIMD3<Float>]

    public init(names: [String], parents: [Int], positions: [SIMD3<Float>]) {
        self.names = names
        self.parents = parents
        self.positions = positions
    }

    /// `matrices` in rig space, by bone index; `toWorld` the rig's placement.
    public init(names: [String], parents: [Int], matrices: [float4x4], toWorld: float4x4) {
        let count = min(names.count, parents.count, matrices.count)
        self.init(
            names: Array(names.prefix(count)),
            parents: parents.prefix(count).map { $0 < count ? $0 : -1 },
            positions: matrices.prefix(count).map { matrix in
                let point = toWorld * matrix.columns.3
                return SIMD3(point.x, point.y, point.z)
            }
        )
    }

    public func index(of name: String) -> Int? {
        let folded = name.lowercased()
        return names.firstIndex { $0.lowercased() == folded }
    }
}

/// Walks a target's nodes from a start node down. Each node becomes a source line from
/// its parent; an excluded node is no source, but its children are still walked.
nonisolated public struct ParticleArrayWalk: Sendable {
    /// Lowercased names that give no source.
    let skipped: Set<String>

    /// `excluded` is the exclude list; `emitterObjects` are the arrays' own emitter objects.
    public init(excluded: [String], emitterObjects: [String] = []) {
        skipped = Set((excluded + emitterObjects).map { $0.lowercased() })
    }

    /// The source lines under `start`, the start node included; nil `start` walks every
    /// root. A node with no parent gives a line of zero length at its own position.
    public func segments(of nodes: ParticleArrayNodes, from start: Int?) -> [ParticleArraySegment] {
        var children = [[Int]](repeating: [], count: nodes.names.count)
        var roots: [Int] = []
        for (index, parent) in nodes.parents.enumerated() {
            if parent >= 0, parent != index {
                children[parent].append(index)
            } else {
                roots.append(index)
            }
        }
        var stack = start.map { [$0] } ?? roots.reversed()
        var visited = Set<Int>()
        var segments: [ParticleArraySegment] = []
        while let index = stack.popLast() {
            guard index >= 0, index < nodes.names.count, visited.insert(index).inserted
            else { continue }
            stack.append(contentsOf: children[index].reversed())
            guard !skipped.contains(nodes.names[index].lowercased()) else { continue }
            let parent = nodes.parents[index]
            let source = nodes.positions[index]
            segments.append(ParticleArraySegment(
                parent: parent >= 0 ? nodes.positions[parent] : source, source: source
            ))
        }
        return segments
    }
}
