// A loaded NPC that reaches a load door on its route: on the arrival marker of a far cell
// that is not loaded, it leaves the loaded world and the off-screen schedule takes it over
// (docs/skyrim/ai/npc-door-travel.md#at-the-door).

import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

/// Where a load door puts whoever uses it.
nonisolated struct NPCDoorArrival: Equatable, Sendable {
    var location: CellSceneLocation
    /// The editor ID of an exterior `location`'s worldspace; nil for an interior.
    var worldspace: String?
    /// The arrival marker's position and heading, pitch and roll 0.
    var placement: PlacedReference.Placement

    /// The far side of `door`; nil for a door that leads nowhere.
    static func of(
        _ door: PlacedReference, interiorCell: (FormID) -> FormID?,
        worldspace: (FormID) -> String?
    ) -> Self? {
        guard let destination = door.teleportDestination else { return nil }
        let marker = destination.placement
        let placement = PlacedReference.Placement(
            position: marker.position, rotation: SIMD3(0, 0, marker.rotation.z)
        )
        if let cell = interiorCell(destination.door) {
            return Self(location: .interior(cell), worldspace: nil, placement: placement)
        }
        return Self(
            location: .exterior(CellCoordinate(containing: marker.position)),
            worldspace: worldspace(destination.door),
            placement: placement
        )
    }

    /// Whether the far cell is resident in the loaded world.
    func isLoaded(resident: Set<CellSceneLocation>, worldspace residentWorld: String?) -> Bool {
        guard resident.contains(location) else { return false }
        guard let worldspace else { return true }
        return worldspace.lowercased() == residentWorld?.lowercased()
    }
}

/// Moves a walker that used a load door into an unloaded cell out of the loaded world.
@MainActor
struct NPCDoorTravel {
    let hosts: any AIWorldHosts

    func cross(_ actor: ReferenceKey, door: FormID, cells: any NPCCellRebuilds) {
        let streamer = hosts.streamer
        guard
            let lookup = streamer.placedRecords,
            let entry = streamer.referenceEntry(formID: door),
            let reference = entry.placedReference
        else { return }
        if let sound = lookup.doorBase(reference.base)?.sounds?.activation {
            hosts.audio.soundDirector?.playSound(
                formID: sound, source: entry.key, at: reference.placement.position
            )
        }
        // The use closes a door that stands open, and the walker still goes through.
        var activation = hosts.worldState.resolvedState(for: entry).activation
        if activation.isOpen {
            activation.isOpen = false
            hosts.worldState.set(
                activation, for: entry.key, in: streamer.cellLocation(of: entry.key)
            )
        }
        guard
            let arrival = NPCDoorArrival.of(
                reference, interiorCell: lookup.interiorCell(holding:),
                worldspace: lookup.worldspaceEditorID(holding:)
            ),
            !arrival.isLoaded(
                resident: streamer.residentCellLocations, worldspace: streamer.residentWorldspace
            ),
            let bridge = hosts.scripts.bridge
        else { return }
        let drawing = cells.cellLocation(of: actor)
        noteLeaving(actor, through: reference, lookup: lookup)
        let scale = bridge.placement(of: actor)?.state.transform.scale ?? 1
        let placed = ReferenceTransformOverride(placement: arrival.placement, scale: scale)
        streamer.stopActor(actor)
        hosts.worldState.set(placed, for: actor, in: arrival.location)
        bridge.relocate(actor, to: arrival.location, worldspace: arrival.worldspace)
        if let drawing, drawing != arrival.location {
            cells.requestRebuild(of: drawing)
        }
    }

    /// A walker that leaves the loaded interior may lock its doors behind it.
    private func noteLeaving(
        _ actor: ReferenceKey, through door: PlacedReference, lookup: PlacedRecordLookup
    ) {
        let streamer = hosts.streamer
        guard
            let cell = lookup.interiorCell(holding: door.formID),
            let scene = streamer.interiorScene, scene.location == .interior(cell),
            let base = streamer.residents.residentActorEntry(key: actor)?.placedActor?.base
        else { return }
        let world = hosts.worldState
        let staying = scene.references.sortedActorEntries.filter { entry in
            entry.key != actor && world.resolvedState(for: entry).enableState.isEnabled
                && world.component(ActorDeathState.self, for: entry.key)?.isDead != true
        }.compactMap { $0.placedActor?.base }
        CellLockLists(
            worldState: hosts.worldState, streamer: streamer, bridge: hosts.scripts.bridge
        ).actorLeft(
            (actor, base), cell: cell,
            doors: scene.doors.compactMap { scene.references.entry(for: $0.reference)?.key },
            staying: staying
        )
    }
}
