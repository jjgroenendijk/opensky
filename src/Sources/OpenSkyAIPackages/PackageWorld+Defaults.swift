// What a package world answers when it has nothing to say.

public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyPhysics
public import OpenSkyWorldInterface

extension PackageWorld {
    public func packageActorEnergy(_: ReferenceKey) -> Float? {
        nil
    }

    public func packageActorGait(_: ReferenceKey) -> LocomotionGait? {
        nil
    }

    public func packageActorSpace(_: ReferenceKey) -> SceneSpace? {
        nil
    }

    public func packagePatrolPath(
        from _: Package.Target, actor _: ReferenceKey, aliasQuest _: FormID?
    ) -> [SIMD3<Float>]? {
        nil
    }

    public func packagePatrolMarkers(
        from _: Package.Target, actor _: ReferenceKey, aliasQuest _: FormID?
    ) -> [PatrolMarker] {
        []
    }

    public func packageHasEndHeading(_: ReferenceKey) -> Bool {
        false
    }

    public func packageSeat(
        in _: ReferenceKey, actor _: ReferenceKey, animation _: UInt16
    ) -> PackageSeat? {
        nil
    }

    public func unseatPackageActor(_: ReferenceKey, from _: PackageSeat?) {}

    public func packageProcedure(_: PackageScriptEvent) {}

    public func mountPackageActor(_: ReferenceKey, claimed _: Set<ReferenceKey>) -> ReferenceKey? {
        nil
    }

    public func seatPackageActor(_: ReferenceKey, onSaved _: ReferenceKey) -> Bool {
        false
    }

    public func packageMountPlace(
        for _: ReferenceKey, claimed _: Set<ReferenceKey>
    ) -> PackageMountPlace? {
        nil
    }

    public func boardPackageActor(_: ReferenceKey, at _: PackageMountPlace) {}

    public var packageDrivesPlayer: Bool {
        false
    }

    public func packageLeveledRoll(of _: ReferenceKey, base _: FormID) -> LeveledRoll? {
        nil
    }

    public func packageReference(
        _: Package.Target, actor _: ReferenceKey, aliasQuest _: FormID?
    ) -> ReferenceKey? {
        nil
    }

    public func packageAction(_: PackageAction, actor _: ReferenceKey) -> PackageActionResult {
        .failed
    }

    public func stopPackageActor(_: ReferenceKey) {}

    public func packageActorActivity(_: ReferenceKey) -> PackageActorActivity {
        .free
    }

    public func packageActorLies(_: ReferenceKey) -> Bool {
        false
    }

    public func packageSituations(
        of actors: [ReferenceKey]
    ) -> [ReferenceKey: PackageSituation] {
        actors.reduce(into: [:]) { result, actor in
            if packageActorActivity(actor) == .fighting {
                result[actor] = .combat
            }
        }
    }

    public func packageActorHoldsIdleMarker(_: ReferenceKey) -> Bool {
        false
    }

    public func packageActorFlies(_: ReferenceKey) -> Bool {
        false
    }
}
