// What a running package's flags ask of the actor at each update: always sneak and weapon
// drawn (docs/skyrim/formats/packages.md#flags).

public import OpenSkyFormatsESM
import OpenSkyWorldInterface

extension PackageCoordinator {
    /// Each update: an actor out of combat sneaks while its package has always sneak,
    /// standing or moving.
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
        }
        // An actor that left the simulation is let go, so it does not sneak when it is back.
        for actor in sneakingActors where registeredActors[actor] == nil {
            world.setPackageActorSneaking(actor, sneaks: false)
        }
        sneakingActors.formIntersection(registeredActors.keys)
        applyUnequippedWeapons()
    }

    /// Weapons unequipped: an actor whose 3D loads under the flag takes no weapon, each Travel
    /// step that ends empties the hands, and the first package without the flag gives the best
    /// weapon back, unless a scene gave it (docs/skyrim/formats/packages.md#weapon-flags).
    private func applyUnequippedWeapons() {
        guard let world, let runtime else { return }
        for actor in registeredActors.keys.sorted() where actor != .player {
            let package = runtime.currentPackage(for: actor)
            let loads = package != nil && armedActors.insert(actor).inserted
            guard package?.package.general.putsWeaponAway == true else {
                if
                    !runtime.holdsScenePackage(actor),
                    disarmedTravels.removeValue(forKey: actor) != nil
                {
                    _ = world.packageAction(.equipBestWeapon, actor: actor)
                }
                continue
            }
            let ended = executions[actor]?.runner.travelsEnded ?? 0
            if loads {
                _ = world.packageAction(.leaveWeaponsOut, actor: actor)
            }
            if ended > disarmedTravels[actor] ?? 0 {
                _ = world.packageAction(.emptyHands, actor: actor)
            }
            disarmedTravels[actor] = ended
        }
        disarmedTravels = disarmedTravels.filter { registeredActors[$0.key] != nil }
        armedActors.formIntersection(registeredActors.keys)
    }

    /// Whether the running package keeps the actor from picking a weapon as it dresses.
    public func leavesWeaponsOut(_ actor: ReferenceKey) -> Bool {
        runtime?.currentPackage(for: actor)?.package.general.putsWeaponAway == true
    }

    /// The actors whose package holds the weapon drawn now.
    public func weaponDrawnActors() -> Set<ReferenceKey> {
        guard let world, let runtime else { return [] }
        return Set(registeredActors.keys.filter { actor in
            runtime.currentPackage(for: actor)?.package.general.holdsWeaponDrawn == true
                && world.packageActorActivity(actor) != .dead
        })
    }
}
