// How the body of an actor follows its look (docs/skyrim/animation/body-turn.md).

import Foundation
import OpenSkyActorPresentation
import OpenSkyAIPackages
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyMagicInterface
import OpenSkyPerceptionInterface
import OpenSkyPhysics
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `PlayerBodyTurnAdapter` reads from the session.
@MainActor
public protocol PlayerBodyTurnHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var dialogueMenu: any DialogueMenuPort { get }
    var dragonFlight: any DragonFlightPort { get }
    var effectsWorld: any EffectsWorldPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var idles: any IdlePort { get }
    var magic: any MagicPort { get }
    var packages: any PackagePort { get }
    var perception: any PerceptionPort { get }
    var ragdoll: any RagdollPort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
}

/// Part of `PlayerWorldAdapter`, over its own narrow host.
public struct PlayerBodyTurnAdapter {
    let game: any PlayerBodyTurnHost
}

extension PlayerBodyTurnAdapter {
    func bodyTurnFacts(of key: ReferenceKey) -> BodyTurnFacts {
        let scripted = game.scripts.bridge?.scriptedState(of: key)
        let isStuck = usesFurniture(key) || game.dragonFlight.isFlying(key)
            || scripted?.flag(ScriptedStateName.restrained) == true
            || scripted?.flag(ScriptedStateName.unconscious) == true
            || game.magic.archetypeActions.influence(of: key).isParalysed
            || game.ragdoll.knockdowns.phases[key] != nil
        let package = game.packages.packageLook(of: key)
        let walks = game.streamer.isActorWalking(key)
        return BodyTurnFacts(
            isStuck: isStuck,
            isBusy: walks || game.actorWorld.isInCombat(key)
                || game.effectsWorld.race(of: key)?.flags.contains(.neverTurnsToLook) == true,
            isMoving: walks,
            package: package.bodyTurn, placeHolds: package.place.map(holdsHeading) == true,
            missesPlayer: isPlayerHidden(from: key)
        )
    }

    /// A package place whose heading the actor keeps.
    private func holdsHeading(_ place: ReferenceKey) -> Bool {
        guard let base = game.streamer.referenceEntry(key: place)?.placedReference?.base else {
            return false
        }
        if base == PackagePlaceReference.headingMarkerBase { return true }
        let type = game.streamer.placedRecords?.recordType(ofBase: base)
        return type == "IDLM" || type == "FURN"
    }

    private func usesFurniture(_ key: ReferenceKey) -> Bool {
        switch game.idles.furnitureResolution.uses[key]?.sitState {
        case .loading, .readyToSit, .sitting, .readyToStand: true
        case .notSitting, nil: false
        }
    }

    private func isPlayerHidden(from key: ReferenceKey) -> Bool {
        guard
            let session = game.gameSession, session.locomotion.status.gait == .sneak,
            let perception = game.perception.runtime
        else { return false }
        return !perception.state(observer: key, target: .player).isDetected
    }

    func turnBody(of key: ReferenceKey, toward point: SIMD3<Float>, within: Float) -> Float? {
        guard let actor = game.actorWorld.combatActor(key: key) else { return nil }
        let line = point - actor.feet
        return game.streamer.turnActor(
            key, toHeading: atan2(line.x, line.y), within: within, pace: .plain
        )
    }

    /// Lets the body go, unless a fight or the player's dialogue holds it by now.
    func releaseBody(of key: ReferenceKey) {
        let talks = game.dialogueMenu.isOpen && game.dialogueMenu.speakerOrTarget == key
        guard !talks, !game.actorWorld.isInCombat(key) else { return }
        game.streamer.releaseActorFacing(key)
    }
}

extension DragonFlightPort {
    func isFlying(_ key: ReferenceKey) -> Bool {
        switch phase(of: key) {
        case .takingOff, .cruising, .landing, .acting: true
        case .grounded, .hovering, .perched: false
        }
    }
}
