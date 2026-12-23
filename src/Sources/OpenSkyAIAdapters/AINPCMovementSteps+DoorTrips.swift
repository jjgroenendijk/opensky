// What a walker's trip through a load door asks of the session: the activate action, the use
// of the door, the fade, and how far ahead a leader lands
// (docs/skyrim/ai/npc-door-travel.md#at-the-door).

import OpenSkyAIPackages
import OpenSkyCombatInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyPhysics
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

extension AINPCMovementSteps {
    @MainActor
    struct DoorTrips {
        let hosts: any AIWorldHosts

        private static let activateAction = "ActionActivate"
        private static let fadeSeconds: Float = 0.5
        private static let summonedFadeSeconds: Float = 3

        static func register(on streamer: any NPCMovementHooks, hosts: any AIWorldHosts) {
            streamer.npcDoorTrips = NPCDoorTripHooks(
                isAutomatic: { [weak hosts] door in
                    hosts.map { Self(hosts: $0).isAutomatic(door) } ?? false
                },
                act: { [weak hosts] actor, door in
                    hosts.flatMap { Self(hosts: $0).act(actor, at: door) }
                },
                use: { [weak hosts] actor, door in
                    hosts.map { Self(hosts: $0).use(door, by: actor) }
                },
                fadeOut: { [weak hosts] actor, end in
                    hosts.map { Self(hosts: $0).fadeOut(actor, end: end) } ?? false
                },
                fadeBackIn: { [weak hosts] in hosts?.scripts.bridge?.fadeBodyBackIn($0) },
                leaderRoom: { [weak hosts] actor, door in
                    hosts.flatMap { Self(hosts: $0).room(of: actor, behind: door) }
                }
            )
        }

        private func isAutomatic(_ door: FormID) -> Bool {
            let base = hosts.streamer.referenceEntry(formID: door)?.placedReference?.base
            return base.flatMap { hosts.streamer.placedRecords?.doorBase($0) }?
                .isAutomaticDoor == true
        }

        /// The seconds the action plays; nil when no idle plays, as for a creature.
        private func act(_ actor: ReferenceKey, at door: FormID) -> Float? {
            guard
                let target = hosts.streamer.referenceEntry(formID: door)?.key,
                let report = hosts.idleWorld.idles.fireAction(
                    Self.activateAction, on: actor, target: target
                ),
                report.failure == nil
            else { return nil }
            return report.seconds
        }

        /// The use closes a door that stands open and opens a closed one. The walker goes
        /// through either way.
        private func use(_ door: FormID, by actor: ReferenceKey) {
            let streamer = hosts.streamer
            guard
                let entry = streamer.referenceEntry(formID: door),
                let reference = entry.placedReference
            else { return }
            let base = streamer.placedRecords?.doorBase(reference.base)
            if let sound = base?.sounds?.activation {
                hosts.audio.soundDirector?.playSound(
                    formID: sound, source: entry.key, at: reference.placement.position
                )
            }
            var activation = hosts.worldState.resolvedState(for: entry).activation
            if activation.isOpen {
                activation.isOpen = false
                hosts.worldState.set(
                    activation, for: entry.key, in: streamer.cellLocation(of: entry.key)
                )
            } else {
                streamer.actors.swingLoadDoor(door)
            }
            _ = hosts.scripts.bridge?.activate(entry.key, by: actor, togglesOpen: false)
        }

        private func fadeOut(_ actor: ReferenceKey, end: @escaping () -> Void) -> Bool {
            let isSummoned = hosts.magic.commanded.contains {
                $0.actor == actor && $0.kind == .summoned
            }
            return hosts.scripts.bridge?.fadeBodyOut(
                actor, seconds: isSummoned ? Self.summonedFadeSeconds : Self.fadeSeconds,
                finish: end
            ) ?? false
        }

        private func room(of leader: ReferenceKey, behind door: FormID) -> NPCLeaderRoom? {
            let reference = hosts.streamer.referenceEntry(formID: door)?.placedReference
            guard let marker = reference?.teleportDestination?.placement else { return nil }
            return NPCLeaderRoom(
                radius: radius(of: leader), followers: followers(of: leader).map(radius(of:)),
                heading: marker.rotation.z
            )
        }

        /// The followers of `leader` and their followers in turn, each once.
        private func followers(of leader: ReferenceKey) -> [ReferenceKey] {
            let commanders = hosts.combat.loop?.commanders ?? [:]
            var found: [ReferenceKey] = []
            var open = [leader]
            while !open.isEmpty {
                let next = open.removeFirst()
                let direct = hosts.packages.followers(of: next)
                    + commanders.filter { $0.value == next }.keys.sorted()
                for actor in direct where actor != leader && !found.contains(actor) {
                    found.append(actor)
                    open.append(actor)
                }
            }
            return found
        }

        private func radius(of actor: ReferenceKey) -> Float {
            guard let body = hosts.actorWorld.combatActor(key: actor) else {
                return PlayerCapsule.standard.radius
            }
            return body.capsule.radius * max(body.scale, 0)
        }
    }
}
