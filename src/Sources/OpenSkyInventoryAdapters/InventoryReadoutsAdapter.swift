import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyFactionsInterface
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventory
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyMenusInterface
import OpenSkyPerceptionInterface
import OpenSkyPlayer
import OpenSkyProgressionInterface
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyRuntimeState
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorldConditions
import OpenSkyWorldInterface
public import OpenSkyWorldState

/// What `InventoryReadoutsAdapter` reads from the session.
@MainActor
public protocol InventoryReadoutsHost: AnyObject, SendableMetatype {
    var actorValues: any ActorValuePort { get }
    var actorWorld: any ActorWorldPort { get }
    var combat: any CombatPort { get }
    var crime: any CrimePort { get }
    var gameSession: (any GameSessionPort)? { get }
    var journal: any JournalPort { get }
    var magic: any MagicPort { get }
    var player: any PlayerPort { get }
    var progression: any ProgressionPort { get }
    var streamer: any CellStreamerPort { get }
    var worldState: any WorldStateStorePort { get }
}

/// Part of `InventoryWorldAdapter`, over its own narrow host.
public struct InventoryReadoutsAdapter {
    public let game: any InventoryReadoutsHost
}

extension InventoryReadoutsAdapter {
    /// A created alias reference has a spawn base; a placed one has its record's.
    var hidesQuestItems: Bool {
        game.crime.jailStay?.hidesQuestItems == true
    }

    public func questItemBases(exceptOfQuestsHolding target: ReferenceKey?) -> Set<FormID> {
        guard
            let references = game.journal.runtime?
                .questObjectReferences(exceptOfQuestsHolding: target)
        else { return [] }
        return Set(references.compactMap { key in
            if let spawn = game.worldState.component(ReferenceSpawnState.self, for: key) {
                return spawn.base
            }
            let entry = game.streamer.referenceEntry(key: key)
            return entry?.placedReference?.base
        })
    }

    var isPlayerSneaking: Bool {
        game.player.isSneaking
    }

    public func nearestActorEntry() -> RuntimeReferenceEntry? {
        guard let gameSession = game.gameSession else { return nil }
        return game.streamer.nearestActorEntry(to: gameSession.freeFlyCamera.position)
    }

    public func appearanceSkipReasons(forActor reference: FormID) -> [String] {
        game.streamer.appearanceSkipReasons(forActor: reference)
    }

    public func theftBounty(of item: FormID, from reference: ReferenceKey) -> Int32 {
        game.crime.theftBounty(of: item, from: reference)
    }

    public func enchantmentLine(of item: FormID, on owner: ReferenceKey) -> String? {
        game.magic.weaponEnchantments.enchantmentLine(
            of: item,
            on: game.actorWorld.actorValueHolder(for: owner)
        )
    }

    func refusesWornEnchantment(of item: FormID, on holder: InventoryHolder) -> Bool {
        game.magic.weaponEnchantments.refusesWornEnchantment(of: item, on: holder)
    }

    var enchantmentCacheReadout: EnchantmentCacheReadout {
        game.magic.weaponEnchantments.enchantmentCacheReadout
    }

    var gameDaysPassed: Float? {
        game.gameSession?.gameClock.daysPassed
    }

    var gameMonth: Int? {
        game.gameSession?.gameClock.month
    }

    public func skillName(at index: Int32) -> String {
        game.progression.shownSkillName(index)
    }

    public func playerSpeechSkill() -> Float? {
        guard let speech = ActorValueIdentity.index(named: "Speech") else { return nil }
        return game.actorValues.runtime?.value(at: speech, on: .player)
    }
}
