public import Foundation
import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyAudio
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyDialogueInterface
import OpenSkyFactionsInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyMenusInterface
import OpenSkyPerceptionInterface
import OpenSkyPlayer
import OpenSkyQuestsInterface
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyRuntimeState
import OpenSkySave
public import OpenSkySaveInterface
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWeather
import OpenSkyWorld
import OpenSkyWorldConditions
import OpenSkyWorldInterface
import OpenSkyWorldState

/// What `RuntimeStateSaveContentsAdapter` reads from the session.
@MainActor
public protocol RuntimeStateSaveContentsHost: AnyObject, SendableMetatype {
    var combat: any CombatPort { get }
    var combatWorld: any CombatWorldPort { get }
    var crime: any CrimePort { get }
    var gameSession: (any GameSessionPort)? { get }
    var magic: any MagicPort { get }
    var ragdoll: any RagdollPort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
    var worldState: any WorldStateStorePort { get }
}

/// Part of `RuntimeStateWorldAdapter`, over its own narrow host.
public struct RuntimeStateSaveContentsAdapter {
    public let game: any RuntimeStateSaveContentsHost
    public let running: any RuntimeStateRunningStateHost
    public let actors: any RuntimeStatePackageProgressHost & RuntimeStateRideHost
    public let core: RuntimeStateCoreAdapter
    public let sessionClock: RuntimeStateSessionClockAdapter
    public let now: () -> Date
}

extension RuntimeStateSaveContentsAdapter {
    public func saveSlots() async throws -> [String] {
        try await core.store().readSlots()
    }

    public func saveSession(slot: String) async throws {
        try await saveSession(slot: slot, summary: nil, thumbnail: nil)
    }

    public func saveSession(
        slot: String,
        summary: SaveSummary?,
        thumbnail: SaveThumbnail?
    ) async throws {
        let contents = sessionContents(summary: summary, thumbnail: thumbnail)
        let store = try await core.store()
        try await store.write(contents, fingerprint: core.pluginFingerprint(), toSlot: slot)
    }

    /// The session as a save holds it. Arrows in flight and falling corpses are
    /// dropped first: a save that kept them would freeze an arrow in the air.
    public func sessionContents(
        summary: SaveSummary?,
        thumbnail: SaveThumbnail?
    ) -> OpenSkySaveContents {
        game.streamer.persistNPCMovementForSave()
        game.combatWorld.run(game.combat.prepareForPersistence())
        storeRuntimeExtras()
        RuntimeStatePackageProgressSave.store(from: actors)
        RuntimeStateRideSave.store(from: actors)
        game.streamer.storeObjectBodies()
        game.ragdoll.storeDyingTimes()
        game.ragdoll.storeRagdolls()
        game.ragdoll.storeCorpseRises()
        return OpenSkySaveContents(
            snapshot: game.worldState.snapshot(),
            metadata: SaveCreationMetadata(
                creationTimestamp: UInt64(max(0, now().timeIntervalSince1970)),
                appVersion: SaveAppVersion.current
            ),
            clock: game.gameSession?.gameClock,
            scripts: game.scripts.runtime?.instanceStates() ?? [],
            timers: game.scripts.runtime?.timerStates() ?? [],
            calls: game.scripts.runtime?.callStates() ?? .empty,
            summary: summary,
            thumbnail: thumbnail,
            playerPlace: sessionClock.playerPlace(), weather: savedWeather()
        )
    }

    func savedWeather() -> SavedWeather<ReferenceKey>? {
        guard let bridge = game.scripts.bridge else { return nil }
        return game.gameSession?.weather?.savedWeather()?
            .mapped(bridge.referenceKey(forFormID:))
    }

    /// Puts the weather of a save back; its visual effect then starts again at the beginning
    /// (docs/skyrim/sky/weather-events.md#when-the-weather-lets-go).
    func loadWeather(_ saved: SavedWeather<ReferenceKey>?) {
        guard let saved, let bridge = game.scripts.bridge else { return }
        game.gameSession?.weather?.loadWeather(saved.mapped(bridge.localFormID(of:)))
    }

    /// An imported Skyrim save is written as an ordinary slot, so it loads through
    /// the one restore path.
    public func writeImported(_ contents: OpenSkySaveContents, slot: String) async throws {
        let store = try await core.store()
        try await store.write(contents, fingerprint: core.pluginFingerprint(), toSlot: slot)
    }

