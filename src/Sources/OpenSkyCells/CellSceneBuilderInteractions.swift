// The doors and interactions a scene offers the player.

import Foundation
import OpenSkyCrimeInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyObjectAnimation
import OpenSkyPhysics
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyRenderResources
import OpenSkyTerrain
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

nonisolated extension CellSceneBuilder.CellSceneInteractions {
    /// Keeps the DOOR refs with an XTEL, and the random doors, whose base lists
    /// destinations. Interaction metadata independently includes the other doors.
    nonisolated func resolveDoors(refs: [PlacedReference]) -> [PlacedDoor] {
        let modelBaseIndex = owner.modelIndex.modelBaseIndexBuildingIfNeeded()
        return refs.compactMap { ref in
            guard
                let base = modelBaseIndex[ref.base.rawValue], base.recordType == "DOOR",
                ref.teleportDestination != nil || !base.details.randomTeleports.isEmpty
            else { return nil }
            return PlacedDoor(
                reference: ref.formID,
                position: ref.placement.position,
                destination: ref.teleportDestination
            )
        }
    }

    /// The references to the `LMHP` default object.
    nonisolated func localMapHidePlanes(refs: [PlacedReference]) -> [LocalMapHidePlane] {
        let records = owner.recordIndex.loadOrderRecords(of: "DOBJ") { record, _ in
            try DefaultObjects(record: record)
        }
        let plane = records.values.compactMap { $0.entry(tag: "LMHP")?.object }
            .first { !$0.isNull }
        guard let plane else { return [] }
        return refs.filter { $0.base == plane }
            .map { LocalMapHidePlane(placement: $0.placement, scale: $0.scale) }
    }

    /// Retains named use-key targets beside collision geometry. Every
    /// interaction-capable base uses the generic activation action except
    /// doors, whose typed open action can additionally drive XTEL.
    nonisolated func resolveInteractions(
        refs: [PlacedReference]
    ) -> [FormID: PlacedInteraction] {
        let modelBaseIndex = owner.modelIndex.modelBaseIndexBuildingIfNeeded()
        var interactions: [FormID: PlacedInteraction] = [:]
        for ref in refs {
            guard
                let base = modelBaseIndex[ref.base.rawValue],
                let action = interactionAction(for: base.recordType)
            else { continue }
            let override = resolvedText(base.activateTextOverride)
                .flatMap { $0.isEmpty ? nil : $0 }
            let name = resolvedText(base.name)
                .flatMap { $0.isEmpty ? nil : $0 }
            let seats = base.recordType == "FURN" ? owner.objectBuilder
                .seats(of: base, at: ref) : []
            // The game's verbs are string settings; `ActivationPrompt` lays them on at run time.
            let isBed = seats.contains { $0.animationType == FurnitureSeat.sleepAnimation }
            let furnitureLabel = isBed ? "Sleep" : seats.isEmpty ? action.defaultLabel : "Sit"
            let destination = destinationPlace(of: ref)
            var interaction = PlacedInteraction(
                reference: ref.formID,
                base: ref.base,
                position: ref.placement.position,
                name: destination.name ?? name ?? base.editorID ?? base.formID.description,
                action: action,
                actionLabel: override ?? furnitureLabel,
                sounds: playsOwnSounds(base) ? base.sounds : nil,
                voiceType: base.voiceType,
                station: base.workbench.map {
                    CraftingStation(workbench: $0, keywords: base.keywords.keywords)
                },
                produce: base.produce,
                lock: action == .open || action == .search ? ref.lock : nil
            )
            interaction.seats = seats
            interaction.isUnnamed = name == nil
            interaction.isTree = base.recordType == "TREE"
            interaction.arrival = destination.arrival
            interaction.hasLabelOverride = override != nil
            // XAPD: only an activate parent may activate the reference.
            interaction.parentActivateOnly = ref.details.parentActivateOnly == true
            interaction.isInaccessibleDoor = action == .open && ref.isInaccessible
            interaction.isLoadDoor = action == .open
                && (ref.teleportDestination != nil || !base.details.randomTeleports.isEmpty)
            if base.isAutomaticDoor {
                guard !interaction.parentActivateOnly else { continue }
                interaction.isAutomaticDoor = true
            }
            interactions[ref.formID] = interaction
        }
        return interactions
    }

    /// A container whose mesh opens with a sequence plays its `SNAM` and `QNAM` only
    /// with `DATA` flag 0x01; any other base always plays them.
    nonisolated func playsOwnSounds(_ base: ModelBase) -> Bool {
        guard
            base.recordType == "CONT", base.sounds != nil,
            !base.containerAllowsSoundsWithAnimation,
            let path = base.modelPath
        else { return true }
        return owner.objectBuilder.animated.sequenceDoorRig(modelPath: path) == nil
    }

    nonisolated private func interactionAction(
        for recordType: FourCC
    ) -> InteractionAction? {
        switch recordType {
        case "DOOR":
            .open
        case "ACTI":
            .activate
        case "CONT":
            .search
        case "TREE", "FLOR":
            .harvest
        case "TACT":
            .talk
        case "FURN":
            .use
        default:
            ModelBase.itemTypes.contains(recordType) ? .take : nil
        }
    }

    /// A load door shows the place where its arrival door stands. For an exterior the name
    /// here is the one of a place that is not loaded; `arrival` lets the streamer take the
    /// loaded cell's name instead.
    nonisolated private func destinationPlace(
        of ref: PlacedReference
    ) -> (name: String?, arrival: LoadDoorArrival?) {
        guard let door = ref.teleportDestination?.door else { return (nil, nil) }
        let index = owner.recordIndex.loadOrderIndexBuildingIfNeeded()
        let cell = index.cellFormID(containing: door)
            .flatMap { index.record(withFormID: $0) }
            .flatMap { found in
                found.record.type == "CELL"
                    ? attempt { try Cell(record: found.record, localized: found.localized) } : nil
            }
        let worldID = index.worldFormID(containing: door)
        let worldName = worldID
            .flatMap { owner.waterBuilder.worldspaceIndexBuildingIfNeeded()[$0.rawValue] }
            .flatMap { resolvedText($0.name) }
        let far = index.record(withFormID: door).flatMap { found in
            attempt { try found.decode(PlacedReference.init(record:)) }
        }
        let title = transitionTitle(of: ref)
        guard
            cell?.isInterior != true, title == nil, let worldID,
            let position = far?.placement.position
        else {
            let farDoor: LoadDoorName.FarDoor = if let cell, cell.isInterior {
                .interior(name: resolvedText(cell.name))
            } else {
                .missing
            }
            return (LoadDoorName.resolve(transitionTitle: title, farDoor: farDoor), nil)
        }
        let names = regionMapNamesBuildingIfNeeded()
        let regions = names.regions(at: SIMD2(position.x, position.y), worldspace: worldID)
        let place = RegionPlaceName.name(
            of: .point(regions: names.candidates(regions, text: resolvedText)),
            worldName: worldName
        )
        let name = LoadDoorName.resolve(transitionTitle: nil, farDoor: .exterior(place: place))
        return (name, LoadDoorArrival(
            worldspace: worldID, cell: CellGridManager.cellCoordinate(for: position),
            worldName: worldName
        ))
    }

    /// The title of the `XTNM` message, or nil without one or with an empty one.
    nonisolated private func transitionTitle(of ref: PlacedReference) -> String? {
        let index = owner.recordIndex.loadOrderIndexBuildingIfNeeded()
        return ref.details.links["XTNM"]
            .flatMap { index.record(withFormID: $0) }
            .flatMap { found in
                attempt { try GameMessage(record: found.record, localized: found.localized) }
            }
            .flatMap { resolvedText($0.name) }
            .flatMap { $0.isEmpty ? nil : $0 }
    }

    /// What a loaded exterior cell answers before its world's name.
    nonisolated func placeName(of cell: Cell) -> String? {
        let regions = regionMapNamesBuildingIfNeeded()
            .candidates(cell.regions, text: resolvedText)
        return RegionPlaceName.loadedCellName(regions: regions, name: resolvedText(cell.name))
    }

    nonisolated private func regionMapNamesBuildingIfNeeded() -> RegionMapNames {
        if let names = owner.caches.regionMapNames {
            return names
        }
        let names = RegionMapNames(regions: owner.recordIndex.loadOrderRecords(of: "REGN") {
            try Region(record: $0, localized: $1)
        })
        owner.caches.regionMapNames = names
        return names
    }

    nonisolated private func resolvedText(_ text: LString?) -> String? {
        if case let .inline(value) = text {
            return value
        }
        return owner.localizedStrings?.resolve(text)
    }
}
