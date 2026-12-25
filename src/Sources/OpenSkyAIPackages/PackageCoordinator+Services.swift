// The package that offers services and continues if the player is near: in a cell its actor
// owns, it ends once when the player goes away
// (docs/skyrim/formats/packages.md#flags).

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface

/// A running service package and the owned cell it runs in.
nonisolated struct OwnedCellService: Equatable, Sendable {
    let package: FormID
    let cell: CellSceneLocation
}

extension PackageCoordinator {
    /// Notes each actor that runs such a package in a cell it owns. The note is read when
    /// the actor is unloaded, and the world can no longer say where it stood.
    func noteServices() {
        guard let world, let runtime else { return }
        services = services.filter { executions[$0.key]?.package == $0.value.package }
        // An actor missing from the loaded cells keeps the note of where it stood.
        for (actor, execution) in executions where !awaitingRebuild.contains(actor) {
            let package = runtime.currentPackage(for: actor)?.package
            guard
                let package, package.formID == execution.package,
                package.general.endsServicesWithoutPlayer,
                let cell = world.packageOwnedCell(of: actor)
            else {
                services[actor] = nil
                continue
            }
            services[actor] = OwnedCellService(package: package.formID, cell: cell)
        }
    }

    /// The package that ends because `actor` left the High process level with its cell. An
    /// actor that was disabled or walked out of a loaded cell ends nothing.
    func takeEndedService(of actor: ReferenceKey) -> Package? {
        guard
            let service = services.removeValue(forKey: actor), let world,
            !world.isPackageCellLoaded(service.cell)
        else { return nil }
        return attempt { try store?.resolve(service.package).package }
    }
}
