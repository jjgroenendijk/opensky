// The clips of an idle sequence, such as a dragon's grab
// (docs/skyrim/world/dragon-grab.md#the-clips).

public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyWorldInterface

extension IdleCoordinator {
    /// The children of the sequence that the tree of `action` picks, in their order, whether or
    /// not each one's conditions pass. Empty when it picks no sequence. A travel is nil while
    /// its clip loads.
    public func sequenceClips(
        _ action: String, for actor: ReferenceKey, target: ReferenceKey?,
        variables: [String: Float]
    ) -> [IdleSequenceClip] {
        guard
            let store,
            let chosen = selector(for: actor, target: target)
                .select(roots: store.roots(underAction: action)).chosen,
            let sequence = [chosen, store.forest.parent(of: chosen.id).flatMap(store.idles.record)]
                .compactMap(\.self).first(where: { $0.record.properties?.isSequence == true })
        else { return [] }
        return store.forest.children(of: sequence.id).compactMap(store.idles.record)
            .compactMap { idle in
                guard let event = idle.record.animationEvent else { return nil }
                let key = planKey(
                    store.withTreeFile(idle), for: actor, variant: planVariant(for: actor),
                    variables: variables
                )
                let plan = plans?.plan(for: key).plan
                return IdleSequenceClip(
                    idle: idle.id, event: event,
                    travel: plan?.blendedTravel ?? plan?.rootMotion.map(IdleClipTravel.init)
                )
            }
    }

    /// Whether the idle's own conditions pass now.
    public func idlePasses(
        _ idle: ResolvedFormID, for actor: ReferenceKey, target: ReferenceKey?
    ) -> Bool {
        guard let record = store?.idles.record(idle)?.record else { return false }
        return selector(for: actor, target: target).check(record) == nil
    }
}
