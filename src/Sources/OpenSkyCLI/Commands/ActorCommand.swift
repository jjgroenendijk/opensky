// `actor`: lists ACHR placed actors around one exterior cell, resolves each
// base NPC_ through its TPLT chain, then resolves skeleton, body parts with
// slot masking, and FaceGen paths. The resolvers live in Sources/OpenSkyWorld/;
// this file parses arguments and prints.

import Foundation
import OpenSkyActorPresentation
import OpenSkyCells
import OpenSkyCLIArguments
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyTerrain
import OpenSkyWorldInterface

enum ActorCommand {
    static func run(context: CLIContext, arguments: ActorArguments.Appearance) throws {
        let npc = arguments.npc
        let worldspace = arguments.grid.worldspace
            ?? FirstRenderCell.worldspaceEditorID
        let gridX = arguments.grid.x ?? FirstRenderCell.gridX
        let gridY = arguments.grid.y ?? FirstRenderCell.gridY
        let radius = arguments.radius

        let loadOrder = try context.loadOrder().plugins
        if let npc {
            try reportNamed(npc, loadOrder: loadOrder)
            return
        }
        let resolver = ActorTemplateResolver.build(from: loadOrder)
        let visualResolver = ActorVisualResolver.build(from: loadOrder)
        print(
            "[INFO] actor probe — \(worldspace) (\(gridX),\(gridY)) radius \(radius), "
                + "indexes: \(resolver.actors.count) NPC_, \(resolver.leveledActors.count) LVLN, "
                + "\(visualResolver.races.count) RACE, \(visualResolver.armors.count) ARMO, "
                + "\(visualResolver.armorAddons.count) ARMA, \(visualResolver.outfits.count) OTFT, "
                + "\(visualResolver.leveledItems.count) LVLI"
        )

        let area = ActorArea(worldspace: worldspace, gridX: gridX, gridY: gridY, radius: radius)
        guard let collection = collectActors(in: area, loadOrder: loadOrder) else {
            throw CLIError.failure("worldspace \(worldspace) not found in the load order")
        }
        var resolved = 0
        var failed = 0
        let ordered = collection.actors
            .sorted { $0.actor.formID.rawValue < $1.actor.formID.rawValue }
        for placed in ordered {
            if report(placed, resolver: resolver, visualResolver: visualResolver) {
                resolved += 1
            } else {
                failed += 1
            }
        }
        print(
            "[INFO] \(collection.actors.count) ACHRs discovered: \(resolved) resolved, "
                + "\(failed) failed"
                + (collection.deleted > 0 ? ", \(collection.deleted) deleted skipped" : "")
                + (collection.malformed > 0 ? ", \(collection.malformed) malformed" : "")
        )
    }

    // MARK: - Named NPC_ resolution (--npc)

    /// Resolves one base NPC_ by FormID or editor ID without needing a
    /// placed ACHR — named residents live in interior home cells, so the
    /// exterior walk cannot reach them.
    private static func reportNamed(
        _ key: String,
        loadOrder: LoadOrderPlugins
    ) throws {
        let resolver = ActorTemplateResolver.build(from: loadOrder)
        let visualResolver = ActorVisualResolver.build(from: loadOrder)
        let base: FormID
        if let raw = UInt32(key, radix: 16), resolver.actors[raw] != nil {
            base = FormID(raw)
        } else if let match = resolver.actors.values.first(where: { $0.editorID == key }) {
            base = match.formID
        } else {
            throw CLIError.failure("no NPC_ record matches \(key)")
        }
        let editorID = resolver.actors[base.rawValue]?.editorID ?? "?"
        print("NPC_ \(base) \"\(editorID)\"")
        do {
            let appearance = try resolver.resolve(base: base)
            let carried = resolver.carriedItems(base: base)
            print("  chain: \(chainDescription(appearance.chain))")
            print(
                "  female \(describe(appearance.isFemale))"
                    + "; race \(describe(appearance.race))"
                    + "; skin \(describe(appearance.wornArmor))"
                    + "; head parts \(describeParts(appearance.headParts))"
                    + "; outfit \(describe(appearance.defaultOutfit))"
            )
            let visual = try visualResolver.resolve(appearance: appearance, carried: carried)
            printVisual(visual)
        } catch let error as ActorResolveError {
            throw CLIError.failure("unresolved: \(describe(error))")
        } catch let error as ActorVisualError {
            throw CLIError.failure("visual unresolved: \(describe(error))")
        }
    }
}

