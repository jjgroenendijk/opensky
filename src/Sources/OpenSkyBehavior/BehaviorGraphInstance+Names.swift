// Name lookups across a character's graph files. Havok links the event and variable names
// of the root and every referenced file into one table per character
// (docs/skyrim/animation/behavior-clips.md).

import OpenSkyFormatsAnimation

/// The lowercased names that the files below one graph declare.
nonisolated struct BehaviorReferencedNames {
    var events: Set<String> = []
    var variables: Set<String> = []
}

/// What joins a referenced graph to the graphs above it.
nonisolated struct BehaviorReferenceLinks {
    /// Reference keys of the graph and everything above it, so a modded graph that references
    /// its own ancestor is refused by name.
    var ancestry: Set<String> = []
    weak var parent: BehaviorGraphInstance?
    /// On the root: the values of the variables only referenced files declare, by lowercased
    /// name, once something set them.
    var undeclared: [String: BehaviorVariableValue] = [:]
}

nonisolated extension BehaviorGraphInstance {
    var referenceAncestry: Set<String> {
        links.ancestry
    }

    /// A name only a referenced graph declares, such as `bIsSynced` in `1hm_behavior.hkx`,
    /// is read from the first running graph that declares it.
    public func variable(named name: String) -> BehaviorVariableValue? {
        if let value = variables.value(of: name) ?? links.undeclared[name.lowercased()] {
            return value
        }
        return referencedGraphs.values.lazy
            .compactMap { child in child.flatMap { $0.isActive ? $0.variable(named: name) : nil } }
            .first
    }

    /// Sets a graph variable by name. False when neither this graph nor one it references
    /// declares it, so a caller learns an input has no home.
    @discardableResult
    public func setVariable(_ value: BehaviorVariableValue, named name: String) -> Bool {
        if clipSets?.takes(value, named: name, in: self) == true || variables.setValue(
            value, of: name
        ) {
            return true
        }
        guard projectNames().variables.contains(name.lowercased()) else { return false }
        links.undeclared[name.lowercased()] = value
        return true
    }

    /// Puts every variable back to `store`, such as a copy taken before the first update.
    /// `deactivate()` keeps the variables, as Havok does.
    public func restoreVariables(_ store: BehaviorVariableStore) {
        variables = store
        links.undeclared = [:]
    }

    /// The character's value of a variable, which this graph need not declare. Nil while no
    /// graph above the one that declares it has a value.
    func characterValue(of name: String) -> BehaviorVariableValue? {
        if let value = variables.value(of: name) {
            return value
        }
        guard let parent = links.parent else { return links.undeclared[name.lowercased()] }
        return parent.characterValue(of: name)
    }

    /// Takes a value that a graph below wrote, for the nearest graph that declares the name.
    func takeWritten(_ value: BehaviorVariableValue, named name: String) {
        if let index = variables.index(of: name) {
            writeVariable(value, at: index)
        } else if let parent = links.parent {
            parent.takeWritten(value, named: name)
        } else {
            links.undeclared[name.lowercased()] = value
        }
    }

    /// Raises an event of a graph below on this one, which need not declare it: the name
    /// travels on to the graphs that do, and to the listeners.
    func raiseFromBelow(_ name: String, payload: String?) {
        if !events.raise(named: name, payload: payload) {
            events.raise(undeclared: name, payload: payload)
        }
    }

    /// Raises an event by name, visible to the *next* update. A name only a referenced graph
    /// declares, such as a kill move in `1hm_behavior.hkx`, is passed down to it by name.
    @discardableResult
    public func raiseEvent(named name: String, payload: String? = nil) -> Bool {
        if clipSets?.takes(event: name, payload: payload, in: self) == true {
            return declaresEvent(named: name)
        }
        nodeMemory.raisedInUpdate[name] = tally.updatesRun
        forgetHandled(name)
        if events.raise(named: name, payload: payload) {
            return true
        }
        guard referencedGraphDeclares(name) else { return false }
        events.raise(undeclared: name, payload: payload)
        return true
    }

    /// Whether a transition of this graph or a running referenced graph started on the
    /// event since `raiseEvent` last raised it. Nil until the graph has updated since then.
    public func handledEvent(named name: String) -> Bool? {
        guard
            clipSets?.holdsBack(event: name) != true,
            let raised = nodeMemory.raisedInUpdate[name], tally.updatesRun > raised
        else {
            return nil
        }
        return handles(name)
    }

    private func handles(_ name: String) -> Bool {
        if let id = events.index(of: name), nodeMemory.handledEventIDs.contains(id) {
            return true
        }
        if nodeMemory.handledUndeclaredEvents.contains(name.lowercased()) {
            return true
        }
        return referencedGraphs.values
            .contains { $0?.isActive == true && $0?.handles(name) == true }
    }

    private func forgetHandled(_ name: String) {
        if let id = events.index(of: name) {
            nodeMemory.handledEventIDs.remove(id)
        }
        nodeMemory.handledUndeclaredEvents.remove(name.lowercased())
        for child in referencedGraphs.values {
            child?.forgetHandled(name)
        }
    }

    func noteHandled(eventID id: Int) {
        nodeMemory.handledEventIDs.insert(id)
    }

    func noteHandled(name: String) {
        if let id = events.index(of: name) {
            noteHandled(eventID: id)
        } else {
            nodeMemory.handledUndeclaredEvents.insert(name.lowercased())
        }
    }

    /// Whether the root or a referenced graph declares the event `raiseEvent` would raise.
    public func declaresEvent(named name: String) -> Bool {
        events.index(of: name) != nil || referencedGraphDeclares(name)
    }

    /// A referenced file counts whether its graph has run yet or not: the game joins the
    /// names of every file of the project when the project loads.
    func referencedGraphDeclares(_ name: String) -> Bool {
        projectNames().events.contains(name.lowercased())
    }

    /// The names of every file this one references, at any depth. The first call builds each
    /// referenced graph; graphs over one shared file share the answer.
    func projectNames() -> BehaviorReferencedNames {
        if let known = fileCaches?.referencedNames ?? referencedNames {
            return known
        }
        var names = BehaviorReferencedNames()
        let children = ChildGraphs(graph: self)
        for file in referencedFileNames() {
            guard let child = children.referencedGraph(named: file, talliesMiss: false) else {
                continue
            }
            let below = child.projectNames()
            names.events.formUnion(child.events.names.compactMap { $0?.lowercased() })
            names.events.formUnion(below.events)
            names.variables.formUnion(child.variables.names.compactMap { $0?.lowercased() })
            names.variables.formUnion(below.variables)
        }
        // Without a reference source the answer is not final, so it is not kept.
        guard references != nil else { return names }
        referencedNames = names
        fileCaches?.referencedNames = names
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
