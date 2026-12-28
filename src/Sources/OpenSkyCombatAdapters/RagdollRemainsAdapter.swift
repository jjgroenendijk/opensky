import OpenSkyActorPresentation
import OpenSkyCells
public import OpenSkyCombat
public import OpenSkyCombatInterface
import OpenSkyEffects
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyQuestsInterface
import OpenSkyRendering
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
public import simd

/// What `RagdollRemainsAdapter` reads from the session.
@MainActor
public protocol RagdollRemainsHost: AnyObject, SendableMetatype {
    func actorPlayback(for key: ReferenceKey) -> (any ActorAnimationPlaybackPort)?
    func animatedPose(for key: ReferenceKey) -> [String: float4x4]?
    var effects: any EffectsPort { get }
    var effectsWorld: any EffectsWorldPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var inventory: any InventoryPort { get }
    var menuWorld: any MenuWorldPort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
    var combatRecords: (any CombatRecordsPort)? { get }
}

/// Part of `RagdollWorldAdapter`, over its own narrow host.
public struct RagdollRemainsAdapter {
    public let game: any RagdollRemainsHost
    public let poseReads: RagdollPoseReadsAdapter
}

extension RagdollRemainsAdapter {
    /// A dropped weapon rests this far above the feet, so it does not sink into the floor.
    public static let droppedWeaponLift: Float = 4
    /// `BPND` part type 1 is the head (CK wiki "Skyrim bodyparts number").
    public static let headPartType: UInt8 = 1
    /// `BPND` flag 0x01: the part can be severed.
    public static let severableFlag: UInt8 = 0x01

    /// The head part of the race's `BPTD`: part type 1, or a part marked severable. With
    /// gore off, only the armour. Nil when the race gives no decapitation armour for the
    /// actor's sex (docs/skyrim/animation/idle-runtime.md#playback).
    public func decapitationCut(of key: ReferenceKey) -> DecapitationCut? {
        let armour = key == .player
            ? game.gameSession?.playerBody?.assembly.visual.decapitationArmour
            : game.actorPlayback(for: key)?.decapitationArmour
        guard armour != nil else { return nil }
        guard !game.effects.hidesGore else { return .armourOnly }
        guard let parts = bodyParts(of: key)?.record.parts else { return nil }
        let head = parts.first { $0.nodeData?.partType == Self.headPartType }
            ?? parts.first { ($0.nodeData?.flags ?? 0) & Self.severableFlag != 0 }
        return head?.nodeName.map { .head(node: $0) }
    }

    /// The program's time for the decapitation effect.
    public static let decapitationArtSeconds: Float = 5

    /// The race's decapitation effect (`NAM7`) on the body. A race without one shows no blood.
    public func showDecapitation(of key: ReferenceKey) {
        let effects = game.effects
        guard
            !effects.hidesGore,
            let race = race(of: key), let plugin = loadOrderPlugin,
            let art = effects.records.resolve(race.details.decapitationEffect, fromPlugin: plugin)
        else { return }
        effects.attach(
            art, to: .actor(key), cause: .race, duration: Self.decapitationArtSeconds
        )
    }

    public func isCorpseKept(_ key: ReferenceKey) -> Bool {
        game.scripts.bridge?.questRuntime?.aliasResolution().holds(key) ?? true
    }

    public func hasAshPile(_ key: ReferenceKey) -> Bool {
        game.scripts.bridge?.scriptedState(of: key).form(ScriptedStateName.ashPile) != nil
    }

    public func removeCorpse(_ key: ReferenceKey) {
        _ = game.scripts.bridge?.write(ReferenceDeletionState.deleted.erased, for: key)
    }

    private var loadOrderPlugin: String? {
        game.combatRecords?.actorValueBaselines?.resolver?.pluginName
    }

    private func race(of key: ReferenceKey) -> Race? {
        guard
            let race = game.menuWorld.race(of: key),
            let races = game.combatRecords?.actorValueBaselines?.resolver?.races
        else { return nil }
        return races[race.rawValue]
    }

    private func bodyParts(of key: ReferenceKey) -> ResolvedRecord<BodyPartData>? {
        guard let race = race(of: key), let plugin = loadOrderPlugin else { return nil }
        return game.combatRecords?.presentationRecords?.bodyParts
            .resolve(race.details.bodyPartData, fromPlugin: plugin)
    }
}

/// Drops a dead actor's drawn weapon at its hand.
@MainActor
struct RagdollWeaponDrop {
    let game: any RagdollRemainsHost
    let poseReads: RagdollPoseReadsAdapter

    /// Only a drawn weapon falls; a sheathed one stays on the belt.
    func dropWeapon(of key: ReferenceKey) -> Bool {
        let streamer = game.streamer
        guard
            game.actorPlayback(for: key)?.weaponsDrawn == true,
            let holder = streamer.inventoryHolder(of: key),
            let actor = streamer.referenceEntry(key: key)?.placedActor,
            let cell = streamer.cellLocation(of: key)
        else { return false }
        let feet = actor.placement.position
        var position = feet
        let weapon = game.inventory.itemConditions.conditionEquipment(of: key)?.rightWeapon
        let node = ActorAttachmentBone.drawnNode(for: weapon?.animationType, offHand: false)
        if
            let pose = poseReads.ragdollPose(of: key),
            let hand = game.animatedPose(for: key)?[node]
        {
            let world = pose.actorToWorld * hand.columns.3
            position = SIMD3(world.x, world.y, feet.z)
        }
        position.z += RagdollRemainsAdapter.droppedWeaponLift
        return game.inventory.itemActions.dropWeapon(
            of: holder,
            at: DropPlacement(
                location: cell, worldspace: streamer.residentWorldspace, position: position
            )
        ) != nil
    }
}
