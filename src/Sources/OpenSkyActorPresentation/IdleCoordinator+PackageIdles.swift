// A package's own idle list (`IDLA`): an actor that stands still in its package plays
// from it, as at a marker. A scene's package action plays its idles this way.

import OpenSkyFormatsESM
import OpenSkyGameData

extension IdleCoordinator {
    /// Gives still actors their package's idle list and plays from it.
    struct PackageIdles {
        unowned let owner: IdleCoordinator

        /// Gives each still actor without a marker its package's list, and takes the list
        /// away when the actor walks or changes package. A playing idle finishes first.
        func update(actors: [ReferenceKey: IdleActorPresence]) {
            for (key, session) in owner.sessions
                where actors[key] == nil && session.packageList != nil
            {
                owner.sessions[key] = session.marker == nil ? nil : session
            }
            for key in actors.keys.sorted() {
                guard let actor = actors[key] else { continue }
                let list = actor.isStill && !actor.isDead && owner.furnitureUses[key] == nil
                    ? actor.packageIdles.flatMap { $0.idles.isEmpty ? nil : $0 } : nil
                var session = owner.sessions[key] ?? IdleCoordinator.Session()
                guard session.marker == nil, session.packageList != list?.package else { continue }
                session.packageList = list?.package
                session.nextEntry = 0
                session.played = []
                session.reselectAt = 0
                let isEmpty = list == nil && session.playing == nil && session.waiting == nil
                owner.sessions[key] = isEmpty ? nil : session
            }
        }

        func select(for actor: IdleActorPresence, now: Float) {
            guard
                let store = owner.store, let list = actor.packageIdles,
                var session = owner.sessions[actor.key]
            else {
                return
            }
            let selection = owner.selector(for: actor.key).select(
                entries: list.idles.compactMap { store.idles.record($0) },
                order: (list.order, session.nextEntry),
                played: list.isDoOnce ? session.played : [],
                random: owner.random
            )
            if let entry = selection.chosenEntry {
                session.nextEntry = entry + 1
            }
            if let chosen = selection.chosen {
                session.played.insert(chosen.id)
            }
            // Nothing passed: look again after the timer, not every frame.
            session.reselectAt = IdleCore.nextSelection(
                after: now,
                playSeconds: 0,
                timer: list.timer
            )
            owner.sessions[actor.key] = session
            guard selection.chosen != nil else { return }
            owner.play(selection, on: actor.key, source: "package", timer: list.timer, now: now)
        }
    }
}
