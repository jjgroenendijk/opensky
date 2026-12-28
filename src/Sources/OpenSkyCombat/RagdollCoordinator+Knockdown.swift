// A living actor knocked down: its ragdoll falls, it lies until it is still or its time is
// out, then it stands where its pelvis lies and the ragdoll pose fades into the get-up
// clip (docs/skyrim/physics/ragdoll.md#knockdown). A paralysed actor falls the same way with
// no push, and lies until the paralysis ends.

import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyPhysics
import simd

extension RagdollCoordinator {
    /// The get-up blend when the graph runs no `hkbGetUpModifier`; OpenSky's value.
    static let fallbackGetUpDuration: Float = 1
    static let pelvisBone = "NPC Pelvis [Pelv]"
    static let neckBone = "NPC Neck [Neck]"

    /// Knocks a living actor down: every body of its ragdoll takes `magnitude` Havok metres a
    /// second away from `source`, by `KnockdownPush.weight(ofBone:)`. It lies for at most
    /// `downTime` seconds. False when it cannot ragdoll.
    @discardableResult
    public func knockDown(
        _ key: ReferenceKey, from source: SIMD3<Float>, magnitude: Float, downTime: Float
    ) -> Bool {
        guard
            let runtime, isUp(key, runtime: runtime), magnitude.isFinite, magnitude != 0
        else { return false }
        let wasDown = knockdowns.isKnockedDown(key)
        if !wasDown {
            world.leaveMount(key)
        }
        let speed = magnitude * NIFCollisionModel.havokToEngineScale
        guard runtime.knock(key, awayFrom: source, speed: speed, weight: KnockdownPush.weight)
        else { return false }
        knockdowns.knockDown(key, downTime: downTime)
        if !wasDown {
            queuedKnockdownCommands.append(.enterKnockdown(key))
        }
        return true
    }

    /// A living actor falls from its pose with no push, as the rider of a mount that dies
    /// (docs/skyrim/world/riding.md#off-at-once). False when it lies already or cannot ragdoll.
    @discardableResult
    public func collapse(_ key: ReferenceKey, downTime: Float) -> Bool {
        guard
            let runtime, isUp(key, runtime: runtime), !knockdowns.isKnockedDown(key),
            runtime.activate(key, instant: false)
        else { return false }
        knockdowns.knockDown(key, downTime: downTime)
        queuedKnockdownCommands.append(.enterKnockdown(key))
        return true
    }

    /// Every living paralysed actor that stands or is getting up falls from its pose, with
    /// no push. One that already lies stays as it is. An actor held by Grab Actor hangs.
    private func dropParalysed(runtime: RagdollRuntime) {
        let actors = [.player] + world.ragdollResidents.map(\.key)
        for key in actors where world.isParalysed(key) && !world.isGrabbed(key) {
            guard [.standing, .gettingUp].contains(knockdowns.knockedState(of: key)), isUp(
                key,
                runtime: runtime
            ) else { continue }
            runtime.removeRagdoll(key)
            world.leaveMount(key)
            guard runtime.activate(key, instant: false) else { continue }
            // No time and no wait for a still body: it gets up once nothing holds it.
            knockdowns.knockDown(key, downTime: 0, isParalysis: true)
            queuedKnockdownCommands.append(.enterKnockdown(key))
        }
    }

    func advanceKnockdowns(delta: Float, runtime: RagdollRuntime) -> [RagdollCommand] {
        advanceKnockedStates(runtime: runtime)
        dropParalysed(runtime: runtime)
        var commands = queuedKnockdownCommands
        queuedKnockdownCommands = []
        for key in knockdowns.phases.keys.sorted()
            where !(isUp(key, runtime: runtime) || isRising(key))
            || !runtime.world.isRagdolling(key)
        {
            knockdowns.remove(key)
            commands.append(.endKnockdown(key))
        }
        let step = knockdowns.advance(
            by: delta,
            getUpDuration: { self.world.getUpDuration(of: $0) ?? Self.fallbackGetUpDuration },
            isStill: { runtime.world.instance(for: $0)?.isStillEnoughToGetUp ?? true },
            isHeld: { self.world.isParalysed($0) || self.world.isGrabbed($0) }
        )
        for key in step.gettingUp {
            guard let instance = runtime.world.instance(for: key) else { continue }
            commands.append(Self.getUp(key, from: instance))
        }
        for key in step.stood {
            runtime.removeRagdoll(key)
            commands.append(.endKnockdown(key))
            // A graph that runs no get-up sends no `GetUpEnd` either.
            if world.getUpDuration(of: key) == nil {
                knockdowns.endGetUp(of: key)
            }
        }
        return commands + takeStood()
    }

    /// Who is up since the last step, however its knock state ended.
    private func takeStood() -> [RagdollCommand] {
        let lying = Set(knockdowns.states.keys)
        defer { fallenActors = lying }
        return fallenActors.subtracting(lying).sorted().map(RagdollCommand.stands)
    }

    private func advanceKnockedStates(runtime: RagdollRuntime) {
        guard !knockdowns.states.isEmpty else { return }
        let loaded = Set(world.ragdollResidents.map(\.key))
        knockdowns.advanceStates(
            isLoaded: { $0 == .player || loaded.contains($0) },
            isDead: { $0 == .player ? playerDeath.isDead : runtime.isDead($0) }
        )
    }

    /// Alive and not kneeling in bleedout, so a knock can put it on the ground.
    private func isUp(_ key: ReferenceKey, runtime: RagdollRuntime) -> Bool {
        guard key == .player else { return !runtime.isDead(key) && !bleedout.contains(key) }
        return !playerDeath.isDead && !playerDeath.isBleedingOut
    }

    /// Where the actor stands to get up: over its pelvis, on its lowest bone, facing from
    /// the pelvis to the neck.
    static func getUp(_ key: ReferenceKey, from instance: RagdollInstance) -> RagdollCommand {
        let place = standingPlace(over: instance)
        return .getUp(key, feet: place.feet, yaw: place.yaw)
    }

    static func standingPlace(
        over instance: RagdollInstance
    ) -> (feet: SIMD3<Float>, yaw: Float?) {
        let pelvis = instance.position(ofBone: pelvisBone) ?? instance.rootPose?.position ?? .zero
        let ground = instance.lowestBoneHeight ?? pelvis.z
        let yaw = instance.position(ofBone: neckBone)
            .flatMap { KnockdownPush.getUpYaw(pelvis: pelvis, neck: $0) }
        return (SIMD3(pelvis.x, pelvis.y, ground), yaw)
    }
}
