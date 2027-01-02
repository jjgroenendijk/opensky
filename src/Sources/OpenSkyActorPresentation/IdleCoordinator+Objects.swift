// The animation objects of the actors that play idles.
// See docs/skyrim/animation/animation-events.md#animation-objects.

import OpenSkyFormatsAnimation
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface

extension IdleCoordinator {
    /// The events an actor's own graph sent, a payload after a dot, in order.
    public func hearObjectEvents(_ events: [String], from actor: ReferenceKey) {
        applyObjectEvents(events, on: actor, endsWithIdle: false)
    }

    /// The player has no playback. Its body draws its objects.
    private func canHoldObjects(_ actor: ReferenceKey) -> Bool {
        actor == .player || actorPlayback(actor) != nil
    }

    func applyObjectEvents(_ events: [String], on actor: ReferenceKey, endsWithIdle: Bool) {
        guard
            !events.isEmpty, let objects, canHoldObjects(actor),
            let project = graphProject(of: actor),
            objects.hear(
                eventChanges(for: actor).engineEvents(events), on: actor, project: project,
                endsWithIdle: endsWithIdle
            )
        else { return }
        world?.setProps(objects.props(of: actor), on: actor)
    }

    /// Drops what an idle without a graph showed.
    func endObjects(of actor: ReferenceKey) {
        guard let objects, objects.endIdle(of: actor) else { return }
        world?.setProps(objects.props(of: actor), on: actor)
    }

    /// Shows objects whose model file arrived, and forgets those of an actor without 3D.
    func refreshObjects() {
        guard let objects else { return }
        for actor in objects.drain() {
            world?.setProps(objects.props(of: actor), on: actor)
        }
        for actor in objects.held.keys where !canHoldObjects(actor) {
            objects.release(actor)
        }
    }
}

extension IdleSessionData {
    func animationObjects() -> AnimationObjectLedger {
        let load = IdlePlaybackResolver.objectLoad(
            files: files, animatedObjects: store.animatedObjects
        )
        return AnimationObjectLedger(
            records: store.animatedObjects,
            worker: objectWorker ?? SerialAssetLoadWorker(load: load)
        )
    }
}
