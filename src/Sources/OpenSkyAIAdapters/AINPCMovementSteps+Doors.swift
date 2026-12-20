// The lock and owner check a walking actor's path runs on each door and obstacle reference
// it would cross (docs/skyrim/ai/navigation.md#search).

import OpenSkyAIPackages
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyRuntimeState
import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState

extension AINPCMovementSteps {
    enum DoorChecks {
        static func register(on streamer: any NPCMovementHooks, hosts: any AIWorldHosts) {
            streamer.npcRefusedDoors = { [weak hosts] actor, doors in
                guard let hosts else { return [] }
                let check = Check(hosts: hosts, actor: actor)
                return Set(doors.filter { !check.mayPass($0) })
            }
        }
    }

    /// One actor's check, reading its inventory and memberships only when a lock asks.
    final class Check {
        let hosts: any AIWorldHosts
        let actor: ReferenceKey
        let inCombat: Bool
        private var inventory: InventoryConditionResolution?

        init(hosts: any AIWorldHosts, actor: ReferenceKey) {
            self.hosts = hosts
            self.actor = actor
            inCombat = hosts.combat.loop?.phase(of: actor)?.isEngaged == true
        }

        func mayPass(_ reference: FormID) -> Bool {
            guard let entry = hosts.streamer.referenceEntry(formID: reference) else { return false }
            let placed = entry.placedReference
            let door = placed.flatMap { hosts.streamer.placedRecords?.doorBase($0.base) }
            let lock = ReferenceLockState.resolve(
                baseline: placed?.lock,
                delta: hosts.worldState.component(ReferenceLockState.self, for: entry.key)
            )
            var facts = ActorDoorFacts()
            facts.isPresent = hosts.worldState.resolvedState(for: entry).enableState.isEnabled
            facts.isDoor = door != nil
            facts.isInaccessible = placed?.isInaccessible == true
            facts.isClosedInCombat = door?.isClosedInCombat == true
            facts.isLocked = lock?.isLocked == true
            facts.key = lock?.key
            return ActorDoorRule.mayPass(
                facts, inCombat: inCombat, owns: { self.owns(placed) }, carries: carries
            )
        }

        private func carries(_ key: FormID) -> Bool {
            let items = inventory ?? hosts.runtimeState.conditionContext().inventory
            inventory = items
            return (items.count(of: key, in: actor) ?? 0) > 0
        }

        /// The reference's `XOWN` is the actor's base, or a faction the actor holds at
        /// least the `XRNK` rank in.
        private func owns(_ reference: PlacedReference?) -> Bool {
            guard let owner = reference?.owner, !owner.isNull else { return false }
            let base = hosts.streamer.residents.residentActorEntry(key: actor)?.placedActor?.base
            if owner == base {
                return true
            }
            guard
                let bridge = hosts.scripts.bridge,
                let faction = bridge.referenceKey(forFormID: owner),
                case let rank?? = bridge.factionRank(of: actor, in: faction)
            else { return false }
            return Int32(rank) >= (reference?.ownerFactionRank ?? 0)
        }
    }
}
