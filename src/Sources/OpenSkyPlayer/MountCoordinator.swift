// The shell of the riding rules in `MountRules`: mounts and dismounts the player, runs
// the paired clips on both graphs, and steps the mount drive. It returns commands; the
// app applies them to the vehicles, the streamer, and crime. See docs/skyrim/world/riding.md.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyRenderCore
import OpenSkyRendering
public import OpenSkyWorldInterface
import simd

/// What the mount coordinator reads from the session.
@MainActor
public protocol MountWorld: AnyObject {
    /// What the world says about one actor, or nil when it is not loaded.
    func mountCandidate(_ key: ReferenceKey) -> MountCandidate?
    /// Takes the actor from its packages and its graph runner, for the drive.
    func takeMount(_ key: ReferenceKey, kind: MountKind, saddleBone: String)
        -> PlayerMountDriveStart?
    /// The race's mount offset plus its dismount offset, in the mount's frame: x right,
    /// y forward, z up.
    func dismountOffset(of key: ReferenceKey) -> SIMD3<Float>
    /// Whether the player's body fits with its feet at `place`, with a free way to it.
    func hasRoomToGetOff(at place: SIMD3<Float>) -> Bool
    /// Whether the player's graph starts a clip on `event` now.
    func riderTakes(_ event: String) -> Bool
    /// The feet of a rider that gets off where its body is now; nil without a body.
    func placeOfRider(offFlyingMount: Bool) -> SIMD3<Float>?
    /// The actors in lock range of a ridden dragon, in the order the lock takes them.
    func lockCandidates() -> [ReferenceKey]
    /// Whether a ridden dragon's rider can lock this actor now.
    func canLock(_ key: ReferenceKey) -> Bool
    /// Whether the player's graph plays its half of a paired clip, the blend out included.
    func playsPairedClip() -> Bool
    /// `Game.SetAllowFlyingMountLandingRequests`; true until a script says otherwise.
    func allowsFlyingMountLandingRequests() -> Bool
    /// Where a living, loaded actor stands; nil once it is dead or gone, and for the
    /// player and the mount.
    func livingActorFeet(_ key: ReferenceKey) -> SIMD3<Float>?
    /// The ridden mount may start combat: race flags 2 `0x10`, and the player is not
    /// getting off.
    func riddenMountMayStartCombat() -> Bool
    /// The living actors in lock range that fight the player or the mount, nearest first.
    func enemyCandidates() -> [ReferenceKey]
    /// The vanilla event a mount's graph event stands for in the response files; nil when
    /// it asks for nothing.
    func mountEngineEvent(_ name: String, from mount: ReferenceKey) -> String?
    /// What a ridden dragon's travel point reads; nil in a world without a player.
    func riddenTravelReads() -> RiddenTravelReads?
    /// Whether the cell that holds `point` is loaded.
    func isCellLoaded(at point: SIMD3<Float>) -> Bool
    /// `GetIsFlying` of an actor.
    func isActorFlying(_ key: ReferenceKey) -> Bool
}

extension MountWorld {
    public func riddenTravelReads() -> RiddenTravelReads? {
        nil
    }

    /// A graph that starts every clip, as in a test world.
    public func riderTakes(_: String) -> Bool {
        true
    }

    public func placeOfRider(offFlyingMount _: Bool) -> SIMD3<Float>? {
        nil
    }

    /// No lock and no clip, as in a test world.
    public func canLock(_: ReferenceKey) -> Bool {
        false
    }

    public func playsPairedClip() -> Bool {
        false
    }

    /// No combat start and no enemies, as in a test world.
    public func riddenMountMayStartCombat() -> Bool {
        false
    }

    public func enemyCandidates() -> [ReferenceKey] {
        []
    }
}

@MainActor
public final class MountCoordinator {
    public internal(set) var drive: PlayerMountDrive?
    public internal(set) var phase = MountPhase.none
    /// The last actor the player mounted, kept after the dismount.
    public internal(set) var lastMount: ReferenceKey?
    /// The ridden mount is somebody else's, so it never becomes the player's last ridden horse.
    public internal(set) var ridesStolenMount = false
    /// What the rider asked of a ridden dragon.
    public internal(set) var dragonOrders = RiddenDragonOrders()
    /// Draws the radius of each lap round the orbit marker.
    var dragonRandom = SplitMix64(seed: 0x5249_4445_5253)
    /// Off: a flying mount's lock holds only while Jump is held.
    public var lockIsToggle = true
    public let settings: MountSettings
    public let flightSettings: DragonFlightSettings
    weak let world: (any MountWorld)?
    /// The rider's weapon was out in the last step.
    private var isWeaponOut = false
    /// The dismount clip starts once the weapon is away.
    private var waitsForWeapon = false
    /// The seconds since the rider began to get on or off.
    private var seatChangeSeconds: Float = 0
    /// The mount or dismount clip both graphs play, until the player's half has stopped.
    private var pair: (mount: ReferenceKey, hasPlayed: Bool)?

