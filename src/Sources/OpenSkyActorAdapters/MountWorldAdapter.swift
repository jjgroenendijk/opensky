// App side of `MountCoordinator`: answers its port from the actors, perks, and crime,
// and applies its commands to the vehicles, the streamer, and the actor graphs. The rules
// live in `MountRules` (docs/skyrim/world/riding.md).

import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyBehavior
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyMenusInterface
import OpenSkyPerceptionInterface
import OpenSkyPhysics
public import OpenSkyPlayer
import OpenSkyProgressionInterface
public import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
public import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What a mount candidate reads: the perk that allows a mount, the knockdown, the records,
/// and the seat the player has to leave first.
@MainActor
public protocol MountCandidateHost: AnyObject, SendableMetatype {
    var dragonFlight: any DragonFlightPort { get }
    var perks: any PerkPort { get }
    var ragdoll: any RagdollPort { get }
    var actorRecords: (any ActorRecordsPort)? { get }
    var furniture: any FurniturePort { get }
    var effectsWorld: any EffectsWorldPort { get }
}

/// What `MountWorldAdapter` reads from the session. `GameViewController` conforms.
@MainActor
public protocol MountWorldHost: AnyObject, SendableMetatype {
    var actorGraphWorld: any ActorGraphWorldPort { get }
    var actorWorld: any ActorWorldPort { get }
    var mounts: any MountPort { get }
    var crime: any CrimePort { get }
    var gameSession: (any GameSessionPort)? { get }
    var idleWorld: any IdleWorldPort { get }
    var magicWorld: any MagicWorldPort { get }
    var messages: any MessageCoordinatorPort { get }
    var streamer: any CellStreamerPort { get }
    var vehicleWorld: any VehicleWorldPort { get }
    var storyWorld: any StoryWorldPort { get }
    var combat: any CombatPort { get }
}

public final class MountWorldAdapter {
    public let game: any MountWorldHost
    public var mounts: any MountPort {
        game.mounts
    }

    public let dragonRidingHost: any MountDragonRidingHost
    let candidateHost: any MountCandidateHost
    let dismountHost: any MountDismountHost
    let travelHost: any MountTravelHost
    let doorGate: MountDoorGate
    /// The player's ride of a loaded save, until the player sits on it.
    var waitingRide: SavedRide? {
        didSet { waitingArrival = nil }
    }

    /// The trip the waiting ride belongs to; nil for the ride of a loaded save.
    var waitingArrival: MountTrip?

    public var dragonRiding: MountDragonRidingAdapter {
        MountDragonRidingAdapter(game: dragonRidingHost)
    }

    public init(
        game: some MountWorldHost & MountDragonRidingHost & MountCandidateHost & MountDismountHost
            & MountTravelHost
    ) {
        dismountHost = game
        travelHost = game
        dragonRidingHost = game
        candidateHost = game
        self.game = game
        doorGate = MountDoorGate(game: game)
    }

    /// The use key while a mount is under the player: a seated rider dismounts. True
    /// when the press was taken, so nothing in the world activates.
    public func takeActivation() -> Bool {
        // The player uses nothing while the camera goes back to the old view.
        guard mounts.isActive else {
            return game.gameSession?.motion.isRideViewBlending == true
        }
        run(mounts.dismount())
        return true
    }

    /// `Actor.Dismount`: starts the dismount clips.
    public func dismount(_ actor: ReferenceKey) -> Bool {
        guard actor != .player else {
            let commands = mounts.dismount()
            run(commands)
            return !commands.isEmpty && commands != [.refuseDismount]
        }
        return game.vehicleWorld.dismount(actor, atOnce: false)
    }

    public func fallOff() {
        run(mounts.fallOff())
    }

    /// A use-key press on an actor the player can mount mounts it. A seated player only gets
    /// up, and has to press again (docs/skyrim/world/riding.md#the-use-key-on-a-mount). True
    /// when the press was used.
    public func mountOnActivation(_ key: ReferenceKey) -> Bool {
        guard case .mount = MountRules.decide(mountCandidate(key), isRiding: mounts.isActive)
        else { return false }
        let furniture = candidateHost.furniture
        if furniture.occupancies[.player] != nil {
            furniture.stand(.player)
            return true
        }
        if !furniture.isLeavingSeat(.player) {
            waitingRide = nil
            run(mounts.mount(key))
        }
        return true
    }

