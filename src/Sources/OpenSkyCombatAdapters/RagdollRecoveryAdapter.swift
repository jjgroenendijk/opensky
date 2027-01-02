import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyBehavior
import OpenSkyCells
public import OpenSkyCombat
public import OpenSkyCombatInterface
import OpenSkyConditions
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyMenusInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `RagdollRecoveryAdapter` reads from the session.
@MainActor
public protocol RagdollRecoveryHost: AnyObject, SendableMetatype {
    var actorGraphWorld: any ActorGraphWorldPort { get }
    var actorValues: any ActorValuePort { get }
    var combat: any CombatPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var hud: any HUDPort { get }
    var idleWorld: any IdleWorldPort { get }
    var magic: any MagicPort { get }
    var dragonFlight: any DragonFlightPort { get }
    var mapWorld: any MapWorldPort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
    var combatRecords: (any CombatRecordsPort)? { get }
}

/// Part of `RagdollWorldAdapter`, over its own narrow host.
public struct RagdollRecoveryAdapter {
    public let game: any RagdollRecoveryHost
    public let poseReads: RagdollPoseReadsAdapter
    let heldDeaths: HeldDeathsAdapter
}

extension RagdollRecoveryAdapter {
    public func zeroHealthOutcome(
        of key: ReferenceKey,
        killer: ReferenceKey?
    ) -> ZeroHealthOutcome {
        // A kill move holds both actors' deaths back, and flight holds a dragon's
        // (docs/skyrim/animation/paired-animations.md#the-player-as-the-victim).
        if game.idleWorld.idles.holdsDeath(of: key) || heldDeaths.flightHolds(key) {
            return .deferred
        }
        guard !heldDeaths.mountHolds(key) else { return .held }
        guard let bridge = game.scripts.bridge else { return .dies }
        if bridge.scriptedState(of: key).flag(ScriptedStateName.deferredKill) == true {
            return .held
        }
        let scripted = bridge.scriptedState(of: key)
        return ZeroHealthOutcome(
            flags: bridge.actorFlags(of: key) ?? [], isKilledByPlayer: killer == .player,
            isHelpless: scripted.flag(ScriptedStateName.unconscious) == true
                || scripted.flag(ScriptedStateName.restrained) == true
        )
    }

    public func bleedoutHealth(of key: ReferenceKey) -> BleedoutHealth? {
        guard let values = game.actorValues.runtime, let holder = poseReads.holder(of: key) else {
            return nil
        }
        return BleedoutHealth(
            current: values.current(of: holder)[.health],
            permanentMaximum: values.permanentMaximum(of: .health, for: holder),
            thresholdShare: RecoveryReads(owner: self).bleedoutThreshold(of: key)
        )
    }

    public func timesBleedout(of key: ReferenceKey) -> Bool {
        game.combat.loop?.combatTargets(of: key).contains(.player) == true
            || game.scripts.bridge?.isHostile(key, toward: .player) == true
    }

    public func canBleedOutPlainly(_ key: ReferenceKey) -> Bool {
        game.scripts.bridge?.actorFlags(of: key)?.contains(.essential) != true
            && !isOnFurniture(key) && !heldDeaths.mountHolds(key) && !game.magic.reanimatedActors
            .contains(key)
    }

    public func raiseHealth(by points: Float, of key: ReferenceKey) {
        guard points > 0, let holder = poseReads.holder(of: key) else { return }
        game.actorValues.runtime?.restore(.health, by: points, on: holder)
    }

    func spareHealth(of key: ReferenceKey) {
        guard
            let values = game.actorValues.runtime, let holder = poseReads.holder(of: key),
            let base = values.baseValue(at: ActorValueIdentity.index(of: .health), on: holder)
        else { return }
        values.set(.health, to: base * BleedoutHealth.sparedShare, on: holder)
    }

    public func blocksBleedoutRecovery(of key: ReferenceKey) -> Bool {
        game.scripts.bridge?.scriptedState(of: key)
            .flag(ScriptedStateName.noBleedoutRecovery) == true
    }

    public func refillInBleedout(share: Float, seconds: Float, of key: ReferenceKey) {
        guard let holder = poseReads.holder(of: key) else { return }
        raiseHealth(
            by: game.actorValues.bleedoutRefill(share: share, seconds: seconds, on: holder),
            of: key
        )
    }

    public func enterBleedout(_ key: ReferenceKey, isPlain: Bool) {
        game.scripts.bridge?.updateScriptedState(of: key) {
            $0.setFlag(ScriptedStateName.bleedingOut, true)
        }
        _ = game.actorGraphWorld.graphs.raise(RagdollGraphNames.bleedOutStart, on: key)
        game.scripts.runtime?.queueEnterBleedout(actor: key)
        if !isPlain {
            goDown(key)
        }
    }

    func goDown(_ key: ReferenceKey) {
        _ = game.scripts.bridge?.stopActorCombat(key)
        announceWoundedTeammate(key)
    }

