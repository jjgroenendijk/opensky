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
            streamer.npcDoorRules = { [weak hosts] actor, doors, isCombat in
                guard let hosts else { return NavigationDoorRules() }
                let check = Check(hosts: hosts, actor: actor, isCombat: isCombat)
                return NavigationDoorRules(
                    refused: Set(doors.filter { !check.mayPass($0) }),
                    ignoresMinimalUse: check.isPlayers
                )
            }
            streamer.npcUseDoor = { [weak hosts] actor, door in
                guard let hosts, let entry = hosts.streamer.referenceEntry(formID: door)
                else { return }
                let base = entry.placedReference?.base
                let door = base.flatMap { hosts.streamer.placedRecords?.doorBase($0) }
                if let sound = door?.sounds?.activation, let placed = entry.placedReference {
                    hosts.audio.soundDirector?.playSound(
                        formID: sound, source: entry.key, at: placed.placement.position
                    )
                }
                _ = hosts.scripts.bridge?.activate(entry.key, by: actor, togglesOpen: true)
            }
        }
    }

    /// One actor's check, reading its inventory and memberships only when a lock asks.
    final class Check {
        let hosts: any AIWorldHosts
        /// Whose keys and factions count: the actor's, or the player's while it follows them.
        let checked: ReferenceKey
        let isSearching: Bool
        let forcesLocks: Bool
        private var inventory: InventoryConditionResolution?

        var isPlayers: Bool {
            checked == .player
        }

        init(hosts: any AIWorldHosts, actor: ReferenceKey, isCombat: Bool) {
            self.hosts = hosts
            checked = !isCombat && hosts.packages.followsPlayer(actor) ? .player : actor
            isSearching = isCombat && hosts.combat.loop?.phase(of: actor) == .searching
            forcesLocks = hosts.crime.answersAlarmAsGuard(actor)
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
            facts.lockLevel = lock?.level ?? 0
            facts.key = lock?.key
            return ActorDoorRule.mayPass(
                facts, isSearching: isSearching, forcesLocks: forcesLocks,
                owns: { self.owns(placed) }, carries: carries
            )
        }

        private func carries(_ key: FormID) -> Bool {
            let items = inventory ?? hosts.runtimeState.conditionContext().inventory
            inventory = items
            return (items.count(of: key, in: checked) ?? 0) > 0
        }

        /// The reference's `XOWN` is the base of the checked actor, or a faction it holds at
        /// least the `XRNK` rank in.
        private func owns(_ reference: PlacedReference?) -> Bool {
            guard let owner = reference?.owner, !owner.isNull else { return false }
            let base = isPlayers ? MenuRecordData.playerBase
                : hosts.streamer.residents.residentActorEntry(key: checked)?.placedActor?.base
            if owner == base {
                return true
            }
            guard
                let bridge = hosts.scripts.bridge,
                let faction = bridge.referenceKey(forFormID: owner),
                case let rank?? = bridge.factionRank(of: checked, in: faction)
            else { return false }
            return Int32(rank) >= (reference?.ownerFactionRank ?? 0)
        }
    }
}
