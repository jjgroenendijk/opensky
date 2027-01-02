// A corpse that a Reanimate effect raises: it lies until its graph takes the get-up, plays
// the reanimate clip while the ragdoll pose fades out, and counts as dead until the clip's
// `GetUpEnd` (docs/skyrim/magic/raising-a-corpse.md).

import OpenSkyActorsInterface
import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkyWorldState

/// One corpse on its way up.
struct CorpseRise {
    /// How long the reanimate clip lasts. A clip that ends without `GetUpEnd` ends the rise.
    static let clipSeconds: Float = 5.83

    /// Seconds since the clip started; nil while the graph has not taken the get-up.
    var elapsed: Float?
    let risen: () -> Void
}

extension RagdollCoordinator {
    /// Raises the corpse `key` with its get-up clip and calls `risen` when it may live. False
    /// when nothing can play the clip, so the caller lets it live at once.
    public func raiseCorpse(_ key: ReferenceKey, risen: @escaping () -> Void) -> Bool {
        guard
            let runtime, runtime.isDead(key), corpseRises[key] == nil,
            world.ragdollPose(of: key) != nil
        else { return false }
        if let saved = store.component(SavedCorpseRise.self, for: key) {
            // The clip is in the saved graph, so the body follows it and is no ragdoll.
            store.reset(.savedCorpseRise, for: key)
            corpseRises[key] = CorpseRise(elapsed: saved.elapsed, risen: risen)
            return true
        }
        guard
            runtime.world.isRagdolling(key) || runtime.activate(key, instant: true)
        else { return false }
        corpseRises[key] = CorpseRise(risen: risen)
        return true
    }

    /// Runs just before the snapshot of a save. A corpse of a loaded save that has not come near
    /// yet keeps its own time.
    public func storeCorpseRises() {
        for (key, rise) in corpseRises.sorted(by: { $0.key < $1.key }) {
            store.reset(.savedCorpseRise, for: key)
            if let elapsed = rise.elapsed {
                store.set(SavedCorpseRise(elapsed: elapsed), for: key)
            }
        }
    }

    public func isRising(_ key: ReferenceKey) -> Bool {
        corpseRises[key] != nil
    }

    /// The end of the clip, or a body with no graph to play it: the actor may live.
    /// The `GetUpEnd` of any get-up also ends the actor's knock state.
    public func finishRise(of key: ReferenceKey) {
        guard let rise = corpseRises.removeValue(forKey: key) else {
            return knockdowns.endGetUp(of: key)
        }
        store.reset(.savedCorpseRise, for: key)
        knockdowns.clearState(of: key)
        rise.risen()
    }

    /// The effect ended before the corpse stood: it falls again and stays dead.
    public func cancelRise(of key: ReferenceKey) {
        store.reset(.savedCorpseRise, for: key)
        guard corpseRises.removeValue(forKey: key) != nil else { return }
        knockdowns.remove(key)
        queuedKnockdownCommands.append(.endKnockdown(key))
        runtime?.startFall(of: key, isInstant: true)
    }

    /// Drops every rise without letting its corpse live.
    func forgetRises() {
        for key in corpseRises.keys {
            knockdowns.remove(key)
            knockdowns.clearState(of: key)
        }
        corpseRises = [:]
    }

    /// Starts the clip of each waiting corpse once its graph takes it, and ends each rise
    /// whose clip is over or whose body unloaded.
    func advanceCorpseRises(delta: Float, runtime: RagdollRuntime) {
        let loaded = corpseRises.isEmpty ? [] : Set(world.ragdollResidents.map(\.key))
        for (key, rise) in corpseRises.sorted(by: { $0.key < $1.key }) {
            if let elapsed = rise.elapsed {
                let now = elapsed + max(delta, 0)
                corpseRises[key]?.elapsed = now
                if now >= CorpseRise.clipSeconds || !loaded.contains(key) {
                    finishRise(of: key)
                }
                continue
            }
            guard loaded.contains(key), let instance = runtime.world.instance(for: key) else {
                finishRise(of: key)
                continue
            }
            let place = Self.standingPlace(over: instance)
            switch world.startCorpseRise(key, feet: place.feet, yaw: place.yaw) {
            case .waiting: continue
            case .unavailable: finishRise(of: key)
            case .playing:
                corpseRises[key]?.elapsed = 0
                knockdowns.startGettingUp(key)
            }
        }
    }
}