    /// OpenSky's reading of `sEssentialCharacterDown`: a follower going down is named.
    private func announceWoundedTeammate(_ key: ReferenceKey) {
        let streamer = game.streamer
        guard
            game.scripts.bridge?.scriptedState(of: key)
                .flag(ScriptedStateName.playerTeammate) == true,
            let form = streamer.referenceEntry(key: key)?.formID,
            let name = streamer.interactionName(reference: form), !name.isEmpty
        else { return }
        let down = game.mapWorld.settingTexts(PlayerDeathText.self)[.essentialDown]
        game.hud.showNotification("\(name) \(down)")
    }

    /// An end that fills the health also stops the actor's fight.
    public func leaveBleedout(_ key: ReferenceKey, fillsHealth: Bool) {
        game.scripts.bridge?.updateScriptedState(of: key) {
            $0.setFlag(ScriptedStateName.bleedingOut, nil)
        }
        if
            fillsHealth, let values = game.actorValues.runtime,
            let holder = poseReads.holder(of: key)
        {
            values.set(.health, to: values.maximums(of: holder)[.health], on: holder)
            _ = game.scripts.bridge?.stopActorCombat(key)
        }
        _ = game.actorGraphWorld.graphs.raise(RagdollGraphNames.bleedOutStop, on: key)
    }

    /// A finished kill ends the bleedout, so a corpse answers `IsBleedingOut` with 0.
    func endBleedoutByDeath(_ key: ReferenceKey) {
        guard
            let bridge = game.scripts.bridge,
            bridge.scriptedState(of: key).flag(ScriptedStateName.bleedingOut) == true
        else { return }
        bridge.updateScriptedState(of: key) { $0.setFlag(ScriptedStateName.bleedingOut, nil) }
    }

    /// The actor stops where it falls, so no package walks its capsule away. The player's
    /// controls lock, and a first-person view steps out to show the fall. An actor on
    /// furniture leaves it with the instant exit.
    public func enterKnockdown(_ key: ReferenceKey) {
        game.idleWorld.idles.leaveFurniture(key, exit: .instant)
        game.idleWorld.idles.forgetFurniture(key)
        guard key != .player else {
            if game.gameSession?.movementMode.isPlayerControlled == true {
                game.gameSession?.setMovementMode(.thirdPerson)
            }
            game.gameSession?.locomotion.raise(RagdollGraphNames.ragdollInstant)
            return
        }
        _ = game.streamer.actors.takeFallenActor(key)
        _ = game.actorGraphWorld.graphs.raise(RagdollGraphNames.ragdollInstant, on: key)
    }

    /// Something else that steers the actor, such as a rider or a knockdown, lets it go itself.
    public func haltDying(_ key: ReferenceKey) -> SIMD3<Float> {
        let actors = game.streamer.actors
        game.actorGraphWorld.graphs.setMotion(.still, for: key)
        let velocity = actors.npcMovement.motionFacts()[key]?.velocity ?? .zero
        if actors.riddenHold(of: key) != nil {
            actors.stopActor(key)
        } else if actors.takeRiddenActor(key) != nil {
            actors.releaseRiddenActor(key)
        }
        guard simd_length_squared(velocity) < 1 else { return simd_normalize(velocity) }
        let heading = actors.npcTransform(for: key)?.rotation.z ?? 0
        return SIMD3(sin(heading), cos(heading), 0)
    }

    /// The graph's `iGetUpType` already reads 2 in water, so only the event is raised.
    public func getUp(_ key: ReferenceKey, feet: SIMD3<Float>, yaw: Float?) {
        guard key != .player else {
            game.gameSession?.placePlayerFeet(at: feet)
            game.gameSession?.locomotion.raise(RagdollGraphNames.getUpStart)
            return
        }
        stand(key, at: feet, yaw: yaw)
        // The pose matcher picks the get-up clip by this variable before the event starts it.
        let swimming = getsUpSwimming(key, root: feet)
        let graphs = game.actorGraphWorld.graphs
        graphs.setVariable(
            .int(ActorStateGraphCore.getUpType(swimming: swimming)),
            named: ActorStateGraphNames.getUpType, on: key
        )
        _ = graphs.raise(RagdollGraphNames.getUpStart, on: key)
    }

    /// The start of a get-up sets the tilt to 0 (docs/skyrim/actors/actor-tilt.md).
    private func stand(_ key: ReferenceKey, at feet: SIMD3<Float>, yaw: Float?) {
        let streamer = game.streamer
        let facing = yaw ?? streamer.actors.riddenHold(of: key)?.yaw ?? 0
        streamer.steerRiddenActor(key, to: feet, yaw: facing, flightAngles: .zero)
    }

    /// The get-up starts from the graph's ragdoll state. A corpse that loaded has a graph that
    /// started anew, which enters that state first. `iGetUpType` 0 picks the reanimate clip.
    public func startCorpseRise(
        _ key: ReferenceKey, feet: SIMD3<Float>, yaw: Float?
    ) -> CorpseRiseStart {
        let graphs = game.actorGraphWorld.graphs
        guard game.actorGraphWorld.canRunGraph(key) else { return .unavailable }
        guard graphs.instance(of: key) != nil else { return .waiting }
        if !graphs.wouldTake(RagdollGraphNames.getUpBegin, on: key) {
            switch graphs.handled(RagdollGraphNames.ragdollInstant, on: key) {
            case nil:
                return graphs.raise(RagdollGraphNames.ragdollInstant, on: key)
                    ? .waiting : .unavailable
            case false?: return .unavailable
            case true?: break
            }
        }
        graphs.setVariable(.int(0), named: ActorStateGraphNames.getUpType, on: key)
        guard graphs.raise(RagdollGraphNames.getUpBegin, on: key) else { return .unavailable }
        _ = game.streamer.actors.takeRiddenActor(key)
        stand(key, at: feet, yaw: yaw)
        return .playing
    }

