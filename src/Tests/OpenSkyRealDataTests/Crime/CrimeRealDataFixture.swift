// The shop session the crime acceptance runs against: one real interior cell,
// resolvers over the real load order, and the take path wired as
// `GameViewControllerCrime` wires it. Read-only external input.

import Foundation
import Metal
@testable import OpenSkyCells
@testable import OpenSkyCrime
@testable import OpenSkyCrimeInterface
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyInventory
@testable import OpenSkyInventoryInterface
@testable import OpenSkyRendering
@testable import OpenSkyRenderResources
@testable import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import Testing

extension CrimeRealDataTests {
    /// One shop, built and wired the way the session wires it.
    @MainActor
    struct Harness {
        let scene: CellScene
        let items: WorldItemRuntime
        let reporter: CrimeReporter
        /// Retained here on purpose: `CrimeReporter.world` and
        /// `WorldItemRuntime.references` are both weak, so a harness that let
        /// either seam go would answer `.unowned` for everything and resolve no
        /// reference at all.
        let world: SceneCrimeWorld
        let references: SceneReferences
        let ownership: OwnershipResolver
        let definitions: ItemDefinitionStore
        let crimeFaction: ReferenceKey
        let crimeFactionName: String
        let crimeValuesDescription: String

        /// Every loose item in the cell that the reference index knows, which is what
        /// a take can resolve. `WorldItemRuntime.take` needs the entry, and
        /// `scene.interactions` also holds references the index dropped.
        var takeables: [(entry: RuntimeReferenceEntry, interaction: PlacedInteraction)] {
            scene.references.sortedEntries().compactMap { entry in
                guard
                    let interaction = scene.interactions[entry.formID],
                    interaction.action == .take
                else { return nil }
                return (entry, interaction)
            }
        }

        var takeableCount: Int {
            takeables.count
        }

        var ownedTakeableCount: Int {
            takeables.count { reporter.verdict(on: $0.entry.key).isTheft }
        }

        /// The most valuable owned takeable in the cell, ties broken by
        /// reference so a rerun picks the same item.
        ///
        /// The dearest rather than the first, because a shop's loose clutter is
        /// mostly worth nothing and a zero-value item prices the theft at
        /// nothing — which would make the acceptance vacuous.
        func dearestOwnedTakeable() -> HarnessTheft? {
            takeables
                .filter { reporter.verdict(on: $0.entry.key).isTheft }
                .map { takeable in
                    HarnessTheft(
                        interaction: takeable.interaction,
                        value: Int64(
                            definitions.definition(takeable.interaction.base)?.value ?? 0
                        ),
                        expectedBounty: reporter.theftBounty(
                            of: takeable.interaction.base,
                            count: 1,
                            from: takeable.entry.key
                        )
                    )
                }
                .filter { $0.expectedBounty > 0 }
                .max {
                    $0.value == $1.value
                        ? $0.interaction.reference.rawValue < $1.interaction.reference.rawValue
                        : $0.value < $1.value
                }
        }
    }

    /// One owned item the shop places loose, with what taking it should
    /// cost.
    struct HarnessTheft {
        let interaction: PlacedInteraction
        let value: Int64
        let expectedBounty: Int32
    }

    /// Everything the crime layer asks about a running session, answered from
    /// one built scene. The same three lookups `GameViewController` makes, with
    /// the streamer replaced by the scene the suite built.
    @MainActor
    final class SceneCrimeWorld: CrimeWorld {
        func storyActor(of _: ReferenceOwner) -> ReferenceKey? {
            nil
        }

        func storyActor(sharingBaseOf _: ReferenceKey) -> ReferenceKey? {
            nil
        }

        var scene: CellScene?
        var ownership: OwnershipResolver?
        var crimeFactions: CrimeFactionResolver?
        var definitions: ItemDefinitionStore?
        var pluginName = "Skyrim.esm"
        /// The one named member of the faction that owns the shop.
        var shopkeeper: CrimeParty?

        func theftVictim(
            of _: CrimeEvent, owner _: ReferenceOwner, ownersCount _: Bool
        ) -> CrimeParty? {
            shopkeeper
        }

        /// A witness from the same town as the shopkeeper.
        func crimeParty(_ actor: ReferenceKey, for _: CrimeKind) -> CrimeParty {
            CrimeParty(key: actor, crimeFaction: shopkeeper?.crimeFaction)
        }

        func crimeOwner(of key: ReferenceKey) -> ReferenceOwner? {
            guard let scene, let ownership else { return nil }
            return ownership.owner(
                reference: scene.references[key]?.placedReference
                    .flatMap(RecordOwnership.init(reference:)),
                cell: scene.owner
            )
        }

        func crimeOwner(of _: ItemOwner) -> ReferenceOwner? {
            nil
        }

        func ownOwner(of _: ReferenceKey) -> ItemOwner? {
            nil
        }

        func crimeFaction(in cell: CellSceneLocation?) -> ReferenceKey? {
            guard
                let scene,
                let link = scene.locationLink,
                let crimeFactions,
                let location = crimeFactions.locations.resolve(link, fromPlugin: pluginName),
                let faction = crimeFactions.crimeFaction(of: location)
            else { return nil }
            return ReferenceKey(resolved: faction.id)
        }

        func crimeCell(of key: ReferenceKey) -> CellSceneLocation? {
            scene?.location
        }

        func crimeItemValue(of item: FormID) -> Int64 {
            Int64(definitions?.definition(item)?.value ?? 0)
        }

