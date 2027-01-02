// The bonds between casters and their actors after a load
// (docs/skyrim/magic/raising-a-corpse.md).

import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyWorldState

extension MagicCoordinator.SummonCommands {
    /// Takes over the bonds of a load. An actor whose effect no longer runs goes at once.
    func restoreBonds() {
        coordinator.summonPortals = []
        coordinator.arrivalClips = SummonArrivalClips()
        coordinator.fadingSummons = []
        coordinator.commanded = []
        coordinator.takenSouls = []
        coordinator.presentActors = PresentActors()
        let store = coordinator.effects?.store
        let bonds = coordinator.world.savedBonds()
            .sorted { ($0.sequence, $0.actor) < ($1.sequence, $1.actor) }
        for bond in bonds {
            let effects = store?.component(ActiveEffectState.self, for: bond.holder)?.effects
            if effects?.contains(where: { $0.sequence == bond.sequence }) == true {
                coordinator.commanded.append(bond)
            } else {
                coordinator.world.releaseCommandedActor(bond)
            }
        }
        reopenPortals()
        coordinator.loadedBonds.toRejoin = coordinator.commanded
        coordinator.loadedBonds.toRaise = coordinator.commanded.filter { $0.kind == .reanimated }
    }

    /// A portal goes on from the time its effect has run. One whose creature came before the
    /// save lets nobody in.
    private func reopenPortals() {
        let store = coordinator.effects?.store
        let portals = coordinator.world.savedPortals()
            .sorted { ($0.sequence, $0.holder) < ($1.sequence, $1.holder) }
        for kept in portals {
            guard
                let effect = store?.component(ActiveEffectState.self, for: kept.holder)?.effects
                    .first(where: { $0.sequence == kept.sequence }),
                let item = coordinator.associatedItem(of: effect.effect),
                let base = coordinator.effects?.effects.loadOrderFormID(item)
            else {
                coordinator.world.keepPortal(kept, isOpen: false)
                continue
            }
            let hasCome = coordinator.commanded.contains {
                $0.holder == kept.holder && $0.sequence == kept.sequence
            }
            let arrival = SummonArrival(
                base: base, spot: kept.spot, caster: effect.caster ?? kept.holder
            )
            let isOpen = open(
                kept, for: effect.effect, arrival: hasCome ? nil : arrival,
                waited: effect.elapsed
            )
            if isOpen, let portal = coordinator.summonPortals.last {
                coordinator.world.skipSummonPortal(portal.artID, by: effect.elapsed)
            }
        }
    }

    /// An actor that left the loaded area has its soul again.
    func dropAbsentSouls() {
        guard !coordinator.takenSouls.isEmpty else { return }
        coordinator.takenSouls.formIntersection(coordinator.world.residentActorKeys())
    }

    /// The get-up of a corpse that was saved in it goes on once its body has loaded.
    func rejoinLoaded() {
        guard !coordinator.loadedBonds.toRejoin.isEmpty || !coordinator.loadedBonds.toRaise.isEmpty
        else { return }
        for bond in coordinator.loadedBonds.toRejoin {
            coordinator.world.rejoin(bond)
        }
        coordinator.loadedBonds.toRejoin = []
        let resident = Set(coordinator.world.residentActorKeys())
        for bond in coordinator.loadedBonds.toRaise where resident.contains(bond.actor) {
            if coordinator.world.isActorDead(bond.actor) {
                _ = coordinator.world.reanimate(bond.actor, for: bond.caster)
            }
        }
        coordinator.loadedBonds.toRaise.removeAll { resident.contains($0.actor) }
    }
}
