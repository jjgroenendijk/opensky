// The animation objects (`ANIO`) each actor holds, such as the headsman's axe. Only the
// events the actor's graph sends load, show, and remove them.
// See docs/skyrim/animation/animation-events.md#animation-objects.

import Foundation
import OpenSkyBehavior
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyRuntimeState
import OpenSkyWorldInterface

/// One object's model and bone on the skeleton of one project folder.
nonisolated public struct AnimationObjectKey: Hashable, Sendable {
    public let editorID: String
    public let project: String
}

@MainActor
final class AnimationObjectLedger {
    struct Held {
        let key: AnimationObjectKey
        let unloadEvent: String?
        var isShown = false
        /// An idle without a live graph loaded it, so it goes when that idle ends.
        var endsWithIdle: Bool
    }

    private let records: TypedRecordStore<AnimatedObject>
    private let loader: AssetLoader<AnimationObjectKey, IdleProp>
    private(set) var held: [ReferenceKey: [Held]] = [:]
    /// Actors with an object whose model file is still read.
    private var loading: Set<ReferenceKey> = []

    init(
        records: TypedRecordStore<AnimatedObject>,
        worker: any AssetLoadWorking<AnimationObjectKey, IdleProp>
    ) {
        self.records = records
        loader = AssetLoader(worker: worker)
    }

    /// Applies the events in order. True when the actor's objects changed.
    func hear(
        _ events: [String], on actor: ReferenceKey, project: String, endsWithIdle: Bool
    ) -> Bool {
        var objects = held[actor] ?? []
        var changed = false
        for event in events {
            switch AnimationObjectEvent.parse(event) {
            case let .load(editorID):
                changed = load(
                    editorID, into: &objects, project: project, endsWithIdle: endsWithIdle
                ) || changed
            case let .draw(editorID):
                let index = objects.firstIndex { Self.same($0.key.editorID, editorID) }
                guard let index, !objects[index].isShown else { continue }
                objects[index].isShown = true
                changed = true
            case nil:
                let count = objects.count
                objects.removeAll { $0.unloadEvent.map { Self.same($0, event) } ?? false }
                changed = objects.count != count || changed
            }
        }
        held[actor] = objects.isEmpty ? nil : objects
        return changed
    }

    /// A second load of an object the actor has is ignored. Returns true for a new one.
    private func load(
        _ editorID: String, into objects: inout [Held], project: String, endsWithIdle: Bool
    ) -> Bool {
        if let index = objects.firstIndex(where: { Self.same($0.key.editorID, editorID) }) {
            objects[index].endsWithIdle = objects[index].endsWithIdle && endsWithIdle
            return false
        }
        guard let record = records.record(editorID: editorID)?.record else { return false }
        objects.append(Held(
            key: AnimationObjectKey(editorID: editorID.lowercased(), project: project),
            unloadEvent: record.unloadEvent, endsWithIdle: endsWithIdle
        ))
        return true
    }

    /// The objects to draw, without those whose model file is still read or is missing.
    func props(of actor: ReferenceKey) -> [ActorPropAttachment] {
        var waits = false
        let props = (held[actor] ?? []).compactMap { object -> ActorPropAttachment? in
            switch loader.state(of: object.key) {
            case let .ready(prop): return prop.attachment(isShown: object.isShown)
            case .failed: return nil
            case .loading:
                waits = true
                return nil
            }
        }
        if waits {
            loading.insert(actor)
        } else {
            loading.remove(actor)
        }
        return props
    }

    /// Takes finished reads in and returns the actors that waited for one.
    func drain() -> [ReferenceKey] {
        loader.drain()
        return loading.sorted()
    }

    /// The idle that played without a graph ended. True when it had objects.
    func endIdle(of actor: ReferenceKey) -> Bool {
        guard let objects = held[actor] else { return false }
        let kept = objects.filter { !$0.endsWithIdle }
        held[actor] = kept.isEmpty ? nil : kept
        return kept.count != objects.count
    }

    /// The actor's 3D is gone, and its objects with it.
    func release(_ actor: ReferenceKey) {
        held[actor] = nil
        loading.remove(actor)
    }

    private static func same(_ left: String, _ right: String) -> Bool {
        left.caseInsensitiveCompare(right) == .orderedSame
    }
}

nonisolated extension IdleProp {
    func attachment(isShown: Bool = true) -> ActorPropAttachment? {
        guard case let .attached(_, modelPath, bone) = self else { return nil }
        return ActorPropAttachment(modelPath: modelPath, bone: bone, isShown: isShown)
    }
}
