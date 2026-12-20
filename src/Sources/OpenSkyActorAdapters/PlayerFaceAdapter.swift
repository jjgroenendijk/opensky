public import OpenSkyActorPresentation
import OpenSkyActors
import OpenSkyActorsInterface
import OpenSkyCells
import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRenderCore
public import OpenSkyRendering
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
public import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `PlayerFaceAdapter` reads from the session.
@MainActor
public protocol PlayerFaceHost: AnyObject, SendableMetatype {
    var actorValues: any ActorValuePort { get }
    var actorWorld: any ActorWorldPort { get }
    var combat: any CombatPort { get }
    var dialogueMenu: any DialogueMenuPort { get }
    var effectsWorld: any EffectsWorldPort { get }
    var menuWorld: any MenuWorldPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var renderer: (any RendererPort)? { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
}

/// Part of `PlayerWorldAdapter`, over its own narrow host.
public struct PlayerFaceAdapter {
    public let game: any PlayerFaceHost
    public let state: PlayerPartState
}

extension PlayerFaceAdapter {
    var faceMorphSubject: FormID? {
        guard let key = game.dialogueMenu.speakerOrTarget else { return nil }
        return game.streamer.referenceEntry(key: key)?.placedActor?.formID
    }

    public func faceMorphPlayback(for actor: FormID) -> FaceMorphPlayback? {
        if actor == PlayerBody.actorFormID {
            return state.playerFace()
        }
        return game.renderer?.scene.faceMorphPlayback(for: actor)
    }

    /// `ACBS` flag `0x100000` leaves a face still: no blinks and no expressions.
    var faceMorphPlaybacks: [FaceMorphPlayback] {
        let scene = game.renderer?.scene.animations.compactMap { $0 as? FaceMorphPlayback }
        return ((scene ?? []) + [state.playerFace()].compactMap(\.self)).filter { playback in
            let key = playback.actor == PlayerBody.actorFormID
                ? ReferenceKey.player : game.streamer.referenceEntry(formID: playback.actor)?.key
            guard let key else { return true }
            return game.menuWorld.recordFlags(of: key)?.contains(.noFacialAnimation) != true
        }
    }

    public func faceMood(of actor: FormID) -> FaceMoodInput {
        let key = actor == PlayerBody.actorFormID
            ? ReferenceKey.player : game.streamer.referenceEntry(formID: actor)?.key
        guard let key else { return .calm }
        let facts = key == .player
            ? game.combat.playerActionFacts : game.combat.loop?.actionFacts(of: key)
        let mood = game.actorWorld.actorValueHolder(for: key).flatMap { holder in
            game.actorValues.runtime?.value(at: Self.moodActorValue, on: holder)
        }
        // The player's face reads only its own draw and swing, an NPC's its combat.
        let swings = [ActorAttackState.draw, .swing].contains(facts?.attackState ?? .none)
        return FaceMoodInput(
            isFleeing: facts?.isFleeing == true,
            isInCombat: key != .player && game.actorWorld.isInCombat(key),
            isAttacking: key == .player && swings,
            mood: mood.map { Int($0) } ?? 0
        )
    }

    /// `Mood`, actor value 4.
    private static let moodActorValue: Int32 = 4

    var headTrackingSubjects: [HeadTrackingSubject] {
        let streamer = game.streamer
        guard
            let renderer = game.renderer, let gameSession = game.gameSession else { return [] }
        let deltas = gameSession.instancePoses.npcDeltas
        return game.actorWorld.combatActors().compactMap { actor in
            guard
                !actor.isDead,
                let formID = streamer.referenceEntry(key: actor.key)?.placedActor?.formID,
                let playback = renderer.scene.actorPlayback(for: formID)
            else { return nil }
            let delta = deltas[formID.rawValue] ?? matrix_identity_float4x4
            let flags = game.effectsWorld.race(of: actor.key)?.flags ?? []
            return HeadTrackingSubject(
                key: actor.key, playback: playback, worldFromActor: delta * playback.transform,
                tracksPath: flags.contains(.usesGraphHeadTracking)
            )
        }
    }

    public func scriptLook(of key: ReferenceKey) -> HeadScriptLook {
        let scripted = game.scripts.bridge?.scriptedState(of: key)
        return HeadScriptLook(
            target: scripted?.form(ScriptedStateName.lookAt),
            isOff: scripted?.flag(ScriptedStateName.headTracking) == false
        )
    }

    public func pathAhead(of key: ReferenceKey) -> HeadPathAhead? {
        game.streamer.npcMovement.pathAhead(of: key).map {
            HeadPathAhead(speed: $0.speed, points: $0.points)
        }
    }

    public func headPosition(of key: ReferenceKey) -> SIMD3<Float>? {
        if key == .player {
            return game.gameSession.map {
                $0.walkController.feetPosition + SIMD3(0, 0, PlayerCapsule.standard.eyeHeight)
            }
        }
        guard let actor = game.actorWorld.combatActor(key: key) else {
            // A marker or other object, such as a Shout package's target, is looked at
            // where it stands (docs/skyrim/magic/shouts.md#an-npc-shout).
            return game.streamer.referenceEntry(key: key)?.placedReference?.placement.position
        }
        return actor.feet + SIMD3(0, 0, actor.capsule.eyeHeight * max(actor.scale, 0))
    }
}
