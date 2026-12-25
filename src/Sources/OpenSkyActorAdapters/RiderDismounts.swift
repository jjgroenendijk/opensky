// An NPC gets off its mount: its graph plays the dismount clip with the mount's, and the
// clip's exit event puts it on the ground (docs/skyrim/world/riding.md#an-npc-gets-off).

import Foundation
import OpenSkyActorPresentation
import OpenSkyBehavior
import OpenSkyCombatInterface
public import OpenSkyFormatsESM
public import OpenSkySessionInterface
import OpenSkyWorldInterface

/// What `RiderDismounts` reads from the session.
@MainActor
public protocol RiderDismountHost: MountDismountHost {
    var actorGraphWorld: any ActorGraphWorldPort { get }
    var actorWorld: any ActorWorldPort { get }
    var idleWorld: any IdleWorldPort { get }
    var npcAnimation: any NPCAnimationPort { get }
    var streamer: any CellStreamerPort { get }
    var vehicles: any VehiclePort { get }
}

final class RiderDismounts {
    /// How long an actor counts as getting off, and how long its clip may run without the exit
    /// event (docs/skyrim/world/riding.md#time-limits).
    static let markLimit: Float = 8
    static let clipLimit: Float = 15
    /// Puts the graph of a rider in its riding state without the mount clip.
    static let ridesEvent = "HorseEnterInstant"
    static let swimmingExit = "HorseExitSwim"

    private struct Dismount {
        let mount: ReferenceKey
        var seconds: Float = 0
        var askedToRide = false
        var playsClip = false
    }

    private let game: any RiderDismountHost
    private var active: [ReferenceKey: Dismount] = [:]

    init(game: any RiderDismountHost) {
        self.game = game
    }

    func synchronizedMark(of actor: ReferenceKey) -> BehaviorSynchronizedMark? {
        game.actorGraphWorld.graphInstance(of: actor)?.synchronizedMark
    }

    func isGettingOff(_ rider: ReferenceKey) -> Bool {
        active[rider].map { $0.seconds < Self.markLimit } ?? false
    }

    /// Nil when the actor rides nothing, or is getting off already.
    func start(_ rider: ReferenceKey, atOnce: Bool) -> [VehicleCommand]? {
        guard let mount = game.vehicles.core.mounts[rider] else { return nil }
        guard !atOnce else { return finish(rider) }
        guard !isGettingOff(rider) else { return nil }
        _ = game.streamer.stopActor(mount)
        active[rider] = Dismount(mount: mount)
        return game.actorGraphWorld.canRunGraph(rider) ? [] : finish(rider)
    }

    /// Runs before the graphs' step, which plays the clip's first frame in the same frame that
    /// moves the rider from the saddle to where the clip starts it.
    func advance(by delta: Float) -> [VehicleCommand] {
        guard delta > 0 else { return [] }
        var commands = ridersOfTheDead()
        for rider in active.keys.sorted() {
            guard var dismount = active[rider] else { continue }
            guard game.vehicles.core.mounts[rider] == dismount.mount else {
                active[rider] = nil
                continue
            }
            dismount.seconds += delta
            guard
                !isDead(rider), dismount.seconds < Self.clipLimit,
                dismount.playsClip || play(&dismount, by: rider)
            else {
                commands += finish(rider)
                continue
            }
            active[rider] = dismount
        }
        return commands
    }

    /// A rider whose mount died is off at once and falls, unless it is dead too.
    private func ridersOfTheDead() -> [VehicleCommand] {
        let riders = game.vehicles.core.mounts.filter { $0.key != .player && isDead($0.value) }
        return riders.keys.sorted().flatMap { rider in
            finish(rider) + (isDead(rider) ? [] : [.riderDrops(rider)])
        }
    }

    private func isDead(_ actor: ReferenceKey) -> Bool {
        game.actorWorld.combatActor(key: actor)?.isDead == true
    }

    func drop(_ rider: ReferenceKey) {
        game.dropRider(rider)
    }

    func handle(event: String, from actor: ReferenceKey) -> [VehicleCommand] {
        let done = MountGraphEvents.horse.riderExitDone
        guard
            active[actor]?.playsClip == true,
            event.caseInsensitiveCompare(done) == .orderedSame
        else { return [] }
        return finish(actor)
    }

    func reset() {
        active = [:]
    }

    /// Starts the clip once the rider's graph runs and rides. False when it cannot start.
    private func play(_ dismount: inout Dismount, by rider: ReferenceKey) -> Bool {
        let graphs = game.actorGraphWorld.graphs
        guard !graphs.isStarting(rider) else { return true }
        let isSwimming = game.streamer.actors.npcMovement.isSwimming(dismount.mount)
        let event = isSwimming ? Self.swimmingExit : MountGraphEvents.horse.riderExit
        guard graphs.wouldTake(event, on: rider) else {
            if !dismount.askedToRide {
                dismount.askedToRide = true
                return graphs.raise(Self.ridesEvent, on: rider)
            }
            return true
        }
        guard game.idleWorld.idles.startPair(event, lead: rider, partner: dismount.mount) else {
            return false
        }
        game.vehicles.followClip(rider, on: dismount.mount)
        game.npcAnimation.dismount(rider)
        dismount.playsClip = true
        return true
    }

    private func finish(_ rider: ReferenceKey) -> [VehicleCommand] {
        active[rider] = nil
        game.npcAnimation.dismount(rider)
        return game.vehicles.getOff(rider)
    }
}