    public init(
        world: any MountWorld, settings: MountSettings = .vanilla,
        flightSettings: DragonFlightSettings = .standard
    ) {
        self.world = world
        self.settings = settings
        self.flightSettings = flightSettings
    }

    /// A mount is under the player, in any phase.
    public var isActive: Bool {
        drive != nil
    }

    /// The player and its mount cannot die while the player gets on or off
    /// (docs/skyrim/world/mount-death.md).
    public func holdsDeath(of key: ReferenceKey) -> Bool {
        guard let drive, key == .player || key == drive.mount else { return false }
        return phase.isChangingSeat && seatChangeSeconds < MountRules.phaseTimeout
    }

    /// Ends the ride at once, for a new or a loaded game, and names the mount that was ridden.
    /// No command follows, because the world state the ride belonged to is gone.
    public func reset() -> ReferenceKey? {
        let ridden = drive?.mount
        drive = nil
        phase = .none
        lastMount = nil
        ridesStolenMount = false
        dragonOrders = RiddenDragonOrders()
        waitsForWeapon = false
        pair = nil
        return ridden
    }

    /// Mounts `key`. A horse somebody else owns is stolen with no question first, and the theft
    /// is reported as the clip starts.
    @discardableResult
    public func mount(_ key: ReferenceKey) -> [MountCommand] {
        let decision = MountRules.decide(world?.mountCandidate(key), isRiding: isActive)
        switch decision {
        case let .refuse(reason):
            return [.refused(reason)]
        case let .mount(kind, saddle, steals):
            guard let start = world?.takeMount(key, kind: kind, saddleBone: saddle) else {
                return [.refused(.notLoaded)]
            }
            let drive = PlayerMountDrive(start)
            drive.settings = settings
            drive.flightSettings = flightSettings
            drive.flightSettings.flightRadius = start.flightRadius
            dragonOrders = RiddenDragonOrders()
            let lastPair = endPair()
            drive.bridge.raise(kind.events.mountEnter)
            pair = (key, false)
            self.drive = drive
            lastMount = key
            ridesStolenMount = steals
            waitsForWeapon = false
            seatChangeSeconds = 0
            phase = .mounting(elapsed: 0)
            return lastPair + [.boardPlayer(key), .raiseOnPlayer(kind.events.riderEnter)]
                + (steals ? [.reportTheft(key)] : [])
        }
    }

    /// Starts the dismount where the player has room for it. Only a seated rider dismounts; on
    /// a dragon in the air the same key orders the landing or calls it off.
    public func dismount() -> [MountCommand] {
        guard let drive, phase == .riding else { return [] }
        if drive.flight?.phase.isFlying == true {
            return orderLanding(drive)
        }
        guard !drive.isInAir else { return [] }
        guard hasRoomToGetOff(drive) else { return [.refuseDismount] }
        return beginDismount(drive)
    }

    func hasRoomToGetOff(_ drive: PlayerMountDrive) -> Bool {
        guard let world else { return true }
        let pose = drive.transform
        return world.hasRoomToGetOff(at: MountRules.dismountPlace(
            offset: world.dismountOffset(of: drive.mount), feet: pose.feet, yaw: pose.yaw,
            tilt: drive.tilt
        ))
    }

    /// Puts a drawn weapon away first; the clip starts after that.
    func beginDismount(_ drive: PlayerMountDrive) -> [MountCommand] {
        drive.isSteerable = false
        seatChangeSeconds = 0
        phase = .dismounting(elapsed: 0)
        waitsForWeapon = isWeaponOut
        return waitsForWeapon ? [.putWeaponAway] : startDismountClip(drive)
    }

    /// Plays the clip on both graphs, or takes the rider off at once when it cannot start.
    private func startDismountClip(_ drive: PlayerMountDrive) -> [MountCommand] {
        guard world?.riderTakes(drive.kind.events.riderExit) ?? true else {
            return finishDismount()
        }
        let lastPair = endPair()
        drive.bridge.raise(drive.kind.events.mountExit)
        pair = (drive.mount, false)
        return lastPair
            + [.boardPlayer(drive.mount), .raiseOnPlayer(drive.kind.events.riderExit)]
    }

