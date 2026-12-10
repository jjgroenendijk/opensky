// Name lookups across a character's graph files. Havok links the event and variable names
// of the root and every referenced file into one table per character
// (docs/engine/behavior-clips.md).

import OpenSkyFormatsAnimation

nonisolated extension BehaviorGraphInstance {
    /// A name only a referenced graph declares, such as `bIsSynced` in `1hm_behavior.hkx`,
    /// is read from the first running graph that declares it.
    public func variable(named name: String) -> BehaviorVariableValue? {
        if let value = variables.value(of: name) {
            return value
        }
        return referencedGraphs.values.lazy
            .compactMap { child in child.flatMap { $0.isActive ? $0.variable(named: name) : nil } }
            .first
    }

    /// Raises an event by name, visible to the *next* update. A name only a referenced graph
    /// declares, such as a kill move in `1hm_behavior.hkx`, is passed down to it by name.
    @discardableResult
    public func raiseEvent(named name: String, payload: String? = nil) -> Bool {
        if events.raise(named: name, payload: payload) {
            return true
        }
        guard referencedGraphDeclares(name) else { return false }
        events.raise(undeclared: name, payload: payload)
        return true
    }

    /// Whether the root or a referenced graph declares the event `raiseEvent` would raise.
    public func declaresEvent(named name: String) -> Bool {
        events.index(of: name) != nil || referencedGraphDeclares(name)
    }

    /// Whether any file of this graph's project declares the event: this graph, a graph
    /// it references, or a graph above it. The game matches clip annotations against
    /// one table per project (docs/engine/animation-events.md#sources).
    func projectDeclares(_ name: String) -> Bool {
        declaresEvent(named: name) || declaresAbove?(name) == true
    }

    /// A referenced file counts whether its graph has run yet or not: the game joins the
    /// names of every file of the project when the project loads.
    func referencedGraphDeclares(_ name: String) -> Bool {
        projectEventNames().contains(name.lowercased())
    }

    /// The lowercased event names of every file this one references, at any depth. The
    /// first call builds each referenced graph; graphs over one shared file share the answer.
    func projectEventNames() -> Set<String> {
        if let known = fileCaches?.referencedEventNames ?? referencedEventNames {
            return known
        }
        var names: Set<String> = []
        let children = ChildGraphs(graph: self)
        for file in referencedFileNames() {
            guard let child = children.referencedGraph(named: file, talliesMiss: false) else {
                continue
            }
            names.formUnion(child.events.names.compactMap { $0?.lowercased() })
            names.formUnion(child.projectEventNames())
        }
        // Without a reference source the answer is not final, so it is not kept.
        guard references != nil else { return names }
        referencedEventNames = names
        fileCaches?.referencedEventNames = names
        return names
    }

    /// The file name of each behaviour reference reachable from the root, in walk order.
    private func referencedFileNames() -> [String] {
        var names: [String] = []
        var visited: Set<HKXPointerTarget> = []
        var stack = root.map { [$0] } ?? []
        while let target = stack.popLast() {
            guard visited.insert(target).inserted, let object = source.object(at: target) else {
                continue
            }
            if let name = (object as? HKBBehaviorReferenceGenerator)?.behaviorName {
                names.append(name)
            }
            stack += object.references.map(\.target)
        }
        return names
    }
}
