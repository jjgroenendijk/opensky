public import OpenSkyActorPresentation
import OpenSkyAIPackages
public import OpenSkyBehavior
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyConditions
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyNavigation
import OpenSkyPlayer
import OpenSkyRendering
import OpenSkyRuntimeState
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorld
public import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// Witnesses that forward to the narrow parts of `IdleWorldAdapter`.
extension IdleWorldAdapter {
    public func idleReferencePlacements() -> [IdleReferencePlacement]? {
        placement.idleReferencePlacements()
    }

    public func idleActors() -> [IdleActorPresence] {
        placement.idleActors()
    }

    public var isIdleWorldCovered: Bool {
        game.loadingScreens.isCovering
    }

    public var idleAnimationTime: Float? {
        placement.idleAnimationTime
    }

    public var idleRealSeconds: Double? {
        game.gameSession?.renderer.wallSeconds
    }

    public func turnActor(
        _ actor: ReferenceKey, toHeading heading: Float, within tolerance: Float
    ) -> Float? {
        placement.turnActor(actor, toHeading: heading, within: tolerance)
    }

    public func setProps(_ props: [ActorPropAttachment], on actor: ReferenceKey) {
        placement.setProps(props, on: actor)
    }

    public func pairedActorPose(of actor: ReferenceKey) -> PairedActorPose? {
        placement.pairedActorPose(of: actor)
    }

    public func killHeldActor(_ actor: ReferenceKey, killer: ReferenceKey?) {
        placement.killHeldActor(actor, killer: killer)
    }

    public func endPairedTilt(of actor: ReferenceKey) {
        placement.endPairedTilt(of: actor)
    }

    public func placePairedActor(_ actor: ReferenceKey, at pose: PairedActorPose) {
        placement.placePairedActor(actor, at: pose)
    }

    public func pairedHalf(
        onEvent name: String, of actor: ReferenceKey
    ) -> BehaviorSynchronizedMark? {
        placement.pairedHalf(onEvent: name, of: actor)
    }

    public func hasRoom(for actor: ReferenceKey, at mark: PairedActorPose) -> Bool {
        placement.hasRoom(for: actor, at: mark)
    }

    public func synchronizedMark(of actor: ReferenceKey) -> BehaviorSynchronizedMark? {
        placement.synchronizedMark(of: actor)
    }

    public func holdSynchronizedClips(_ hold: Bool, of actor: ReferenceKey) {
        placement.holdSynchronizedClips(hold, of: actor)
    }

    public func cancelKillCam() {
        placement.cancelKillCam()
    }

    public func idleGraphFlag(_ name: String, on actor: ReferenceKey) -> Bool {
        placement.idleGraphFlag(name, on: actor)
    }

    public func runsOwnGraph(_ actor: ReferenceKey) -> Bool {
        placement.runsOwnGraph(actor)
    }

    public func rootBehavior(of actor: ReferenceKey) -> String? {
        placement.rootBehavior(of: actor)
    }

    public func animationProject(of actor: ReferenceKey) -> String? {
        placement.animationProject(of: actor)
    }

    public func isGraphStarting(_ actor: ReferenceKey) -> Bool {
        placement.isGraphStarting(actor)
    }

    public func prepareIdle(
        _ event: String, isInstantEntry: Bool, on actor: ReferenceKey
    ) -> Bool {
        placement.prepareIdle(event, isInstantEntry: isInstantEntry, on: actor)
    }

    public func prepareFurniture(_ event: String?, on actor: ReferenceKey) {
        placement.prepareFurniture(event, on: actor)
    }

    public func idleStopped(on actor: ReferenceKey, isInstant: Bool) {
        placement.idleStopped(on: actor, isInstant: isInstant)
    }

    public func raiseIdleEvent(_ name: String, state: String?, on actor: ReferenceKey) -> Bool {
        placement.raiseIdleEvent(name, state: state, on: actor)
    }

    public func idleEventWouldBeTaken(_ name: String, on actor: ReferenceKey) -> Bool {
        placement.idleEventWouldBeTaken(name, on: actor)
    }
}