        func crimeActor(_: ReferenceKey) -> CrimeActor {
            CrimeActor()
        }

        func letsPickpocketGo(_: ReferenceKey) -> Bool {
            false
        }
    }

    /// A fixed reference index over the built scene, so the take path resolves
    /// an activated FormID without a `CellStreamer`.
    final class SceneReferences: PapyrusWorldReferenceSource {
        let scene: CellScene

        init(scene: CellScene) {
            self.scene = scene
        }

        func referenceEntry(formID: FormID) -> RuntimeReferenceEntry? {
            scene.references.entry(for: formID)
        }

        func referenceEntry(key: ReferenceKey) -> RuntimeReferenceEntry? {
            scene.references[key]
        }

        func cellLocation(of key: ReferenceKey) -> CellSceneLocation? {
            scene.references[key] == nil ? nil : scene.location
        }

        func pluginPlacement(of _: ReferenceKey) -> PluginPlacement? {
            nil
        }

        func activateChildren(of key: ReferenceKey) -> [ActivateChild] {
            scene.references[key].map {
                scene.references.sortedEntries().activateChildren(of: $0.formID)
            } ?? []
        }
    }

    @MainActor
    static func harness() throws -> Harness {
        let root = try #require(RealDataEnvironment.dataRoot)
        let device = try #require(RealDataEnvironment.device)
        let esmURL = root.dataURL.appending(path: "Skyrim.esm")
        let file = try ESMFile(url: esmURL)
        let fileSystem = VirtualFileSystem(root: root)
        let textures = try TextureLibrary(fileSystem: fileSystem, device: device)
        let builder = CellSceneBuilder(
            file: file,
            meshes: MeshLibrary(fileSystem: fileSystem, device: device, textures: textures),
            textures: textures,
            fileSystem: fileSystem
        )
        let shop = try #require(
            locateShop(in: file),
            "no CELL named \(CrimeRealDataTests.shopEditorID) in this load order"
        )
        let scene = try builder.interiorBuilder.buildInteriorScene(cellFormID: shop)

        let factions = FactionStoreLoader.load(root: root, baseFile: file)
        let locations = LocationStoreLoader.load(root: root, baseFile: file)
        let plugin = esmURL.lastPathComponent
        let ownership = OwnershipResolver(factions: factions, pluginName: plugin)
        let crimeFactions = CrimeFactionResolver(locations: locations, factions: factions)
        let definitions = InventoryBaselineResolver.build(from: file)

        let world = SceneCrimeWorld()
        world.scene = scene
        world.ownership = ownership
        world.crimeFactions = crimeFactions
        world.definitions = definitions.items
        world.pluginName = plugin
        world.shopkeeper = try shopkeeper(in: file, factions: factions, plugin: plugin)

        let store = WorldStateStore()
        let reporter = CrimeReporter(
            runtime: CrimeRuntime(store: store, factions: factions),
            world: world
        )
        let references = SceneReferences(scene: scene)
        let items = WorldItemRuntime(
            inventory: InventoryRuntime(store: store, baselines: definitions),
            references: references,
            crime: reporter
        )

        let resolved = crimeFaction(of: scene, resolver: crimeFactions, plugin: plugin)
        return Harness(
            scene: scene,
            items: items,
            reporter: reporter,
            world: world,
            references: references,
            ownership: ownership,
            definitions: definitions.items,
            crimeFaction: resolved.map { ReferenceKey(resolved: $0.id) } ?? .player,
            crimeFactionName: resolved?.editorID ?? "none",
            crimeValuesDescription: describe(resolved?.faction.crimeValues)
        )
    }

    /// The shopkeeper's placed record and the crime faction of its `CRIF`.
    private static func shopkeeper(
        in file: ESMFile, factions: FactionStore, plugin: String
    ) throws -> CrimeParty {
        let actors = try ActorTemplateResolver.build(
            from: file, localized: file.pluginHeader().isLocalized
        )
        let base = try #require(actors.actors.values.first { $0.editorID == shopkeeperEditorID })
        let link = try actors.resolveFactions(base: base.formID).crimeFaction
        return CrimeParty(
            key: .plugin(name: plugin, objectID: base.formID.rawValue),
            crimeFaction: link.flatMap { factions.resolvedID($0, fromPlugin: plugin) }
                .map(ReferenceKey.init(resolved:))
        )
    }

    static func crimeFaction(
        of scene: CellScene,
        resolver: CrimeFactionResolver,
        plugin: String
    ) -> ResolvedFaction? {
        guard
            let link = scene.locationLink,
            let location = resolver.locations.resolve(link, fromPlugin: plugin)
        else { return nil }
        return resolver.crimeFaction(of: location)
    }

    /// The shop's CELL FormID, found by editor ID so no number is pinned.
    static func locateShop(in file: ESMFile) -> FormID? {
        var found: FormID?
        ESMWalk.forEachRecord(in: file) { record in
            guard
                record.type == "CELL",
                let cell = try? Cell(record: record, localized: false),
                cell.editorID?
                    .caseInsensitiveCompare(CrimeRealDataTests.shopEditorID) == .orderedSame
            else { return true }
            found = cell.formID
            return false
        }
        return found
    }

    static func describe(_ values: Faction.CrimeValues?) -> String {
        guard let values else { return "none" }
        return "murder \(values.murder), assault \(values.assault), "
            + "trespass \(values.trespass), steal multiplier "
            + (values.stealMultiplier.map { "\($0)" } ?? "absent")
    }
}
