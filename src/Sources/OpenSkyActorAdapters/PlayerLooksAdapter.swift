// What the look of each actor reads from the session
// (docs/skyrim/animation/head-tracking.md).

import Foundation
import OpenSkyActorPresentation
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyQuestsInterface
public import OpenSkyRendering
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `PlayerLooksAdapter` reads from the session.
@MainActor
public protocol PlayerLooksHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var effectsWorld: any EffectsWorldPort { get }
    var renderer: (any RendererPort)? { get }
    var scenes: any ScenePort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
}

/// Part of `PlayerWorldAdapter`, over its own narrow host.
public struct PlayerLooksAdapter {
    let game: any PlayerLooksHost
    let face: PlayerFaceAdapter
    let facts: HeadLookFactsAdapter
}

extension PlayerLooksAdapter {
    /// The third switch of `Game.SetInChargen`.
    static let charGenFlag = "chargenMessage"

    var headTrackingSubjects: [HeadTrackingSubject] {
        guard let renderer = game.renderer else { return [] }
        let inScenes = game.scenes.actorsInScenes()
        let isInCharGen = game.scripts.bridge?.scriptedState(of: .player)
            .flag(Self.charGenFlag) == true
        return game.actorWorld.combatActors().compactMap { actor in
            let key = actor.key
            guard
                !actor.isDead, let eye = face.headPosition(of: key),
                let formID = game.streamer.referenceEntry(key: key)?.placedActor?.formID,
                renderer.scene.actorPlayback(for: formID) != nil
            else { return nil }
            var look = facts.lookFacts(of: key)
            look.isInScene = inScenes.contains(key)
            look.isInCharGen = isInCharGen
            let half = game.streamer.npcBodyHalfExtents?(key)?.y ?? 0
            return HeadTrackingSubject(
                key: key, feet: actor.feet, eye: eye,
                usesGraph: game.effectsWorld.race(of: key)?.flags
                    .contains(.usesGraphHeadTracking) == true,
                bodyLength: (half + half) * max(actor.scale, 0), look: look
            )
        }
    }

    func dropLook(_ name: String, of key: ReferenceKey) {
        game.scripts.bridge?.updateScriptedState(of: key) { $0.setForm(name, nil) }
    }
}
