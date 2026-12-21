// The door a random door leads to: its saved link, else a free random door in one
// of its destinations. See docs/skyrim/world/random-doors.md.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface
public import OpenSkyWorldState

/// The door a random door leads to, and the links to store when it is new.
nonisolated struct RandomDoorTarget {
    let door: PlacedReference
    let arrival: PlacedReference.Placement
    let links: [(key: ReferenceKey, link: ReferenceDoorLink)]
    /// Nil when the door followed a saved link.
    let search: RandomDoorSearch?
}

nonisolated extension CellSceneBuilder.CellDoorTransitionBuilder {
    /// Picks the door a random door leads to.
    nonisolated struct RandomDoors {
        let host: CellSceneBuilder.CellDoorTransitionBuilder
        let owner: CellSceneBuilder

        nonisolated func randomDoorTarget(
            source: PlacedReference,
            index: LoadOrderRecordIndex,
            state: WorldStateSnapshot
        ) throws -> RandomDoorTarget {
            let bases = owner.modelIndex.modelBaseIndexBuildingIfNeeded()
            guard
                let base = bases[source.base.rawValue], base.recordType == "DOOR",
                !base.details.randomTeleports.isEmpty,
                let sourceKey = ReferenceKey.resolve(source.formID, using: owner.formIDResolver)
            else {
                throw CellSceneError.doorHasNoTeleport(formID: source.formID)
            }
            let saved = state[sourceKey]?.component(ReferenceDoorLink.self)
            if
                let linked = saved?.door,
                let door = reference(linked, in: index)
            {
                return RandomDoorTarget(
                    door: door, arrival: arrival(at: door, bases: bases, in: index),
                    links: [], search: nil
                )
            }
            guard
                let sourceLocation = owner.referenceBuilder.states.placedRecords
                    .interiorCell(holding: source.formID)
                    ?? index.worldFormID(containing: source.formID)
            else {
                throw CellSceneError.randomDoorLeadsNowhere(formID: source.formID, search: nil)
            }
            let baseKey = ReferenceKey.resolve(source.base, using: owner.formIDResolver)
            var random = SplitMix64(
                seed: RandomDoorRules.seed(door: source.formID, sequence: state.sequence)
            )
            let query = RandomDoorRules.Query(
                destinations: base.details.randomTeleports, location: sourceLocation,
                lastIndex: baseKey.flatMap { state[$0]?.component(RandomDoorMemory.self) }?
                    .lastIndex
            )
            let found = RandomDoorRules.search(query, using: &random) { destination in
                references(at: destination, in: index).filter { door in
                    door.formID != source.formID && isFreeRandomDoor(
                        door, listing: sourceLocation, bases: bases, state: state
                    )
                }
            }
            let memory = found.tried.flatMap { tried in
                baseKey.map { RandomDoorSearch(base: $0, lastIndex: tried) }
            }
            guard
                let door = found.door,
                let doorKey = ReferenceKey.resolve(door.formID, using: owner.formIDResolver)
            else {
                throw CellSceneError.randomDoorLeadsNowhere(formID: source.formID, search: memory)
            }
            return RandomDoorTarget(
                door: door,
                arrival: arrival(at: door, bases: bases, in: index),
                links: saved == nil ? RandomDoorRules.links(sourceKey, doorKey) : [],
                search: memory
            )
        }

        /// A random door that lists `location`, has no link yet, and is enabled.
        private func isFreeRandomDoor(
            _ reference: PlacedReference,
            listing location: FormID,
            bases: [UInt32: ModelBase],
            state: WorldStateSnapshot
        ) -> Bool {
            guard
                reference.teleportDestination == nil,
                let base = bases[reference.base.rawValue], base.recordType == "DOOR",
                base.details.randomTeleports.contains(location)
            else { return false }
            guard let key = ReferenceKey.resolve(reference.formID, using: owner.formIDResolver)
            else {
                return !reference.isInitiallyDisabled
            }
            let delta = state[key]
            guard
                delta?.component(ReferenceDoorLink.self) == nil,
                delta?.component(ReferenceDeletionState.self)?.isDeleted != true
            else { return false }
            let records = owner.referenceBuilder.states.placedRecords
            // The game's parent sets the disabled mark on its children; OpenSky reads that
            // mark through the parent.
            let resolver = EnableParentResolver(delta: { state[$0] }, parent: { parent in
                records.referenceKey(of: parent).flatMap(records.entry(for:))
            })
            return resolver.isEnabled(
                key: key, initiallyDisabled: reference.isInitiallyDisabled,
                link: reference.enableParent
            )
        }

        /// The references of an interior CELL, or of a WRLD's persistent cell.
        private func references(
            at destination: FormID,
            in index: LoadOrderRecordIndex
        ) -> [PlacedReference] {
            guard let found = index.record(withFormID: destination) else { return [] }
            let localized = owner.file.isLocalized
            var counts = BuildCounts()
            switch found.record.type {
            case "CELL":
                let cell = owner.interiorBuilder.findInteriorCell(
                    formID: destination,
                    localized: localized
                )
                return cell
                    .map { owner.referenceBuilder.collectReferences(in: $0, counts: &counts) } ?? []
            case "WRLD":
                guard
                    let name = owner.waterBuilder
                        .worldspaceIndexBuildingIfNeeded()[destination.rawValue]?
                        .editorID,
                    let world = attempt({
                        try owner.records.worldChildrenGroup(editorID: name, localized: localized)
                    })
                else { return [] }
                return host.persistentReferences(in: world, localized: localized)
            default:
                return []
            }
        }

        /// The door's teleport marker when it has one, else in front of the door.
        private func arrival(
            at door: PlacedReference,
            bases: [UInt32: ModelBase],
            in index: LoadOrderRecordIndex
        ) -> PlacedReference.Placement {
            if let marker = door.details.links["XRTM"].flatMap({ reference($0, in: index) }) {
                return marker.placement
            }
            let isAutomatic = bases[door.base.rawValue]?.isAutomaticDoor == true
            let settings = isAutomatic
                ? DoorSettings.resolve(store: GameSettingStore(plugins: owner.loadOrderPlugins))
                : nil
            return RandomDoorRules.landing(
                before: door.placement,
                distance: RandomDoorRules.landingDistance(
                    autoActivateDistance: settings?.autoActivateDistance
                )
            )
        }

        private func reference(
            _ key: ReferenceKey,
            in index: LoadOrderRecordIndex
        ) -> PlacedReference? {
            guard
                case let .plugin(name, objectID) = key,
                let formID = owner.formIDResolver.localFormID(
                    of: ResolvedFormID(plugin: name, objectID: objectID)
                )
            else { return nil }
            return reference(formID, in: index)
        }

        private func reference(
            _ formID: FormID,
            in index: LoadOrderRecordIndex
        ) -> PlacedReference? {
            guard
                let found = index.record(withFormID: formID),
                found.record.type == "REFR", !found.record.isDeleted
            else { return nil }
            return attempt { try found.decode(PlacedReference.init(record:)) }
        }
    }
}