// MARK: - Reporting

extension ActorCommand {
    /// Prints one ACHR block; returns whether template + visual resolution
    /// both succeeded.
    private static func report(
        _ placed: LocatedActor,
        resolver: ActorTemplateResolver,
        visualResolver: ActorVisualResolver
    ) -> Bool {
        let actor = placed.actor
        let position = actor.placement.position
        let editorID = resolver.actors[actor.base.rawValue]?.editorID ?? "?"
        print(
            "ACHR \(actor.formID) base \(actor.base) \"\(editorID)\" "
                + "cell (\(placed.coordinate.x),\(placed.coordinate.y))"
                + (placed.isPersistent ? " persistent" : "")
                + " at (\(position.x), \(position.y), \(position.z)) scale \(actor.scale)"
        )
        do {
            let appearance = try resolver.resolve(base: actor.base)
            let carried = resolver.carriedItems(base: actor.base)
            print("  chain: \(chainDescription(appearance.chain))")
            print(
                "  female \(describe(appearance.isFemale))"
                    + "; race \(describe(appearance.race))"
                    + "; skin \(describe(appearance.wornArmor))"
                    + "; head parts \(describeParts(appearance.headParts))"
                    + "; outfit \(describe(appearance.defaultOutfit))"
            )
            let visual = try visualResolver.resolve(appearance: appearance, carried: carried)
            printVisual(visual)
            return true
        } catch let error as ActorResolveError {
            print("  [WARNING] unresolved: \(describe(error))")
            return false
        } catch let error as ActorVisualError {
            print("  [WARNING] visual unresolved: \(describe(error))")
            return false
        } catch {
            print("  [WARNING] unresolved: \(error)")
            return false
        }
    }

    private static func printVisual(_ visual: ResolvedActorVisual) {
        print("  skeleton \(visual.skeletonPath ?? "-")")
        for part in visual.parts {
            let slots = unsafe String(format: "%08X", part.slots.rawValue)
            print(
                "  part \(describe(part.origin)) arma \(part.armature) "
                    + "slots 0x\(slots) \(part.modelPath)"
            )
        }
        for attachment in visual.attachments {
            print(
                "  attachment \(attachment.bone) sheathed \(attachment.sheathBone ?? "-") "
                    + attachment.modelPath
            )
        }
        print("  facegen \(visual.faceGenMeshPath ?? "-")")
        if !visual.skips.isEmpty {
            print("  skips: \(visual.skips.map(describe).joined(separator: ", "))")
        }
    }

    private static func chainDescription(_ chain: [ActorChainLink]) -> String {
        chain.map { link in
            switch link {
            case let .npc(formID):
                "NPC_ \(formID)"
            case let .leveled(list, chosen):
                "LVLN \(list) [chose \(chosen)]"
            }
        }.joined(separator: " -> ")
    }

    private static func describe(_ field: ActorSourcedField<Bool>) -> String {
        "\(field.value) (from \(field.source))"
    }

    private static func describe(_ field: ActorSourcedField<FormID?>) -> String {
        "\(field.value.map(String.init(describing:)) ?? "-") (from \(field.source))"
    }

    private static func describeParts(_ field: ActorSourcedField<[FormID]>) -> String {
        let parts = field.value.isEmpty
            ? "-"
            : field.value.map(String.init(describing:)).joined(separator: "+")
        return "\(parts) (from \(field.source))"
    }

    private static func describe(_ origin: ResolvedBodyPart.Origin) -> String {
        switch origin {
        case let .skin(armor):
            "skin \(armor)"
        case let .outfit(armor):
            "outfit \(armor)"
        }
    }

    private static func describe(_ skip: AppearanceSkip) -> String {
        "\(skip.reason) \(skip.subject)"
    }

    private static func describe(_ error: ActorVisualError) -> String {
        switch error {
        case let .missingRace(race, npc):
            "missing race \(race.map(String.init(describing:)) ?? "-") for NPC_ \(npc)"
        case let .missingSkin(skin, npc):
            "missing skin \(skin.map(String.init(describing:)) ?? "-") for NPC_ \(npc)"
        case let .brokenOutfitChain(outfit, item, reason):
            "broken outfit chain OTFT \(outfit)"
                + (item.map { " at \($0)" } ?? "")
                + " (\(reason))"
        }
    }

