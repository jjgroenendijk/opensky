// The Death & Ragdoll readout and the corpse search. The readout trigger goes
// through the same `RagdollRuntime.trigger(_:)` a death reaches, so a forced
// verifies that route rather than adding a second one.

import OpenSkyActorsInterface
import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkyWorldState
import simd

extension RagdollCoordinator {
    var ragdollStatsSnapshot: RagdollStatsSnapshot {
        runtime?.world.statsSnapshot ?? RagdollStatsSnapshot()
    }

    /// False without a runtime, without a selected actor, or when its
    /// skeleton carries no bodies.
    @discardableResult
    func triggerRagdoll() -> Bool {
        guard let runtime, let key = world.selectedRagdollActor else { return false }
        return runtime.trigger(key)
    }

    func setRagdollFrozen(_ frozen: Bool) {
        runtime?.isFrozen = frozen
    }

    func setRagdollSelfCollision(_ enabled: Bool) {
        runtime?.isSelfCollisionEnabled = enabled
    }

    /// The deaths stand; only the simulated bodies go.
    func clearRagdolls() -> [RagdollCommand] {
        runtime?.reset()
        hasPublishedPoses = false
        return [.publishPoses([:])]
    }

    /// Nominates `key`'s body for the container menu, as an ash pile's activation does.
    /// - Returns: true when the body was nominated.
    @discardableResult
    public func searchCorpse(_ key: ReferenceKey) -> Bool {
        guard world.searchCorpse(key) else { return false }
        runtime?.noteLooted(key)
        return true
    }

    /// The container menu opened or closed on `key`: a dead actor plays its race's loot
    /// sound. A living actor, such as a follower's trade, plays none.
    public func containerMenu(on key: ReferenceKey, closing: Bool) {
        guard store.component(ActorDeathState.self, for: key)?.isDead == true else { return }
        world.playLootSound(of: key, closing: closing)
    }

    /// Opens the container menu over the nearest corpse. Nearest, not the
    /// crosshair target, because an ACHR carries no `PlacedInteraction`.
    /// - Returns: true when a corpse was nominated.
    @discardableResult
    public func searchNearestCorpse() -> Bool {
        guard
            let runtime,
            let feet = world.playerFeetPosition,
            let nearest = world.ragdollResidents
                .filter({ runtime.opensAsCorpse($0.key) })
                .min(by: { first, second in
                    simd_length_squared(first.position - feet)
                        < simd_length_squared(second.position - feet)
                }),
            world.searchCorpse(nearest.key)
        else { return false }
        runtime.noteLooted(nearest.key)
        return true
    }
}