    /// The links, the seat, an AI-driven player, and the cart HUD live outside the world state,
    /// and the ride leaves the player's body in a seat idle.
    public func endRides() {
        waitingRide = nil
        if let mount = mounts.reset() {
            game.actorGraphWorld.graphs.giveBack(mount)
            game.gameSession?.playerSeat = nil
        }
        game.vehicleWorld.leaveAllVehicles()
        game.gameSession?.locomotion.restartGraphs()
    }

    public var flyingMounts: Set<ReferenceKey> {
        candidates.flyingMounts
    }

    public var isDragonOrderWaiting: Bool {
        mounts.isActive && mounts.dragonOrders.waitingOrder != nil
    }

    public var isDragonFlightMarked: Bool {
        mounts.isActive && mounts.dragonOrders.isFlightMarked
    }

    public func isCellLoaded(at point: SIMD3<Float>) -> Bool {
        let cell = CellSceneLocation.exterior(CellCoordinate(containing: point))
        return game.streamer.residentScene(at: cell) != nil
    }

    public func riddenTravelReads() -> RiddenTravelReads? {
        guard let player = game.gameSession?.walkController.feetPosition else { return nil }
        var reads = RiddenTravelReads(
            player: player, queuedLoads: game.streamer.queuedRequestCount,
            isInjured: dragonRiding.isMountInjured
        )
        reads.isLoading = reads.queuedLoads + game.streamer.inFlightCellCount
            + game.streamer.pendingCompletionCount > 0
        reads.isFastWorldspace = !game.streamer.isInterior && candidateHost.actorRecords?
            .fliesTamedDragonsFast(inWorldspace: game.streamer.worldspaceEditorID) == true
        reads.isPlayerCellLoaded = isCellLoaded(at: player)
        return reads
    }

    public func isActorFlying(_ key: ReferenceKey) -> Bool {
        dragonRidingHost.dragonFlight.phase(of: key).isFlying
    }

    public var riderLockedTarget: ReferenceKey? {
        riddenMount == nil ? nil : game.mounts.dragonOrders.lockedTarget
    }

    public var riddenMount: ReferenceKey? {
        mounts.isActive ? mounts.lastMount : nil
    }

    /// `sRide`, or `sSteal` for a theft, on an actor the player can mount, else nil.
    public func promptLabel(for key: ReferenceKey) -> String? {
        guard
            case let .mount(_, _, steals) = MountRules.decide(
                mountCandidate(key), isRiding: mounts.isActive
            )
        else { return nil }
        return steals ? mounts.settings.steal : mounts.settings.ride
    }

    /// A horse the player cannot mount now shows no prompt at all.
    public func hidesPrompt(for key: ReferenceKey) -> Bool {
        candidates.mountCandidate(key)?.hasHorseKeyword == true && promptLabel(for: key) == nil
    }

    public func run(_ commands: [MountCommand]) {
        for command in commands {
            apply(command)
        }
    }

    private func apply(_ command: MountCommand) {
        switch command {
        case let .boardPlayer(mount): boardPlayer(mount)
        case let .seatPlayer(mount, bone): game.vehicleWorld.vehicles.seat(
                .player, on: mount, bone: bone, recordsLastMount: !mounts.ridesStolenMount
            )
        case .detachPlayer:
            game.vehicleWorld.detach(.player)
            game.gameSession?.playerSeat = nil
        case let .placePlayer(feet, yaw):
            game.gameSession?.placePlayerFeet(at: feet)
            game.gameSession?.playerYaw = yaw
        case let .raiseOnPlayer(event): game.gameSession?.locomotion.raise(event)
        case let .endPair(mount): endPair(mount)
        case let .steerMount(mount, feet, yaw, tilt):
            if let tilt {
                game.streamer.actors.tiltRiddenActor(mount, to: tilt)
            }
            game.streamer.steerRiddenActor(mount, to: feet, yaw: yaw)
        case let .reportMountEvents(mount, events):
            game.actorGraphWorld.graphs.report(events, from: mount)
        case let .releaseMount(mount):
            game.streamer.releaseRiddenActor(mount)
            game.actorGraphWorld.graphs.giveBack(mount)
        case .reportTheft, .refused, .notify, .dragonBreath, .sayLine, .endMountCombat,
             .refuseDismount, .putWeaponAway, .dropRider:
            applyOutcome(command)
        }
    }