    private static func describe(_ error: ActorResolveError) -> String {
        switch error {
        case let .missingTarget(formID, referencedBy):
            "missing target \(formID)"
                + (referencedBy.map { " (referenced by \($0))" } ?? "")
        case let .cycle(chain):
            "template cycle "
                + chain.map(String.init(describing:)).joined(separator: " -> ")
        case let .emptyLeveledList(formID, referencedBy):
            "empty leveled list \(formID)"
                + (referencedBy.map { " (referenced by \($0))" } ?? "")
        }
    }

    // MARK: - ACHR collection

    private struct LocatedActor {
        let actor: PlacedActor
        let coordinate: CellCoordinate
        let isPersistent: Bool
    }

    private struct Collection {
        var actors: [LocatedActor] = []
        /// Load-order FormIDs a plugin deletes; an earlier plugin's actor leaves.
        var deletedIDs: Set<UInt32> = []
        var malformed = 0

        var deleted: Int {
            deletedIDs.count
        }
    }

    /// ACHRs from every cell in the radius plus the worldspace persistent
    /// CELL, persistent placements mapped to cells by position and
    /// deduplicated by FormID (door-handling pattern).
    /// Every plugin that stores the worldspace adds its actors; a later plugin
    /// overrides by load-order FormID. Nil when no plugin has the worldspace.
    private static func collectActors(
        in area: ActorArea,
        loadOrder: LoadOrderPlugins
    ) -> Collection? {
        var collection = Collection()
        var byID: [UInt32: LocatedActor] = [:]
        var hasWorld = false
        for plugin in loadOrder.plugins {
            guard
                let world = CLIWorldTreeWalk.worldChildren(
                    editorID: area.worldspace, file: plugin.file, localized: plugin.localized
                )
            else { continue }
            hasWorld = true
            plugin.decode {
                collectActors(
                    world: (world, plugin.localized), area: area,
                    into: &byID, counting: &collection
                )
            }
        }
        guard hasWorld else { return nil }
        collection.actors = byID.filter { !collection.deletedIDs.contains($0.key) }.map(\.value)
        return collection
    }

    private static func collectActors(
        world: (group: ESMGroup, localized: Bool),
        area: ActorArea,
        into byID: inout [UInt32: LocatedActor],
        counting collection: inout Collection
    ) {
        let (world, localized) = (world.group, world.localized)
        let (gridX, gridY, radius) = (area.gridX, area.gridY, area.radius)
        for offsetY in -radius ... radius {
            for offsetX in -radius ... radius {
                let x = gridX + offsetX
                let y = gridY + offsetY
                guard
                    let found = CLIWorldTreeWalk.findCell(
                        in: world,
                        x: x,
                        y: y,
                        localized: localized
                    )
                else { continue }
                forEachActor(in: found.children, counting: &collection) { actor in
                    byID[actor.formID.rawValue] = LocatedActor(
                        actor: actor,
                        coordinate: CellCoordinate(x: x, y: y),
                        isPersistent: false
                    )
                }
            }
        }
        // Worldspace persistent refs are stored in the persistent CELL;
        // physical position decides which streamed cell owns them.
        if let persistent = CLIWorldTreeWalk.persistentCell(in: world, localized: localized) {
            forEachActor(in: persistent.children, counting: &collection) { actor in
                let coordinate = CellGridManager.cellCoordinate(for: actor.placement.position)
                guard
                    abs(coordinate.x - gridX) <= radius,
                    abs(coordinate.y - gridY) <= radius
                else { return }
                byID[actor.formID.rawValue] = LocatedActor(
                    actor: actor,
                    coordinate: coordinate,
                    isPersistent: true
                )
            }
        }
    }

    private static func forEachActor(
        in cellChildren: ESMGroup?,
        counting collection: inout Collection,
        _ body: (PlacedActor) -> Void
    ) {
        guard let cellChildren, let children = childrenOrWarn(cellChildren) else { return }
        for case let .group(group) in children {
            guard
                group.kind == .cellPersistentChildren
                || group.kind == .cellTemporaryChildren,
                let records = childrenOrWarn(group)
            else { continue }
            for case let .record(record) in records where record.type == "ACHR" {
                guard !record.isDeleted else {
                    collection.deletedIDs.insert(FormID(record.formID).rawValue)
                    continue
                }
                do {
                    try body(PlacedActor(record: record))
                } catch {
                    collection.malformed += 1
                }
            }
        }
    }
}

/// The cells `actor` walks: a square of `radius` rings around the grid cell.
private struct ActorArea {
    let worldspace: String
    let gridX: Int32
    let gridY: Int32
    let radius: Int32
}
