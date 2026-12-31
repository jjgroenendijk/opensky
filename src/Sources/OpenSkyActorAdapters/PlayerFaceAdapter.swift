public import OpenSkyActorPresentation
import OpenSkyActors
import OpenSkyActorsInterface
import OpenSkyBehavior
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyFormatsCore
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
    var actorGraphs: any ActorGraphPort { get }
    var actorValues: any ActorValuePort { get }
    var actorWorld: any ActorWorldPort { get }
    var combat: any CombatPort { get }
    var dialogueMenu: any DialogueMenuPort { get }
    var effectsWorld: any EffectsWorldPort { get }
    var menuWorld: any MenuWorldPort { get }
    var packages: any PackagePort { get }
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
            isFleeing: facts?.isFleeing == true || game.packages.isFleeing(key),
            isInCombat: key != .player && game.actorWorld.isInCombat(key),
            isAttacking: key == .player && swings,
            mood: mood.map { Int($0) } ?? 0
        )
    }

    /// The player's eyes always move, an NPC's only while its head has a target.
    func eyesDrift(on actor: FormID, headTracking: any HeadTrackingPort) -> Bool {
        guard actor != PlayerBody.actorFormID else { return true }
        guard let key = game.streamer.referenceEntry(formID: actor)?.key else { return false }
        return headTracking.hasLookTarget(key)
    }

    /// `Mood`, actor value 4.
    private static let moodActorValue: Int32 = 4
}

// MARK: - Where a head is and looks

extension PlayerFaceAdapter {
    /// The graph bool that says the look target is out of the head's reach.
    static let outOfRange = "LookAtOutOfRange"

    func steerHead(of key: ReferenceKey, toward point: SIMD3<Float>?) {
        let graphs = game.actorGraphs
        graphs.setVariable(.bool(point != nil), named: ActorStateGraphNames.headTracking, on: key)
        guard let point else { return }
        graphs.setVariable(
            .quad(SIMD4(point, 0)), named: ActorStateGraphNames.targetLocation, on: key
        )
    }

    func isLookOutOfReach(of key: ReferenceKey) -> Bool {
        game.actorGraphs.variable(named: Self.outOfRange, on: key)?.boolValue == true
    }

    func pathAhead(of key: ReferenceKey) -> HeadPathAhead? {
        game.streamer.npcMovement.pathAhead(of: key).map { HeadPathAhead(points: $0.points) }
    }

    func headPosition(of key: ReferenceKey) -> SIMD3<Float>? {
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

    func isDoor(_ key: ReferenceKey) -> Bool {
        guard let door = game.streamer.referenceEntry(key: key)?.placedReference else {
            return false
        }
        return door.teleportDestination != nil
            || game.streamer.placedRecords?.recordType(ofBase: door.base) == "DOOR"
    }
}