    private func boardPlayer(_ mount: ReferenceKey) {
        // A paired clip's end event from before this phase must not end it.
        if let locomotion = game.gameSession?.locomotion {
            locomotion.drainMountEvents()
        }
        let vehicles = game.vehicleWorld.vehicles
        vehicles.followClip(.player, on: mount)
        if case .mounting = mounts.phase, !mounts.ridesStolenMount {
            vehicles.resumeLastMount(mount)
        }
    }

    private func endPair(_ mount: ReferenceKey) {
        game.gameSession?.locomotion.raise(MountGraphNames.pairEnd)
        if let drive = mounts.drive, drive.mount == mount {
            drive.bridge.raise(MountGraphNames.pairEnd)
        } else {
            game.actorGraphWorld.graphs.raise(MountGraphNames.pairEnd, on: mount)
        }
    }

    /// The commands that reach crime, messages, and magic rather than the bodies.
    private func applyOutcome(_ command: MountCommand) {
        switch command {
        case let .reportTheft(mount):
            let owner = game.crime.ownershipVerdict(on: mount).owner
            game.crime.reporter?.reportHorseTheft(of: mount, owner: owner)
        case let .refused(reason):
            _ = game.messages.postNotification("Cannot mount: \(reason.rawValue).")
        case let .notify(text): _ = game.messages.postNotification(text)
        case let .dragonBreath(mount, target): dragonRiding.breathe(from: mount, at: target)
        case let .sayLine(mount, subtype):
            game.storyWorld.sayTopic(subtype, speaker: mount, lookAt: nil)
        case let .endMountCombat(mount): _ = game.combat.loop?.stopCombat(mount)
        case .refuseDismount: dismountHost.audio.playFailedSound(from: dismountHost.inventory)
        case .putWeaponAway: game.combat.melee?.setWeaponDrawn(false)
        case .dropRider: dismountHost.dropRider(.player)
        default: break
        }
    }
}

extension MountWorldAdapter: MountWorld {
    public func mountEngineEvent(_ name: String, from mount: ReferenceKey) -> String? {
        dragonRidingHost.idleWorld.idles.eventChanges(for: mount).engineEvent(name)
    }

    public func mountCandidate(_ key: ReferenceKey) -> MountCandidate? {
        candidates.mountCandidate(key)
    }

    public func takeMount(_ key: ReferenceKey, kind: MountKind, saddleBone: String)
        -> PlayerMountDriveStart?
    {
        candidates.takeMount(key, kind: kind, saddleBone: saddleBone)
    }

    public func dismountOffset(of key: ReferenceKey) -> SIMD3<Float> {
        dismountReads.dismountOffset(of: key)
    }

    public func hasRoomToGetOff(at place: SIMD3<Float>) -> Bool {
        dismountReads.hasRoomToGetOff(at: place)
    }

    public func riderTakes(_ event: String) -> Bool {
        game.gameSession?.locomotion.graph?.wouldTakeEvent(named: event) ?? false
    }

    public func playsPairedClip() -> Bool {
        game.gameSession?.playerGraph?.synchronizedMark != nil
    }

    public func placeOfRider(offFlyingMount: Bool) -> SIMD3<Float>? {
        dismountReads.placeOfRider(offFlyingMount: offFlyingMount)
    }
}

extension MountWorldAdapter: PlayerMountDriving {
    /// The horse camera looks at the horse and at no bone of it or of its rider
    /// (docs/skyrim/camera/player-camera.md#the-third-person-pivot).
    public var viewPivot: SIMD3<Float>? {
        guard
            mounts.isActive, let drive = mounts.drive, drive.kind == .horse,
            let pose = game.vehicleWorld.vehiclePose(of: drive.mount)
        else { return nil }
        let height = ActorEyeHeight.actor(
            isFirstPersonLoaded: game.gameSession?.playerFirstPersonRig != nil
        )
        return pose.position + SIMD3(0, 0, height * pose.scale)
    }