    /// Reads the events the player's graph fired: they end the mount and the dismount.
    public func handleRiderEvents(_ names: [String]) -> [MountCommand] {
        guard let drive else { return [] }
        let events = drive.kind.events
        var commands: [MountCommand] = []
        for name in names {
            if case .mounting = phase, Self.matches(name, MountGraphNames.pairedStop) {
                commands += finishMount()
            } else if case .dismounting = phase, Self.matches(name, events.riderExitDone) {
                commands += finishDismount()
            }
        }
        return commands
    }

    /// Steps the mount by one input frame. A phase whose end event never came ends on its time
    /// limit; a mount that died or unloaded drops the rider.
    public func advance(
        input: CameraInput, cameraYaw: Float, weaponDrawn: Bool, world stepWorld: MountStepWorld
    ) -> [MountCommand] {
        guard let drive else { return [] }
        isWeaponOut = weaponDrawn
        guard let candidate = world?.mountCandidate(drive.mount) else { return finishDismount() }
        guard !candidate.isDead else { return finishDismount() + [.dropRider] }
        if phase == .riding, drive.kind == .dragon {
            return advanceDragon(drive, input: input, world: stepWorld)
        }
        let events = drive.advance(
            input: input, cameraYaw: cameraYaw, weaponDrawn: weaponDrawn, world: stepWorld
        )
        let pose = drive.transform
        var commands: [MountCommand] = [
            .steerMount(
                drive.mount, feet: pose.feet, yaw: pose.yaw,
                tilt: SIMD2(drive.tilt.pitch, drive.tilt.roll)
            ),
            .reportMountEvents(drive.mount, events)
        ]
        let step = max(input.dt, 0)
        seatChangeSeconds += step
        switch phase {
        case let .mounting(elapsed):
            phase = .mounting(elapsed: elapsed + step)
            if elapsed + step >= MountRules.phaseTimeout {
                commands += finishMount()
            }
        case let .dismounting(elapsed):
            commands += advanceDismount(drive, elapsed: elapsed + step)
        case .none, .riding:
            break
        }
        return commands
    }

    private func advanceDismount(_ drive: PlayerMountDrive, elapsed: Float) -> [MountCommand] {
        phase = .dismounting(elapsed: elapsed)
        if waitsForWeapon, !isWeaponOut {
            waitsForWeapon = false
            phase = .dismounting(elapsed: 0)
            return startDismountClip(drive)
        }
        let limit = waitsForWeapon ? MountRules.dismountStartTimeout : MountRules.dismountTimeout
        return elapsed >= limit ? finishDismount() : []
    }

    private func finishMount() -> [MountCommand] {
        guard let drive else { return [] }
        phase = .riding
        drive.isSteerable = true
        startDragonOrders(drive)
        return [.seatPlayer(drive.mount, bone: drive.saddleBone)]
    }

    /// Ends the pair once the player's half of the clip has stopped, after its blend out
    /// (docs/skyrim/animation/paired-animations.md#ending-a-pair). Runs each frame, also after
    /// the ride.
    public func advancePair() -> [MountCommand] {
        guard let pair else { return [] }
        if world?.playsPairedClip() == true {
            self.pair?.hasPlayed = true
            return []
        }
        // A clip that never started ends with the phase that waited for it.
        return pair.hasPlayed || !phase.isChangingSeat ? endPair() : []
    }

    private func endPair() -> [MountCommand] {
        guard let mount = pair?.mount else { return [] }
        pair = nil
        return [.endPair(mount)]
    }

    /// The travel point and the orbit marker start where the player gets on.
    func startDragonOrders(_ drive: PlayerMountDrive) {
        dragonOrders = RiddenDragonOrders()
        dragonOrders.orbitMarker = drive.transform.feet
        dragonOrders.travel = RiddenDragonTravel(at: drive.transform.feet)
        drawCircleRadius()
    }

    /// A knockdown or a paralysis takes the player off with no clip and no test for a free place.
    public func fallOff() -> [MountCommand] {
        finishDismount()
    }

    private func finishDismount() -> [MountCommand] {
        guard let drive else { return [] }
        let pose = drive.transform
        let feet = world?.placeOfRider(offFlyingMount: drive.kind == .dragon) ?? pose.feet
        self.drive = nil
        phase = .none
        dragonOrders = RiddenDragonOrders()
        let place = MountCommand.placePlayer(feet: feet, yaw: pose.yaw)
        return [
            .detachPlayer,
            place,
            .releaseMount(drive.mount)
        ]
    }

    private static func matches(_ name: String, _ wanted: String) -> Bool {
        name.caseInsensitiveCompare(wanted) == .orderedSame
    }
}
