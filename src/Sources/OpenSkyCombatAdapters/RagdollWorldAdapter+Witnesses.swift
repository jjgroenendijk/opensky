import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyAudio
import OpenSkyBehavior
import OpenSkyCells
public import OpenSkyCombat
public import OpenSkyCombatInterface
import OpenSkyCrimeInterface
import OpenSkyEffects
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyMenusInterface
public import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyQuestsInterface
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
public import simd

/// Witnesses that forward to the narrow parts of `RagdollWorldAdapter`.
extension RagdollWorldAdapter {
    public func zeroHealthOutcome(
        of key: ReferenceKey,
        killer: ReferenceKey?
    ) -> ZeroHealthOutcome {
        recovery.zeroHealthOutcome(of: key, killer: killer)
    }

    public func bleedoutHealth(of key: ReferenceKey) -> BleedoutHealth? {
        recovery.bleedoutHealth(of: key)
    }

    public func timesBleedout(of key: ReferenceKey) -> Bool {
        recovery.timesBleedout(of: key)
    }

    public func canBleedOutPlainly(_ key: ReferenceKey) -> Bool {
        recovery.canBleedOutPlainly(key)
    }

    public func raiseHealth(by points: Float, of key: ReferenceKey) {
        recovery.raiseHealth(by: points, of: key)
    }

    public func startCorpseRise(
        _ key: ReferenceKey, feet: SIMD3<Float>, yaw: Float?
    ) -> CorpseRiseStart {
        recovery.startCorpseRise(key, feet: feet, yaw: yaw)
    }

    public func blocksBleedoutRecovery(of key: ReferenceKey) -> Bool {
        recovery.blocksBleedoutRecovery(of: key)
    }

    public func refillInBleedout(share: Float, seconds: Float, of key: ReferenceKey) {
        recovery.refillInBleedout(share: share, seconds: seconds, of: key)
    }

    public func getUpDuration(of key: ReferenceKey) -> Float? {
        recovery.getUpDuration(of: key)
    }

    public func dropWeapon(of key: ReferenceKey) -> Bool {
        RagdollWeaponDrop(game: remains.game, poseReads: remains.poseReads).dropWeapon(of: key)
    }

    public func decapitationCut(of key: ReferenceKey) -> DecapitationCut? {
        remains.decapitationCut(of: key)
    }

    public func showDecapitation(of key: ReferenceKey) {
        remains.showDecapitation(of: key)
    }

    public func drawsSeveredHead(of key: ReferenceKey) -> Bool {
        let formID = game.streamer.referenceEntry(key: key)?.formID
        return formID.flatMap { game.renderer?.scene.severedHeadPlayback(for: $0) } != nil
    }

    public var pairedKillers: [ReferenceKey: ReferenceKey] {
        recovery.pairedKillers
    }

    public func isOnFurniture(_ key: ReferenceKey) -> Bool {
        recovery.isOnFurniture(key)
    }

    public func isParalysed(_ key: ReferenceKey) -> Bool {
        recovery.isParalysed(key)
    }

    /// A passenger that a script tied to a vehicle keeps its tie.
    public func leaveMount(_ key: ReferenceKey) {
        guard key != .player else { return game.mountWorld.fallOff() }
        _ = game.vehicleWorld.dismount(key, atOnce: true)
    }

    public func haltDying(_ key: ReferenceKey) -> SIMD3<Float> {
        recovery.haltDying(key)
    }

    public func isGrabbed(_ key: ReferenceKey) -> Bool {
        recovery.isGrabbed(key)
    }

    public func isCorpseKept(_ key: ReferenceKey) -> Bool {
        remains.isCorpseKept(key)
    }

    public func hasAshPile(_ key: ReferenceKey) -> Bool {
        remains.hasAshPile(key)
    }

    public func removeCorpse(_ key: ReferenceKey) {
        remains.removeCorpse(key)
    }

    public var ragdollResidents: [RagdollResident] {
        poseReads.ragdollResidents
    }

    public var residentRagdollCells: Set<CellSceneLocation> {
        poseReads.residentRagdollCells
    }

    public func hasZeroHealth(_ key: ReferenceKey) -> Bool {
        poseReads.hasZeroHealth(key)
    }

    public func holder(of key: ReferenceKey) -> ActorValueHolder? {
        poseReads.holder(of: key)
    }

    public func placedDeath(of key: ReferenceKey) -> PlacedDeath? {
        poseReads.placedDeath(of: key)
    }

    public func ragdollPose(of key: ReferenceKey) -> RagdollActorPose? {
        poseReads.ragdollPose(of: key)
    }

    public func animatedPose(of key: ReferenceKey) -> [String: float4x4]? {
        poseReads.animatedPose(of: key)
    }

    public func raisePlayerGraphEvent(_ name: String) -> Bool {
        poseReads.raisePlayerGraphEvent(name)
    }

    public func raiseActorGraphEvent(_ name: String, on key: ReferenceKey) -> Bool {
        recovery.game.actorGraphWorld.graphs.raise(name, on: key)
    }

    public func actionEvent(_ action: String, for key: ReferenceKey) -> String? {
        game.idleWorld.idles.actionEvent(action, for: key)
    }

    public func carriesFall(of key: ReferenceKey, after event: String) -> Bool {
        recovery.carriesFall(of: key, after: event)
    }

    public func ragdollControls(of key: ReferenceKey) -> RagdollGraphControls {
        recovery.ragdollControls(of: key)
    }

    public func restartPlayerGraph() {
        poseReads.restartPlayerGraph()
        playerFall.stopSlowTimeLoop()
    }

    public var ragdollStepWorld: DynamicStepWorld {
        poseReads.ragdollStepWorld
    }

    public func unloadedActorHome(of key: ReferenceKey) -> CellSceneLocation? {
        poseReads.unloadedActorHome(of: key)
    }

    public func beginDying(
        _ key: ReferenceKey, killer: ReferenceKey?, manner: DeathManner
    ) -> Int {
        let hit = game.ragdoll.lastHit(on: key)
        return deaths.beginDying(
            key, killer: killer, weapon: hit?.attacker == killer ? hit?.weapon : nil,
            manner: manner
        )
    }

    public func finishDeath(of key: ReferenceKey, killer: ReferenceKey?) -> Int {
        deaths.finishDeath(of: key, killer: killer)
    }

    public var selectedRagdollActor: ReferenceKey? {
        deaths.selectedRagdollActor
    }

    public var playerFeetPosition: SIMD3<Float>? {
        deaths.playerFeetPosition
    }

    public func searchCorpse(_ key: ReferenceKey) -> Bool {
        deaths.searchCorpse(key)
    }

    public func playLootSound(of key: ReferenceKey, closing: Bool) {
        deaths.playLootSound(of: key, closing: closing)
    }
}