    /// The water test of a get-up: the body root, then the ground below it.
    private func getsUpSwimming(_ key: ReferenceKey, root: SIMD3<Float>) -> Bool {
        RecoveryReads(owner: self).getsUpSwimming(key, root: root)
    }

    public func endKnockdown(_ key: ReferenceKey) {
        guard key != .player else { return }
        _ = game.streamer.releaseRiddenActor(key)
    }

    public func getUpDuration(of key: ReferenceKey) -> Float? {
        let graph = key == .player
            ? game.gameSession?.locomotion.graph
            : game.actorGraphWorld.graphs.instance(of: key)
        guard let duration = graph?.physics.physicsRequests.getUp?.duration, duration > 0 else {
            return nil
        }
        return duration
    }
}

/// What the graph of an NPC does for its ragdoll.
extension RagdollRecoveryAdapter {
    func carriesFall(of key: ReferenceKey, after event: String) -> Bool {
        let graphs = game.actorGraphWorld.graphs
        guard let graph = graphs.instance(of: key) else { return false }
        return RagdollGraphNames.handOffEvents.contains(where: graph.declaresEvent(named:))
            && graphs.handled(event, on: key) != false
    }

    func ragdollControls(of key: ReferenceKey) -> RagdollGraphControls {
        let physics = game.actorGraphWorld.graphs.instance(of: key)?.physics
        return RagdollGraphControls(
            blendDuration: physics?.ragdollBlendDuration,
            powered: physics?.poweredRagdollControls,
            contactEvent: physics?.ragdollContactEvent
        )
    }
}

/// What holds an actor down, and what a cut head's throw needs to know.
extension RagdollRecoveryAdapter {
    public func isParalysed(_ key: ReferenceKey) -> Bool {
        let actions = game.magic.archetypeActions
        return actions.influence(of: key).isParalysed && !actions.isHeldUpright(key)
    }

    public func isGrabbed(_ key: ReferenceKey) -> Bool {
        game.magic.archetypeActions.isGrabbed(key)
    }

    public func isOnFurniture(_ key: ReferenceKey) -> Bool {
        game.idleWorld.idles.furnitureResolution.uses[key]?.sitState == .sitting
    }

    public var pairedKillers: [ReferenceKey: ReferenceKey] {
        Dictionary(game.idleWorld.idles.pairs.map { ($0.partner, $0.lead) }) { _, last in last }
    }
}

extension RagdollRecoveryAdapter {
    /// Reads an actor's bleedout threshold and whether it gets up swimming.
    struct RecoveryReads {
        let owner: RagdollRecoveryAdapter

        /// A share of health. The `ACBS` override is in health points, so it is divided
        /// by the permanent maximum (docs/skyrim/physics/bleedout.md).
        func bleedoutThreshold(of key: ReferenceKey) -> Float? {
            let game = owner.game
            guard
                let base = game.streamer.referenceEntry(key: key)?.placedActor?.base,
                let resolver = game.combatRecords?.actorValueBaselines?.resolver
            else { return nil }
            if
                let points = resolver.bleedoutOverride(ofBase: base),
                let values = game.actorValues.runtime,
                let holder = owner.poseReads.holder(of: key)
            {
                return Self.share(points: points, maximum: values.permanentMaximum(
                    of: .health, for: holder
                ))
            }
            return resolver.characterClass(ofBase: base)?.bleedoutDefault
        }

        static func share(points: Int16, maximum: Float) -> Float {
            guard maximum > 0 else { return 0 }
            return Float(points) / maximum
        }

        func getsUpSwimming(_ key: ReferenceKey, root: SIMD3<Float>) -> Bool {
            let game = owner.game
            let collision = game.streamer.collision
            let height = PlayerCapsule.standard.height * (game.streamer.npcHeightScale?(key) ?? 1)
            let probe = root + SIMD3(0, 0, 1)
            let hit = InteractionRay(
                origin: probe, direction: SIMD3(0, 0, -1),
                maximumDistance: 1 + height * ActorStateGraphCore.getUpGroundProbeShare
            ).flatMap { collision.nearestCollisionHit(ray: $0)?.position.z }
            let terrain = (collision.sampleTerrain(at: SIMD2(root.x, root.y))?.height)
                .flatMap { $0 <= probe.z ? $0 : nil }
            let ground = [hit, terrain].compactMap(\.self).max()
            return ActorStateGraphCore.getsUpSwimming(
                waterSurface: collision.water(at: root)?.surface,
                rootHeight: root.z, actorHeight: height, groundBelow: ground
            )
        }
    }
}
