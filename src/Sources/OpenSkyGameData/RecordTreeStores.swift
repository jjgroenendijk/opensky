// The record families stored as parent and previous-sibling trees: idles,
// camera paths, and story-manager nodes. Each store builds its tree once.
// See docs/skyrim/formats/idle.md, camera-records.md, and story-manager.md.

import Foundation
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM

/// One entry of the food list and the type of its record, nil for a missing record.
nonisolated public struct IdleFood: Equatable, Sendable {
    public static let edibleTypes: Set<FourCC> = ["ALCH", "INGR"]

    public let key: ReferenceKey
    public let recordType: FourCC?

    public init(key: ReferenceKey, recordType: FourCC?) {
        self.key = key
        self.recordType = recordType
    }
}

nonisolated public struct IdleStore: Sendable {
    public static let types = IdleFood.edibleTypes
        .union(["IDLE", "IDLM", "ANIO", "AACT", "DOBJ", "FLST"])

    public let idles: TypedRecordStore<IdleAnimation>
    public let markers: TypedRecordStore<IdleMarker>
    public let animatedObjects: TypedRecordStore<AnimatedObject>
    /// The related-idle forest from each IDLE ANAM pair. AACT actions are nodes too,
    /// because the top idles of a tree name an action as their parent.
    public let forest: RecordForest<ResolvedFormID>
    public let actions: Set<ResolvedFormID>
    /// AACT actions by lowercased editor ID, such as `actionactivate`.
    public let actionsByEditorID: [String: ResolvedFormID]
    /// `EPDF`: what an eating actor picks from (docs/skyrim/ai/sandbox.md).
    public let foods: [IdleFood]
    private let index: RecordIndex
    private let formLists: FormListStore

    public init(index: RecordIndex) {
        idles = TypedRecordStore(
            index: index, types: ["IDLE"],
            decode: { try IdleAnimation(record: $0.record) }, editorID: \.editorID
        )
        markers = TypedRecordStore(
            index: index, types: ["IDLM"],
            decode: { try IdleMarker(record: $0.record) }, editorID: \.editorID
        )
        animatedObjects = TypedRecordStore(
            index: index, types: ["ANIO"],
            decode: { try AnimatedObject(record: $0.record) }, editorID: \.editorID
        )
        let actionIDs = index.orderedRecordIDs(of: ["AACT"])
        actions = Set(actionIDs)
        actionsByEditorID = Dictionary(
            actionIDs.compactMap { id in
                guard case let .record(indexed) = index.lookup(id) else { return nil }
                return ESMWalk.editorID(of: indexed.record).map { ($0.lowercased(), id) }
            },
            uniquingKeysWith: { first, _ in first }
        )
        let actionLinks = actionIDs.map {
            RecordForest<ResolvedFormID>.Link(id: $0, parent: nil, previousSibling: nil)
        }
        let idleLinks = RecordForest.links(
            records: idles.records, index: index,
            parent: \.parent, previousSibling: \.previousSibling
        )
        forest = RecordForest(actionLinks + idleLinks)
        self.index = index
        let formLists = FormListStore(index: index)
        self.formLists = formLists
        foods = DefaultObjectStore(index: index).object(tag: "EPDF")
            .map { Self.foods(of: $0, lists: formLists, in: index) } ?? []
    }

    /// The entries of a form list, or the form itself when it is no list.
    public func foods(of form: ResolvedFormID) -> [IdleFood] {
        Self.foods(of: form, lists: formLists, in: index)
    }

    private static func foods(
        of form: ResolvedFormID, lists: FormListStore, in index: RecordIndex
    ) -> [IdleFood] {
        let list = lists.flattened(form)?.entries ?? [form]
        return list.compactMap(\.self).map { id in
            var type: FourCC?
            if case let .record(indexed) = index.lookup(id) {
                type = indexed.record.type
            }
            return IdleFood(key: ReferenceKey(resolved: id), recordType: type)
        }
    }

    public init(plugins: [(name: String, file: ESMFile)]) {
        self.init(index: RecordIndex(plugins: plugins, recordTypes: Self.types))
    }

    /// The top idles of each tree: a root idle, or a child of an action.
    var rootIdles: [ResolvedFormID] {
        forest.roots.flatMap { actions.contains($0) ? forest.children(of: $0) : [$0] }
    }

    /// An idle with no behavior file plays on its nearest ancestor's: the chopping
    /// block's `IdleExecutioneeIdle` has none, and its ancestor `Chair` names `0_Master.hkx`.
    public func inheritingBehaviorFile(
        _ idle: ResolvedRecord<IdleAnimation>
    ) -> ResolvedRecord<IdleAnimation> {
        guard idle.record.fileName?.isEmpty ?? true else { return idle }
        var visited: Set<ResolvedFormID> = [idle.id]
        var next = forest.parent(of: idle.id)
        while let id = next, visited.insert(id).inserted {
            if let file = idles.record(id)?.record.fileName, !file.isEmpty {
                var record = idle.record
                record.fileName = file
                return ResolvedRecord(id: idle.id, record: record, sourcePlugin: idle.sourcePlugin)
            }
            next = forest.parent(of: id)
        }
        return idle
    }

    /// The top idles under one AACT action, in sibling order.
    public func roots(underAction action: ResolvedFormID) -> [ResolvedRecord<IdleAnimation>] {
        forest.children(of: action).compactMap { idles.record($0) }
    }

    /// The top idles under the action with this editor ID, such as `ActionActivate`.
    public func roots(underAction editorID: String) -> [ResolvedRecord<IdleAnimation>] {
        actionsByEditorID[editorID.lowercased()].map { roots(underAction: $0) } ?? []
    }

    /// Root idles whose DATA names this animation group section, in sibling order.
    func roots(inAnimationGroup section: UInt8) -> [ResolvedRecord<IdleAnimation>] {
        rootIdles.compactMap { idles.record($0) }
            .filter { $0.record.properties?.animationGroupSection == section }
    }

    /// The IDLA idles of a marker, in file order. A dangling entry is left out.
    public func idles(of marker: ResolvedRecord<IdleMarker>) -> [ResolvedRecord<IdleAnimation>] {
        marker.record.idles.compactMap { idles.resolve($0, fromPlugin: marker.sourcePlugin) }
    }
}

