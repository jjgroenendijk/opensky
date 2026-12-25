// What the player does now, for the list of his recent acts: the object he holds or pushes,
// the furniture under his feet, his bow zoom, and what he looks at.
// See docs/skyrim/dialogue/player-comments.md#the-acts.

import OpenSkyCombatInterface
import OpenSkyCrimeInterface
public import OpenSkyDialogueInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyInventoryInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRenderCore
public import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `StoryPlayerActsAdapter` reads from the session.
@MainActor
public protocol StoryPlayerActsHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var combat: any CombatPort { get }
    var crime: any CrimePort { get }
    var dialogue: any DialoguePort { get }
    var gameSession: (any GameSessionPort)? { get }
    var player: any PlayerPort { get }
    var playerGrab: any PlayerGrabPort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
}

/// Part of `StoryWorldAdapter`, over its own narrow host.
public struct StoryPlayerActsAdapter {
    public let game: any StoryPlayerActsHost
    public let state: StoryPartState
    public let sceneCast: StorySceneCastAdapter
}

extension StoryPlayerActsAdapter {
    /// An act during a fight of the player is not added.
    public func notePlayerAct(_ act: PlayerAct, on object: ReferenceKey?) {
        guard game.combat.loop?.isPlayerInCombat != true else { return }
        let now = sceneCast.sceneSeconds
        state.playerActs.record(act, on: object, now: now)
        game.dialogue.notePlayerAct(now: now)
    }

    /// Runs once a frame. A push and a look are recorded in every frame while they go on.
    func watchPlayer() {
        let ground = objectUnderPlayer
        if let pushed = game.streamer.dynamicBodies.lastPushed, pushed != ground?.key {
            notePlayerAct(.pushObject, on: pushed)
        }
        follow(.grab, on: heldObject)
        followFurniture(ground.flatMap { isFurniture($0) ? $0.key : nil })
        follow(.zoom, on: game.combat.archery?.zoom.isZoomed == true ? .player : nil)
        guard let look = lookedAt else { return }
        notePlayerAct(look.act, on: look.object)
    }

    /// Records an act as it starts, and takes it out as it ends. `object` is nil when the
    /// player does not do it.
    private func follow(_ act: PlayerAct, on object: ReferenceKey?) {
        guard state.ongoingActs[act] != object else { return }
        state.playerActs.remove(act)
        state.ongoingActs[act] = object
        if let object {
            notePlayerAct(act, on: object)
        }
    }

    /// Standing on furniture is recorded when the list does not hold it.
    private func followFurniture(_ object: ReferenceKey?) {
        guard let object else {
            state.playerActs.remove(.standOnFurniture)
            return
        }
        guard
            !state.playerActs.contains(.standOnFurniture, now: sceneCast.sceneSeconds)
        else { return }
        notePlayerAct(.standOnFurniture, on: object)
    }

    private var heldObject: ReferenceKey? {
        game.playerGrab.grabReadout.held.flatMap { key(of: FormID($0)) }
    }

    private var objectUnderPlayer: RuntimeReferenceEntry? {
        guard
            let walk = game.gameSession?.walkController, walk.groundNormal != nil,
            let ray = InteractionRay(
                origin: walk.feetPosition + SIMD3(0, 0, walk.capsule.eyeHeight),
                direction: SIMD3(0, 0, -1),
                maximumDistance: walk.capsule.eyeHeight + WalkController.groundProbeDepth
            ),
            let hit = game.streamer.nearestCollisionHit(ray: ray)
        else { return nil }
        return game.streamer.referenceEntry(formID: hit.reference)
    }

    private func isFurniture(_ entry: RuntimeReferenceEntry) -> Bool {
        entry.placedReference.map {
            game.streamer.placedRecords?.recordType(ofBase: $0.base) == "FURN"
        } ?? false
    }

    /// A locked object of another owner, or an NPC while the player sneaks.
    private var lookedAt: (act: PlayerAct, object: ReferenceKey)? {
        guard
            let target = game.streamer.interactionTarget,
            let object = key(of: target.interaction.reference)
        else { return nil }
        if let actor = game.actorWorld.combatActor(key: object) {
            return game.player.isSneaking && !actor.isDead ? (.lookAtActorSneaking, object) : nil
        }
        guard
            game.scripts.bridge?.lockState(for: object)?.isLocked == true,
            case .forbidden = game.crime.ownershipVerdict(on: object)
        else { return nil }
        return (.lookAtLocked, object)
    }

    func isUnderCrosshair(_ object: ReferenceKey) -> Bool {
        let shown = game.streamer.interactionTarget?.interaction.reference
        let hit = game.streamer.interactionRayHit?.reference
        return [shown, hit].contains { $0.flatMap(key(of:)) == object }
    }

    /// The first actor on the line of the view, however far the use key reaches.
    func actorUnderCrosshair(within distance: Float) -> ReferenceKey? {
        guard
            let session = game.gameSession,
            let ray = InteractionRay(
                origin: session.freeFlyCamera.position,
                direction: session.freeFlyCamera.forward, maximumDistance: distance
            ),
            let hit = game.streamer.nearestCollisionHit(ray: ray),
            let object = key(of: hit.reference),
            game.actorWorld.combatActor(key: object) != nil
        else { return nil }
        return object
    }

    /// True when nobody owns the object, or when the actor may use it.
    func mayUse(_ object: ReferenceKey?, _ actor: ReferenceKey) -> Bool {
        guard let owner = object.flatMap({ game.crime.crimeOwner(of: $0) }) else { return true }
        return game.crime.crimeActor(actor).mayUse(owner)
    }

    private func key(of reference: FormID) -> ReferenceKey? {
        game.streamer.referenceEntry(formID: reference)?.key
    }
}
