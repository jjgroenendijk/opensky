// Where an actor's current package wants it, for Papyrus `MoveToPackageLocation`
// (<https://ck.uesp.net/wiki/MoveToPackageLocation_-_Actor>).

public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

extension PackageCoordinator {
    /// The running procedure's destination or centre, else the first location input
    /// of the package the actor would run now. Nil when neither resolves.
    public func packageLocation(of actor: ReferenceKey) -> SIMD3<Float>? {
        if executions[actor]?.runner.running.isEmpty == false {
            return executions[actor]?.runningPlace
        }
        guard let world, let package = runtime?.currentPackage(for: actor) else { return nil }
        return world.firstLocation(of: package, actor: actor)
    }
}

extension PackageCoordinator {
    /// Where the actor stood when its current package was picked. Nil without a package.
    public func packageStart(of actor: ReferenceKey) -> PackageStart? {
        packageStarts[actor]
    }

    /// Keeps the actor's place when its current package is a new one.
    func notePackageStart(of actor: ReferenceKey) {
        let package = runtime?.currentPackage(for: actor)?.package.formID
        guard packageStarts[actor]?.package != package else { return }
        packageStarts[actor] = package.flatMap { package in
            world?.packageActorPosition(actor).map {
                PackageStart(
                    package: package, position: $0, space: world?.packageActorSpace(actor)
                )
            }
        }
    }
}

extension PackageCoordinator {
    /// Whom the actor's running Ambush package waits for, by its `PLD2`, or nil when its
    /// package has another type (docs/skyrim/ai/detection.md#ambush-packages).
    public func ambushArea(of actor: ReferenceKey) -> PackageAmbushArea? {
        Placement(owner: self).ambushArea(of: actor)
    }
}

extension PackageCoordinator {
    /// Runs the placement a new game asked for. An actor that fights, talks, rides, follows
    /// a command, or runs a scene's package keeps its place.
    func placeAtPackagePlaces() {
        Placement(owner: self).placeAtPackagePlaces()
    }

    /// An actor of a cell that just loaded starts at its package's place, as an actor
    /// that rises to the loaded level does in the game (docs/skyrim/actors/unloaded-actors.md).
    func placeArrivals(_ arrived: [ReferenceKey], clock: GameClock) {
        Placement(owner: self).placeArrivals(arrived, clock: clock)
    }
}

extension PackageCoordinator {
    /// Where packages put actors: the area an ambush waits for, and the places a new game or
    /// a loaded cell starts actors at.
    struct Placement {
        let owner: PackageCoordinator
    }
}

extension PackageCoordinator.Placement {
    /// Whom the actor's running Ambush package waits for, by its `PLD2`, or nil when its
    /// package has another type (docs/skyrim/ai/detection.md#ambush-packages).
    func ambushArea(of actor: ReferenceKey) -> PackageAmbushArea? {
        guard
            let world = owner.world, let package = owner.runtime?.currentPackage(for: actor),
            package.package.general.isAmbush
        else { return nil }
        guard let location = package.package.details.ambushLocation else { return .everyone }
        let space = world.packageActorSpace(actor)
        if location.kind == .inCell {
            return location.formID.map { space == .interior($0) } == true ? .everyone : .unmatched
        }
        guard let place = world.packagePlace(of: location, actor: actor, aliasQuest: nil) else {
            return location.kind == .nearEditorLocation ? .everyone : .unmatched
        }
        guard SceneSpace.match(place.space, space) else { return .unmatched }
        return .within(
            center: place.point, radius: Float(location.radius), reference: place.reference?.key
        )
    }

    /// Runs the placement a new game asked for. An actor that fights, talks, rides, follows
    /// a command, or runs a scene's package keeps its place.
    func placeAtPackagePlaces() {
        guard
            owner.placementDue, let world = owner.world, let clock = world.packageClock,
            let offscreenWorld = world as? any OffscreenScheduleWorld
        else { return }
        owner.placementDue = false
        owner.offscreen.aliasStacks = world.packageAliasStacks()
        owner.offscreen.place(
            offscreenWorld.offscreenActors().filter { !isBusy($0.key, world: world) },
            world: offscreenWorld, clock: clock, context: owner.conditionContext(clock: clock)
        )
    }

    /// An actor of a cell that just loaded starts at its package's place, as an actor
    /// that rises to the loaded level does in the game (docs/skyrim/actors/unloaded-actors.md).
    func placeArrivals(_ arrived: [ReferenceKey], clock: GameClock) {
        guard
            !arrived.isEmpty, let world = owner.world,
            let offscreenWorld = world as? any OffscreenScheduleWorld
        else { return }
        let actors = arrived.filter { !isBusy($0, world: world) }
            .compactMap { offscreenWorld.offscreenArrival($0) }
        guard !actors.isEmpty else { return }
        owner.offscreen.place(
            actors, world: offscreenWorld, clock: clock,
            context: owner.conditionContext(clock: clock)
        )
    }

    func isBusy(_ actor: ReferenceKey, world: any PackageWorld) -> Bool {
        guard actor != .player else { return true }
        guard owner.registeredActors[actor] != nil else {
            return owner.offscreen.runtime?.override(for: actor) != nil
        }
        return owner.commandedActors.contains(actor) || owner.mounts[actor] != nil
            || owner.runtime?.isSuspended(actor) == true || owner.runtime?
            .override(for: actor) != nil
            || world.packageActorActivity(actor) != .free
    }
}

extension PackageCoordinator {
    /// The `PKCU` template of `package`, or nil for a package built without one.
    public func template(of package: FormID) -> FormID? {
        store?.package(package)?.template
    }

    public func readouts() -> [PackageActorReadout] {
        runtime?.readouts() ?? []
    }

    public func readout(for actor: ReferenceKey) -> PackageActorReadout? {
        readouts().first { $0.actor == actor }
    }
}