    public func saveListings() async throws -> [OpenSkySaveSlotListing] {
        try await core.store().readListings()
    }

    public func deleteSave(slot: String) async throws {
        try await core.store().remove(slot: slot)
    }

    private enum Extra {
        static let shoutCooldown = "engine:shoutCooldown"
        static let shoutCooldownLength = "engine:shoutCooldownLength"
        static let jailNonViolent = "engine:jailNonViolentGold"
        static let jailViolent = "engine:jailViolentGold"
        static let jailDays = "engine:jailDays"
        static let jailHidesQuestItems = "engine:jailHidesQuestItems"
        static let jailFaction = "engine:jailFaction"
        static let jailMarker = "engine:jailMarker"
        static let jailBelongings = "engine:jailBelongings"
        static func jailOutfit(_ index: Int) -> String {
            "engine:jailOutfit\(index)"
        }
    }

    /// Writes the state just before the snapshot is taken.
    public func storeRuntimeExtras() {
        RuntimeStateRunningStateSave.store(from: running)
        RuntimeStateFriendlyHitsSave.store(
            game.combat.loop?.friendlyHitAges() ?? [:], in: game.worldState
        )
        guard let bridge = game.scripts.bridge else { return }
        bridge.storeWaitingResets()
        let shout = game.magic.shoutMachine
        let stay = game.crime.jailStay
        let outfit = stay?.outfit.compactMap(bridge.referenceKey(forFormID:)) ?? []
        bridge.updateScriptedState(of: .player) { state in
            let recovers = shout.cooldown > 0
            state.setValue(Extra.shoutCooldown, recovers ? shout.cooldown : nil)
            state.setValue(Extra.shoutCooldownLength, recovers ? shout.cooldownTotal : nil)
            state.setValue(Extra.jailNonViolent, stay.map { Float($0.nonViolentGold) })
            state.setValue(Extra.jailViolent, stay.map { Float($0.violentGold) })
            state.setValue(Extra.jailDays, stay.map { Float($0.sentenceDays) })
            state.setValue(Extra.jailHidesQuestItems, stay.map { $0.hidesQuestItems ? 1 : 0 })
            state.setForm(Extra.jailFaction, stay?.faction)
            state.setForm(Extra.jailMarker, stay?.exteriorMarker)
            state.setForm(Extra.jailBelongings, stay?.belongings)
            for index in 0 ..< max(outfit.count, Self.maximumOutfitPieces) {
                state.setForm(Extra.jailOutfit(index), index < outfit.count ? outfit[index] : nil)
            }
        }
    }

    /// Reads the state back after the world state of a save is restored.
    public func restoreRuntimeExtras() {
        RuntimeStateRunningStateSave.restore(into: running)
        let hits = RuntimeStateFriendlyHitsSave.take(from: game.worldState)
        game.combat.loop?.restoreFriendlyHits(hits)
        guard let bridge = game.scripts.bridge else { return }
        bridge.resumeWaitingResets()
        let state = bridge.scriptedState(of: .player)
        let cooldown = state.value(Extra.shoutCooldown) ?? 0
        game.magic.shoutVoice.restoreShoutCooldown(
            cooldown, of: state.value(Extra.shoutCooldownLength) ?? cooldown
        )
        guard
            let faction = state.form(Extra.jailFaction),
            let marker = state.form(Extra.jailMarker)
        else {
            game.crime.restoreJailStay(nil)
            return
        }
        let outfit = (0 ..< Self.maximumOutfitPieces).compactMap {
            state.form(Extra.jailOutfit($0)).flatMap(bridge.localFormID(of:))
        }
        game.crime.restoreJailStay(JailStay(
            faction: faction,
            nonViolentGold: Int32(state.value(Extra.jailNonViolent) ?? 0),
            violentGold: Int32(state.value(Extra.jailViolent) ?? 0),
            sentenceDays: Int(state.value(Extra.jailDays) ?? 0),
            exteriorMarker: marker,
            belongings: state.form(Extra.jailBelongings),
            outfit: outfit,
            arrestedIn: nil,
            hidesQuestItems: state.value(Extra.jailHidesQuestItems) != 0
        ))
    }

    /// A jail outfit has a few pieces; the slots past it are cleared on each save.
    private static let maximumOutfitPieces = 8
}