    public var isMountActive: Bool {
        mounts.isActive
    }

    public func lookPitchRange(weaponOut: Bool) -> ClosedRange<Float> {
        mounts.settings.lookPitchRange(on: mounts.drive?.kind ?? .horse, weaponOut: weaponOut)
    }

    public var sittingMaximumLookDown: Float {
        mounts.settings.sittingMaximumLookDown
    }

    public var mountKind: MountKind? {
        mounts.drive?.kind
    }

    public var mountHeading: Float? {
        mounts.drive?.heading
    }

    public var cameraOffset: SIMD3<Float>? {
        guard mounts.isActive, let drive = mounts.drive else { return nil }
        return drive.kind == .horse ? drive.cameraOffset : ThirdPersonFraming.flyingMount
    }

    public func advanceMount(
        input: CameraInput, cameraYaw: Float, weaponDrawn: Bool, world: MountStepWorld
    ) -> (motion: MountMotion, yaw: Float)? {
        if let locomotion = game.gameSession?.locomotion {
            run(mounts.handleRiderEvents(
                locomotion.drainMountEvents()
            ))
        }
        run(mounts.advance(
            input: input, cameraYaw: cameraYaw, weaponDrawn: weaponDrawn, world: world
        ))
        guard let drive = mounts.drive else { return nil }
        return (drive.motion, drive.heading)
    }
}

extension MountWorldAdapter: MountWorldPort {}

/// The mount candidate, take, dismount, and flight reads of `MountWorldAdapter`.
struct MountCandidateReads {
    let game: any MountWorldHost
    let candidateHost: any MountCandidateHost

    var flyingMounts: Set<ReferenceKey> {
        guard
            let mount = game.mounts.drive?.mount,
            MountDismountReads(game: game, candidateHost: candidateHost).race(of: mount)?
                .flags.contains(.flies) == true
        else { return [] }
        return [mount]
    }

    /// The saddle part of the race's body part data, when the loaded model has that node.
    func saddleBone(of key: ReferenceKey) -> String? {
        let records = candidateHost.actorRecords
        let race = MountDismountReads(game: game, candidateHost: candidateHost).race(of: key)
        let parts = race?.details.bodyPartData.flatMap { data in
            records?.actorValueBaselines?.resolver.flatMap {
                records?.presentationRecords?.bodyParts.resolve(data, fromPlugin: $0.pluginName)
            }
        }
        let saddle = MountGraphNames.saddleBone(
            of: (parts?.record.parts ?? []).map { ($0.nodeData?.partType, $0.nodeName) }
        )
        return game.vehicleWorld.vehicleHasBone(key, named: saddle) ? saddle : nil
    }

    func mountCandidate(_ key: ReferenceKey) -> MountCandidate? {
        CandidateCheck(game: game, candidateHost: candidateHost).mountCandidate(key)
    }

    func takeMount(_ key: ReferenceKey, kind: MountKind, saddleBone: String)
        -> PlayerMountDriveStart?
    {
        guard let hold = game.streamer.actors.takeRiddenActor(key) else { return nil }
        let loan = game.actorGraphWorld.graphs.lend(key)
        var start = PlayerMountDriveStart(
            mount: key, kind: kind, saddleBone: saddleBone, feet: hold.feetPosition,
            yaw: hold.yaw, graph: loan?.instance, pose: loan?.pose ?? SkinnedPoseBuffer(),
            configuration: candidateHost.actorRecords?.mountMovementConfiguration ?? .synthetic
        )
        start.pickEvent = { [weak idleWorld = game.idleWorld] action, facts in
            guard let idleWorld else { return facts.plainEvent(for: action) }
            return idleWorld.idles.locomotionEvent(action, for: key, facts: facts)
        }
        start.shape = bodyShape(of: key, scale: hold.scale)
        start.scale = hold.scale
        start.waterPushRace = game.streamer.actors.npcWaterPushRace?(key) ?? .normal
        if let speeds = game.streamer.actors.npcMovementSpeeds?(key) {
            start.tiltFlags = GroundTiltFlags(
                frontBack: speeds.tiltsFrontBack, leftRight: speeds.tiltsLeftRight
            )
        }
        if let tilt = game.streamer.npcTransform(for: key)?.tilt {
            start.tilt = GroundTilt(pitch: tilt.x, roll: tilt.y)
        }
        if
            let properties = MountDismountReads(game: game, candidateHost: candidateHost)
                .race(of: key)?.details.properties
        {
            start.ramp = MovementRamp(
                accelerationTime: properties.accelerationRate,
                decelerationTime: properties.decelerationRate,
                angularAccelerationTime: properties.angularAccelerationRate
            )
            start.flightRadius = properties.flightRadius * hold.scale
            if let offsets = properties.mountOffsets {
                start.cameraOffset = offsets.camera
            }
        }
        return start
    }

