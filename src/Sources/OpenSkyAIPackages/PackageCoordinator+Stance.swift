// What a running package's flags ask of the actor at each update: always sneak, weapon
// drawn, and the owned cell rule (docs/skyrim/formats/packages.md#flags).

public import OpenSkyFormatsESM
import OpenSkyWorldInterface

extension PackageCoordinator {
    /// Each update: an actor out of combat sneaks while its package has always sneak,
    /// standing or moving, and one whose package offers services with continue if the
    /// player is near picks again while it stands in a cell it owns.
    func applyStances() {
        guard let world, let runtime else { return }
        for actor in registeredActors.keys.sorted() where actor != .player {
            let general = runtime.currentPackage(for: actor)?.package.general
            let sneaks = general?.alwaysSneaks == true
                && world.packageActorActivity(actor) == .free
            if sneaks != sneakingActors.contains(actor) {
                world.setPackageActorSneaking(actor, sneaks: sneaks)
                if sneaks {
                    sneakingActors.insert(actor)
                } else {
                    sneakingActors.remove(actor)
                }
            }
            if general?.picksAgainInOwnedCell == true, world.packageActorStandsInOwnedCell(actor) {
                evaluate(actor)
            }
        }
        // An actor that left the simulation is let go, so it does not sneak when it is back.
        for actor in sneakingActors where registeredActors[actor] == nil {
            world.setPackageActorSneaking(actor, sneaks: false)
        }
        sneakingActors.formIntersection(registeredActors.keys)
    }

    /// The actors whose package holds the weapon drawn now. An actor that sits, sleeps, or
    /// uses furniture keeps it away.
    public func weaponDrawnActors() -> Set<ReferenceKey> {
        guard let world, let runtime else { return [] }
        return Set(registeredActors.keys.filter { actor in
            runtime.currentPackage(for: actor)?.package.general.holdsWeaponDrawn == true
                && world.packageActorSeat(actor) == nil
                && world.packageActorActivity(actor) != .dead
        })
    }

    /// The actors whose package puts the weapon away while it runs.
    public func weaponsUnequippedActors() -> Set<ReferenceKey> {
        guard let runtime else { return [] }
        return Set(registeredActors.keys.filter { actor in
            runtime.currentPackage(for: actor)?.package.general.putsWeaponAway == true
        })
    }
}
