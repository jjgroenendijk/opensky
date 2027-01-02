// An NPC that leaves the loaded area drops to the Middle-low or Low process level, which ends
// every effect it cast (docs/skyrim/magic/raising-a-corpse.md#a-raised-actor-far-from-the-player).

import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface

/// Who was loaded at the last frame.
nonisolated struct PresentActors {
    var actors: Set<ReferenceKey> = []
    /// Also the unloaded ones that still carry an effect of a loaded NPC.
    var holders: [ReferenceKey: ActorValueHolder] = [:]
}

extension MagicCoordinator.SummonCommands {
    func endEffectsOfDeparted() {
        let present = Set(coordinator.world.residentActorKeys()).subtracting([.player])
        let before = coordinator.presentActors
        guard present != before.actors else { return }
        // A corpse that gets up is dead and still holds the effect that raises it.
        var holders: [ReferenceKey: ActorValueHolder] = [.player: .player]
        for key in present {
            holders[key] = coordinator.world.actorValueHolder(for: key)
        }
        let departed = before.actors.subtracting(present)
        if !departed.isEmpty {
            let known = before.holders.merging(holders) { _, new in new }
            endEffects(castBy: departed, on: known.values.sorted { $0.key < $1.key })
            for (key, holder) in known where holders[key] == nil {
                let effects = coordinator.effects?.state(of: holder).effects ?? []
                if effects.contains(where: { $0.caster.map(present.contains) == true }) {
                    holders[key] = holder
                }
            }
        }
        coordinator.presentActors = PresentActors(actors: present, holders: holders)
    }

    /// An effect without a caster, such as an ability, counts as its holder's own.
    private func endEffects(castBy casters: Set<ReferenceKey>, on holders: [ActorValueHolder]) {
        // First, because the end of an effect reaches only the bonds of loaded actors.
        for bond in coordinator.commanded where casters.contains(bond.caster) {
            coordinator.commanded.removeAll { $0 == bond }
            send(bond)
        }
        coordinator.withEffects { runtime in
            for holder in holders {
                runtime.dispel(on: holder) { casters.contains($0.caster ?? holder.key) }
            }
        }
    }
}
