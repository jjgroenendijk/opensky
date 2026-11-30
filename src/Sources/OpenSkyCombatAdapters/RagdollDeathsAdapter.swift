import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyCells
import OpenSkyCombat
public import OpenSkyCombatInterface
import OpenSkyCrimeInterface
import OpenSkyEffects
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyMenusInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRendering
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `RagdollDeathsAdapter` reads from the session.
@MainActor
public protocol RagdollDeathsHost: AnyObject, SendableMetatype {
    var actorValues: any ActorValuePort { get }
    var containerMenu: any ContainerMenuPort { get }
    var effectsWorld: any EffectsWorldPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var inventory: any InventoryPort { get }
    var magic: any MagicPort { get }
    var magicWorld: any MagicWorldPort { get }
    var scripts: any ScriptPort { get }
    var storyWorld: any StoryWorldPort { get }
    var streamer: any CellStreamerPort { get }
    var combatRecords: (any CombatRecordsPort)? { get }
    var worldState: any WorldStateStorePort { get }
}

/// Part of `RagdollWorldAdapter`, over its own narrow host.
public struct RagdollDeathsAdapter {
    public let game: any RagdollDeathsHost
    let poseReads: RagdollPoseReadsAdapter
}

extension RagdollDeathsAdapter {
    public func queueActorDeathEvents(for key: ReferenceKey, killer: ReferenceKey?) -> Int {
        if game.scripts.bridge?.silentDeath != key {
            game.storyWorld.reportKill(victim: key, killer: killer)
        }
        game.scripts.bridge?.recordKill(victim: key, killer: killer)
        game.magic.soulTrapping.noteDeath(of: key, killer: killer)
        if killer == .player {
            countKill(of: key)
        }
        clearLocations(afterDeathOf: key)
        grantDeathItem(to: key)
        return game.scripts.runtime?.queueActorDeath(actor: key, killer: killer) ?? 0
    }

    /// A boss's death runs the boss check of its locations
    /// (docs/engine/cleared-locations.md).
    private func clearLocations(afterDeathOf victim: ReferenceKey) {
        guard let store = game.combatRecords?.locationStore, let bridge = game.scripts.bridge
        else { return }
        let world = game.worldState
        let streamer = game.streamer
        let enable = EnableParentResolver(
            delta: { world.delta(for: $0) },
            parent: { streamer.referenceEntry(formID: $0) }
        )
        let state = { (boss: ReferenceKey) -> LocationBossState in
            let enabled = streamer.referenceEntry(key: boss).map { enable.isEnabled($0) }
                ?? (world.component(ReferenceEnableState.self, for: boss)?.isEnabled != false)
            guard enabled else { return .disabled }
            let dead = boss == victim
                || world.component(ActorDeathState.self, for: boss)?.isDead == true
            return dead ? .dead : .alive
        }
        for location in store.locations(withBoss: victim)
            where store.clearedState(of: location, boss: state) == true
        {
            bridge.markLocationCleared(
                ReferenceKey(resolved: location), isClearable: store.isClearable(location)
            )
        }
    }

    private func countKill(of victim: ReferenceKey) {
        guard let holder = poseReads.holder(of: victim) else { return }
        let magicWorld = game.magicWorld
        let bridge = game.scripts.bridge
        let bunnies = game.combatRecords?.miscStatSources.bunnyFaction
        let stats = KillStats.stats(
            hasKeyword: { magicWorld.actorHasKeyword($0, on: holder) },
            isBunny: bunnies.flatMap { bridge?.isInFaction(victim, faction: $0) } ?? false,
            inBeastForm: bridge?.scriptedState(of: .player)
                .flag(ScriptedStateName.beastForm) == true
        )
        for stat in stats {
            game.worldState.incrementMiscStat(stat)
        }
    }

    /// The death item rolls at the actor's own level (docs/engine/leveled-lists.md).
    private func grantDeathItem(to key: ReferenceKey) {
        guard
            let values = game.actorValues.runtime,
            let holder = poseReads.holder(of: key)
        else { return }
        game.inventory.deathItems.grantDeathItem(
            to: key,
            actorLevel: values.baseline(of: holder).level
        )
    }

    var selectedRagdollActor: ReferenceKey? {
        let streamer = game.streamer
        if
            let target = streamer.interactionTarget,
            let entry = streamer.referenceEntry(formID: target.interaction.reference),
            entry.placedActor != nil
        {
            return entry.key
        }
        return playerFeetPosition.flatMap { streamer.nearestActorEntry(to: $0)?.key }
    }

    var playerFeetPosition: SIMD3<Float>? {
        game.gameSession?.walkController.feetPosition
    }

    /// An ACHR's holder re-derives its baseline from the NPC_'s CNTO list, as
    /// a chest's does, so the corpse needs no new menu.
    public func searchCorpse(_ key: ReferenceKey) -> Bool {
        let streamer = game.streamer
        guard
            game.inventory.runtime != nil,
            let actor = streamer.referenceEntry(key: key)?.placedActor
        else { return false }
        game.containerMenu.target(
            InventoryHolder(
                key: key, owner: .actor(base: actor.base), cell: streamer.cellLocation(of: key)
            ),
            name: "Corpse \(key.description)"
        )
        return true
    }

    /// The race's open loot sound plays at the corpse, its close one at the player
    /// (docs/engine/actor-sounds.md#loot-sounds).
    public func playLootSound(of key: ReferenceKey, closing: Bool) {
        guard
            let sound = Self.lootSound(of: game.effectsWorld.race(of: key), closing: closing),
            let position = closing ? playerFeetPosition : corpsePosition(of: key)
        else { return }
        game.gameSession?.soundDirector?.playSound(
            formID: sound, source: closing ? .player : key, at: position
        )
    }

    static func lootSound(of race: Race?, closing: Bool) -> FormID? {
        closing ? race?.details.closeLootSound : race?.details.openLootSound
    }

    func corpsePosition(of key: ReferenceKey) -> SIMD3<Float>? {
        game.streamer.npcTransform(for: key)?.position
            ?? game.streamer.referenceEntry(key: key)?.placedActor?.placement.position
    }
}
