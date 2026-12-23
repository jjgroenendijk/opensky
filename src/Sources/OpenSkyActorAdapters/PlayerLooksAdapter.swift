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
    var audio: any AudioPort { get }
    var combat: any CombatPort { get }
    var dragonFlight: any DragonFlightPort { get }
    var effectsWorld: any EffectsWorldPort { get }
    var packages: any PackagePort { get }
    var renderer: (any RendererPort)? { get }
    var scenes: any ScenePort { get }
    var scripts: any ScriptPort { get }
    var storyManager: any StoryManagerPort { get }
    var streamer: any CellStreamerPort { get }
    var vehicles: any VehiclePort { get }
}

/// Part of `PlayerWorldAdapter`, over its own narrow host.
public struct PlayerLooksAdapter {
    let game: any PlayerLooksHost
    let face: PlayerFaceAdapter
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
            var look = lookFacts(of: key)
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

    func lookFacts(of key: ReferenceKey) -> HeadLookFacts {
        let scripted = game.scripts.bridge?.scriptedState(of: key)
        let package = game.packages.packageLook(of: key)
        var look = HeadLookFacts(
            isOff: scripted?.flag(ScriptedStateName.headTracking) == false,
            saysLine: game.audio.isSpeaking(key),
            bodyTarget: scripted?.form(ScriptedStateName.bodyLookAt)
        )
        look.targets[.exact] = package.exact
        look.targets[.script] = scripted?.form(ScriptedStateName.lookAt)
        look.targets[.actor] = talkPartner(of: key) ?? package.actor
            ?? game.combat.loop?.commanders[key]
        let isHeld = scripted?.flag(ScriptedStateName.restrained) == true
            || game.vehicles.core.mounts[key] != nil || game.dragonFlight.isFlying(key)
        if !isHeld, game.actorWorld.isInCombat(key) {
            look.targets[.combat] = game.combat.loop?.combatTarget(of: key)
        }
        return look
    }

    /// Whom the actor stands and talks with in a random conversation.
    private func talkPartner(of key: ReferenceKey) -> ReferenceKey? {
        guard
            let talk = game.storyManager.social.state.conversation(of: key),
            talk.phase == .talking
        else { return nil }
        return talk.speaker == key ? talk.partner : talk.speaker
    }

    func dropLook(_ name: String, of key: ReferenceKey) {
        game.scripts.bridge?.updateScriptedState(of: key) { $0.setForm(name, nil) }
    }
}
