// The idle markers near the player, and which sandboxing actor walks to which.
// See docs/skyrim/animation/idle-runtime.md.

import Foundation
import OpenSkyBehavior
import OpenSkyConditions
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
import OpenSkyRuntimeState
import OpenSkyWorldConditionFunctions
import OpenSkyWorldInterface
import simd

extension IdleCoordinator {
    /// The marker part of `IdleCoordinator`. It holds the markers and the claims'
    /// memory; the sessions it fills stay with the coordinator.
    final class IdleMarkerClaims {
        private(set) var markers: [IdleMarkerPlacement] = []
        /// `fAIMarkerDestinationRadius`: close enough to a marker to start idling.
        var arrivalRadius = IdleMarkerSettings.vanilla.arrivalRadius
        private var refreshAt: Float = 0
        /// The marker each sandboxing actor last left, which it does not take again at once.
        var previous: [ReferenceKey: IdleMarkerPlacement] = [:]
        /// The marker each actor left, and when another actor may take it.
        private var kept: [ReferenceKey: (marker: ReferenceKey, until: Float)] = [:]
        /// `idleAnimationTime` stands still while the game is paused.
        private static let keepSeconds: Float = 5
        /// Markers an actor could not path to, so it does not retry every frame.
        private var unreachable: [ReferenceKey: Set<ReferenceKey>] = [:]

        /// Reads the placed markers again once a second, or after the clock went back.
        func refresh(now: Float, store: IdleStore, placements: () -> [IdleReferencePlacement]?) {
            guard now >= refreshAt || now < refreshAt - 10 else { return }
            markers = (placements() ?? []).compactMap { placement in
                store.markers.resolve(placement.base, fromPlugin: placement.plugin).map {
                    IdleMarkerPlacement(
                        reference: placement.reference,
                        marker: $0,
                        position: placement.position,
                        heading: placement.heading
                    )
                }
            }
            .sorted { $0.reference < $1.reference }
            refreshAt = now + 1
        }

        /// The actor leaves `marker` and may come back to it for 5 seconds
        /// (docs/skyrim/ai/sandbox.md#a-centre-that-moves).
        func leave(_ marker: IdleMarkerPlacement, actor: ReferenceKey, now: Float) {
            previous[actor] = marker
            kept[actor] = (marker.reference, now + Self.keepSeconds)
        }

        /// The actors of a replaced session hold no claim in the next one.
        func forgetActors() {
            previous = [:]
            kept = [:]
            unreachable = [:]
        }

        func keeps(_ marker: ReferenceKey, actor: ReferenceKey, now: Float) -> Bool {
            kept[actor].map { $0.marker == marker && now < $0.until } ?? false
        }

        private func keptMarkers(besides actor: ReferenceKey, now: Float) -> [ReferenceKey] {
            kept.filter { $0.key != actor && now < $0.value.until }.map(\.value.marker)
        }

        /// The markers in `area` that nobody holds and `actor` can walk to. The marker it
        /// left last, and those too near to it, are left out.
        func open(
            for actor: ReferenceKey, in area: IdleSearchArea,
            sessions: [ReferenceKey: IdleCoordinator.Session], now: Float
        ) -> [IdleMarkerPlacement] {
            let claimed = Set(sessions.values.compactMap { $0.marker?.reference })
                .union(keptMarkers(besides: actor, now: now))
            let last = previous[actor]
            var area = area
            area.previous = last?.position
            return markers.filter { marker in
                !claimed.contains(marker.reference) && marker.reference != last?.reference
                    && unreachable[actor]?.contains(marker.reference) != true
                    && area.contains(marker.position)
            }
        }

        /// Sends each free sandboxing actor to the nearest free marker it can reach.
        func claim(
            actors: [ReferenceKey: IdleActorPresence],
            sessions: inout [ReferenceKey: IdleCoordinator.Session],
            world: any IdleWorld, now: Float
        ) {
            var claimed = Set(sessions.values.compactMap { $0.marker?.reference })
            for key in actors.keys.sorted() {
                guard
                    let actor = actors[key], sessions[key]?.marker == nil, !actor.isDead,
                    IdleCore.usesMarkers(actor.procedure), actor.area?.allowsMarkers != false
                else { continue }
                var area = actor.area
                // A sandbox that sends its actor back to the marker it left names that one.
                let last = previous[key].flatMap { $0.reference == area?.wanted ? nil : $0 }
                area?.previous = last?.position
                guard
                    let marker = IdleCore.nearestFreeMarker(
                        to: actor.feet, among: markers,
                        claimed: claimed.union(keptMarkers(besides: key, now: now)),
                        excluded: (unreachable[key] ?? []).union(last.map { [$0.reference] } ?? []),
                        area: area
                    )
                else { continue }
                let arrived = simd_distance(actor.feet, marker.position) <= arrivalRadius
                let walk: NPCMoveCommandResult = arrived ? .started : world.walkActor(
                    key, to: marker.position, heading: marker.heading, within: arrivalRadius
                )
                if walk != .started {
                    unreachable[key, default: []].insert(marker.reference)
                    continue
                }
                claimed.insert(marker.reference)
                previous[key] = nil
                var session = sessions[key] ?? IdleCoordinator.Session()
                session.marker = marker
                session.arrived = arrived
                session.faced = false
                sessions[key] = session
            }
        }
    }
}