    /// The body the mount walks with, the same as when no one rides it.
    private func bodyShape(of key: ReferenceKey, scale: Float) -> ActorBodyShape {
        let actors = game.streamer.actors
        return ActorBodyShape(
            halfExtents: actors.npcBodyHalfExtents?(key),
            sizing: actors.npcBodySizing?(key) ?? .creature,
            scale: scale * (actors.npcHeightScale?(key) ?? 1)
        )
    }
}

extension MountWorldAdapter {
    private var dismountReads: MountDismountReads {
        MountDismountReads(game: game, candidateHost: candidateHost)
    }

    var candidates: MountCandidateReads {
        MountCandidateReads(game: game, candidateHost: candidateHost)
    }
}

extension MountCandidateReads {
    /// Checks whether an actor can be mounted.
    struct CandidateCheck {
        let game: any MountWorldHost
        let candidateHost: any MountCandidateHost
    }
}

extension MountCandidateReads.CandidateCheck {
    func mountCandidate(_ key: ReferenceKey) -> MountCandidate? {
        guard key != .player, let actor = game.actorWorld.combatActor(key: key) else {
            return nil
        }
        var candidate = MountCandidate()
        candidate.isDead = actor.isDead
        let holder = game.magicWorld.actorValueHolder(for: key)
        let hasKeyword = { (keyword: String) in
            holder.map { game.magicWorld.actorHasKeyword(keyword, on: $0) } ?? false
        }
        candidate.hasHorseKeyword = hasKeyword(ActorTypeKeyword.horse)
        candidate.isDragon = hasKeyword(ActorTypeKeyword.dragon)
        candidate.riderDrives = RiddenMountRules.riderDrives(
            hasHorseKeyword: candidate.hasHorseKeyword,
            raceFlags: MountDismountReads(game: game, candidateHost: candidateHost).race(of: key)?
                .details.properties?.behaviourFlags ?? []
        )
        candidate.isFlying = game.mounts.drive?.mount != key
            && candidateHost.dragonFlight.phase(of: key).isFlying
        candidate.isKnockedDown = candidateHost.ragdoll.knockdowns.isKnockedDown(key)
        if let rider = game.gameSession?.freeFlyCamera.position {
            candidate.distance = simd_distance(rider, actor.feet)
        }
        if !candidate.hasHorseKeyword {
            candidate.allowMountActor = allowMountActor(on: key)
            guard candidate.allowMountActor != 0 else { return candidate }
            let streamer = game.streamer
            candidate.isInDragonWorldspace = !streamer.isInterior && candidateHost.actorRecords?
                .allowsDragonMounts(inWorldspace: streamer.worldspaceEditorID) == true
        }
        candidate.saddleBone = MountCandidateReads(game: game, candidateHost: candidateHost)
            .saddleBone(of: key)
        let carried = game.vehicleWorld.vehicles.core.links
        candidate.isRidden = carried.contains { $0.key != .player && $0.value.carrier == key }
        if game.crime.ownershipVerdict(on: key).isTheft {
            candidate.ownership = .other
        }
        return candidate
    }

    private func allowMountActor(on key: ReferenceKey) -> Float {
        candidateHost.perks.modified(
            0,
            at: .allowMountActor,
            on: .player,
            subjects: { _ in PerkEvaluationSubjects(owner: .player, target: key) },
            seams: ConditionContext()
        )
    }
}
