// An NPC gets on a mount: it puts its weapon away, stands on its place beside the mount, and
// both graphs play the mount clip (docs/skyrim/world/riding.md#mounting-and-dismounting).

import Foundation
import OpenSkyActorPresentation
import OpenSkyBehavior
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPlayer
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

final class RiderBoardings {
    static let swimmingEnter = "HorseEnterSwim"

    private struct Boarding {
        let mount: ReferenceKey
        let bone: String
        /// How long the clip plays, or before that, how long the graph takes no clip.
        var seconds: Float = 0
        var asksWeaponAway = false
        var playsClip = false
    }

    /// What one update of an actor beside its mount comes to.
    private enum Outcome {
        case waits
        /// The rider's graph is not ready, or takes no mount clip now.
        case stalls
        case plays
        /// No clip can play, so the rider sits at once.
        case sits
        case fails
    }

    private let game: any RiderDismountHost
    private var active: [ReferenceKey: Boarding] = [:]

    init(game: any RiderDismountHost) {
        self.game = game
    }

    func isGettingOn(_ rider: ReferenceKey) -> Bool {
        active[rider] != nil
    }

    /// Where the clip starts: the mount offset of the race, for `HorseRace` on the left side,
    /// turned 90 degrees to the right of the mount's heading.
    func place(
        on mount: ReferenceKey, at pose: ReferenceTransformOverride
    ) -> ReferenceTransformOverride {
        let offset = game.effectsWorld.race(of: mount)?.details.properties?.mountOffsets?.mount
            ?? MountRules.horseMountOffset
        return ReferenceTransformOverride(
            position: MountRules.boardingPlace(
                offset: offset, feet: pose.position, rotation: pose.rotation
            ),
            rotation: SIMD3(0, 0, pose.rotation.z + MountRules.boardingTurn)
        )
    }

    func start(
        _ rider: ReferenceKey, on mount: ReferenceKey, bone: String, from place: SIMD3<Float>
    ) {
        if let pose = game.streamer.npcTransform(for: rider) {
            game.streamer.placeStandingActor(rider, at: ReferenceTransformOverride(
                position: place, rotation: pose.rotation, scale: pose.scale
            ))
        }
        active[rider] = Boarding(mount: mount, bone: bone)
        if !game.actorGraphWorld.canRunGraph(rider) {
            finish(rider)
        }
    }

    /// Runs before the graphs' step, as the dismounts do.
    func advance(by delta: Float) {
        guard delta > 0 else { return }
        for rider in active.keys.sorted() {
            guard let boarding = active[rider] else { continue }
            guard !isDead(rider), game.actorGraphWorld.canRunGraph(rider) else {
                active[rider] = nil
                continue
            }
            if boarding.playsClip {
                advanceClip(boarding, of: rider, by: delta)
            } else {
                advanceStart(boarding, of: rider, by: delta)
            }
        }
    }

    private func advanceClip(_ boarding: Boarding, of rider: ReferenceKey, by delta: Float) {
        guard game.vehicles.core.mounts[rider] == boarding.mount, !isDead(boarding.mount) else {
            active[rider] = nil
            return
        }
        active[rider]?.seconds += delta
        if boarding.seconds + delta >= RiderDismounts.clipLimit {
            finish(rider)
        }
    }

    private func advanceStart(_ boarding: Boarding, of rider: ReferenceKey, by delta: Float) {
        switch startClip(boarding, by: rider) {
        case .waits: active[rider]?.seconds = 0
        case .stalls:
            active[rider]?.seconds += delta
            guard boarding.seconds + delta >= RiderDismounts.markLimit else { return }
            if game.actorGraphWorld.graphs.isStarting(rider) {
                finish(rider)
            } else {
                active[rider] = nil
            }
        case .plays:
            active[rider]?.playsClip = true
            active[rider]?.seconds = 0
        case .sits: finish(rider)
        case .fails: active[rider] = nil
        }
    }

    /// The rider sits 0.2 s before the clip ends.
    func handle(event: String, from actor: ReferenceKey) {
        guard
            active[actor]?.playsClip == true,
            event.caseInsensitiveCompare(MountGraphNames.pairedStop) == .orderedSame
        else { return }
        finish(actor)
    }

    /// The rider stays off, or leaves the link of the clip to the caller.
    func cancel(_ rider: ReferenceKey) {
        active[rider] = nil
    }

    func reset() {
        active = [:]
    }

    private func isDead(_ actor: ReferenceKey) -> Bool {
        game.actorWorld.combatActor(key: actor)?.isDead == true
    }

    /// Starts the clip once the weapon is away. Beside a dead mount the rider only stands.
    private func startClip(_ boarding: Boarding, by rider: ReferenceKey) -> Outcome {
        let mount = boarding.mount
        guard !game.vehicles.core.mounts.values.contains(mount) else { return .fails }
        guard !isDead(mount) else { return .waits }
        guard let pose = game.streamer.npcTransform(for: mount) else { return .sits }
        return startClip(boarding, by: rider, from: place(on: mount, at: pose))
    }

    private func startClip(
        _ boarding: Boarding, by rider: ReferenceKey, from place: ReferenceTransformOverride
    ) -> Outcome {
        let graphs = game.actorGraphWorld.graphs
        let mount = boarding.mount
        guard !graphs.isStarting(rider) else { return .stalls }
        guard !putsWeaponAway(rider, wasAsked: boarding.asksWeaponAway) else { return .waits }
        let isSwimming = game.streamer.actors.npcMovement.isSwimming(mount)
        let event = isSwimming ? Self.swimmingEnter : MountGraphEvents.horse.riderEnter
        guard graphs.wouldTake(event, on: rider) else { return .stalls }
        _ = game.streamer.stopActor(mount)
        game.streamer.placeStandingActor(rider, at: place)
        guard game.idleWorld.idles.startPair(event, lead: rider, partner: mount) else {
            return .fails
        }
        game.vehicles.followClip(rider, on: mount)
        return .plays
    }

    /// True while the weapon is on its way out or back. A graph that refuses is asked again at
    /// the next update, and one without a weapon out takes no such event.
    private func putsWeaponAway(_ rider: ReferenceKey, wasAsked: Bool) -> Bool {
        let graphs = game.actorGraphWorld.graphs
        let moves = [CombatGraphNames.isUnequipping, CombatGraphNames.isEquipping].contains {
            graphs.variable(named: $0, on: rider)?.boolValue == true
        }
        guard !moves else { return true }
        let event = CombatGraphNames.unequip
        if wasAsked, graphs.handled(event, on: rider) != false {
            return graphs.handled(event, on: rider) == nil
        }
        guard graphs.wouldTake(event, on: rider) else { return false }
        active[rider]?.asksWeaponAway = graphs.raise(event, on: rider)
        return true
    }

    private func finish(_ rider: ReferenceKey) {
        guard let boarding = active.removeValue(forKey: rider), game.vehicles.seat(
            rider,
            on: boarding.mount,
            bone: boarding.bone
        ) else { return }
        _ = game.streamer.stopActor(rider)
        game.npcAnimation.ride(rider, on: boarding.mount)
    }
}