nonisolated public struct CameraPathStore: Sendable {
    public static let types: Set<FourCC> = ["CAMS", "CPTH"]

    public let shots: TypedRecordStore<CameraShot>
    public let paths: TypedRecordStore<CameraPath>
    /// The path tree from each CPTH ANAM pair.
    public let forest: RecordForest<ResolvedFormID>
    /// SNAM shots that resolve to no CAMS.
    public let danglingShotCount: Int

    public init(index: RecordIndex) {
        shots = TypedRecordStore(
            index: index, types: ["CAMS"],
            decode: { try CameraShot(record: $0.record) }, editorID: \.editorID
        )
        paths = TypedRecordStore(
            index: index, types: ["CPTH"],
            decode: { try CameraPath(record: $0.record) }, editorID: \.editorID
        )
        forest = RecordForest(
            records: paths.records, index: index,
            parent: \.parent, previousSibling: \.previousSibling
        )
        let paths = paths
        danglingShotCount = paths.records
            .flatMap { path in path.record.shots.compactMap { paths.link($0, from: path) } }
            .count(where: \.isDangling)
    }

    init(plugins: [(name: String, file: ESMFile)]) {
        self.init(index: RecordIndex(plugins: plugins, recordTypes: Self.types))
    }

    public func shots(of path: ResolvedRecord<CameraPath>) -> [ResolvedRecord<CameraShot>] {
        path.record.shots.compactMap { shots.resolve($0, fromPlugin: path.sourcePlugin) }
    }
}

nonisolated public struct StoryManagerStore: Sendable {
    public static let types: Set<FourCC> = ["SMBN", "SMQN", "SMEN"]

    public let nodes: TypedRecordStore<StoryManagerNode>
    public let forest: RecordForest<ResolvedFormID>
    private let rootsByEvent: [FourCC: [ResolvedFormID]]
    private let nodesByQuest: [ResolvedFormID: [ResolvedFormID]]

    public init(index: RecordIndex) {
        nodes = TypedRecordStore(
            index: index, types: Self.types,
            decode: { try StoryManagerNode(record: $0.record) }, editorID: \.editorID
        )
        forest = RecordForest(
            records: nodes.records, index: index,
            parent: \.parent, previousSibling: \.previousSibling
        )
        // Vanilla hangs every SMEN under one branch node named Root, so event
        // nodes are found by a walk in sibling order, not among the roots.
        var rootsByEvent: [FourCC: [ResolvedFormID]] = [:]
        var pending = Array(forest.roots.reversed())
        var visited: Set<ResolvedFormID> = []
        while let id = pending.popLast() {
            guard visited.insert(id).inserted else { continue }
            if let event = nodes.record(id)?.record.event {
                rootsByEvent[event, default: []].append(id)
            }
            pending += forest.children(of: id).reversed()
        }
        var nodesByQuest: [ResolvedFormID: [ResolvedFormID]] = [:]
        for node in nodes.records {
            for entry in node.record.quests {
                guard let quest = index.resolvedID(entry.quest, fromPlugin: node.sourcePlugin)
                else { continue }
                nodesByQuest[quest, default: []].append(node.id)
            }
        }
        self.rootsByEvent = rootsByEvent
        self.nodesByQuest = nodesByQuest
    }

    public init(plugins: [(name: String, file: ESMFile)]) {
        self.init(index: RecordIndex(plugins: plugins, recordTypes: Self.types))
    }

    /// The event nodes for one event code, such as `KILL`, in tree order.
    public func roots(forEvent event: FourCC) -> [ResolvedRecord<StoryManagerNode>] {
        (rootsByEvent[event] ?? []).compactMap { nodes.record($0) }
    }

    /// Event codes with at least one event node, in text order.
    var events: [FourCC] {
        rootsByEvent.keys.sorted { $0.description < $1.description }
    }

    /// The quest nodes that can start `quest`.
    func nodes(startingQuest quest: ResolvedFormID) -> [ResolvedRecord<StoryManagerNode>] {
        (nodesByQuest[quest] ?? []).compactMap { nodes.record($0) }
    }

    /// The event the node hangs under, or nil when no node on its path is an event node.
    func event(of node: ResolvedFormID) -> FourCC? {
        forest.path(to: node).lazy.compactMap { nodes.record($0)?.record.event }.first
    }
}
