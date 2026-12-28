// What a flight outside combat reads: the load doors near the actor, and how it senses a threat
// (docs/skyrim/combat/fleeing.md#outside-a-fight).

import OpenSkyActorsInterface
public import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// Part of `AIWorldAdapter`, over its hosts.
struct AIFlightAdapter {
    let hosts: any AIWorldHosts
    let packageMoves: AIPackageMovesAdapter
    let packageState: AIPackageStateAdapter

    func doors(for actor: ReferenceKey) -> [FlightDoor] {
        let streamer = hosts.streamer
        guard let lookup = streamer.placedRecords else { return [] }
        let opensDoors = hosts.effectsWorld.race(of: actor)?
            .flags.contains(.neverOpensDoors) != true
        let check = AINPCMovementSteps.Check(
            hosts: hosts, actor: actor, isCombat: false
        )
        let scenes = streamer.interiorScene.map { [$0] } ?? Array(streamer.composition.cells.values)
        return scenes.flatMap(\.doors).sorted { $0.reference.rawValue < $1.reference.rawValue }
            .compactMap { door -> FlightDoor? in
                guard
                    let placed = streamer.referenceEntry(formID: door.reference)?.placedReference,
                    let arrival = NPCDoorArrival.of(
                        placed, interiorCell: lookup.interiorCell(holding:),
                        worldspace: lookup.worldspaceEditorID(holding:)
                    ),
                    let space = space(of: arrival)
                else { return nil }
                return FlightDoor(
                    point: door.position, arrival: arrival.placement.position, space: space,
                    isUsable: opensDoors && check.mayPass(door.reference)
                )
            }
    }

    private func space(of arrival: NPCDoorArrival) -> NavigationTargetSpace? {
        if case let .interior(cell) = arrival.location {
            return .interior(cell)
        }
        return arrival.worldspace.flatMap {
            packageMoves.worldspaces?.formID(ignoringCaseOf: $0)
        }.map { .world($0) }
    }

    /// Nil when the threat is dead, disabled, or gone.
    func threat(_ threat: ReferenceKey, of actor: ReferenceKey) -> FlightThreatSense? {
        guard let feet = packageMoves.packageActorPosition(threat) else { return nil }
        if threat != .player {
            guard
                let entry = hosts.streamer.referenceEntry(key: threat),
                hosts.worldState.resolvedState(for: entry).enableState.isEnabled
            else { return nil }
        }
        guard hosts.worldState.component(ActorDeathState.self, for: threat)?.isDead != true else {
            return nil
        }
        return FlightThreatSense(
            feet: feet,
            isDetected: packageState.packageActorAwareness(of: actor, toward: threat) == .detected
        )
    }
}

extension AIWorlds {
    public func packageFlightDoors(for actor: ReferenceKey) -> [FlightDoor] {
        flights.doors(for: actor)
    }

    public func packageFlightThreat(
        _ threat: ReferenceKey, of actor: ReferenceKey
    ) -> FlightThreatSense? {
        flights.threat(threat, of: actor)
    }

    public func packageActorIsHostileToPlayer(_ actor: ReferenceKey) -> Bool {
        navigation.isHostile(actor)
    }
}
