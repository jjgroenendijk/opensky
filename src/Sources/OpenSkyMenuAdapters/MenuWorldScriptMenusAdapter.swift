import Foundation
import OpenSkyActorsInterface
import OpenSkyAgentControl
import OpenSkyAudio
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyLaunch
import OpenSkyLoading
import OpenSkyMagicInterface
import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyPlayer
import OpenSkyProgressionInterface
public import OpenSkyQuestsInterface
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkySaveInterface
public import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState

/// What `MenuWorldScriptMenusAdapter` reads from the session.
@MainActor
public protocol MenuWorldScriptMenusHost: AnyObject, SendableMetatype {
    var containerMenu: any ContainerMenuPort { get }
    var hud: any HUDPort { get }
    var inventory: any InventoryPort { get }
    var magic: any MagicPort { get }
    var mapMenu: any MapMenuPort { get }
    var mapWorld: any MapWorldPort { get }
    var menuScreens: any MenuScreensPort { get }
    var raceMenu: any RaceMenuPort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
    var menuRecords: (any MenuRecordsPort)? { get }
    var worldState: any WorldStateStorePort { get }
}

/// Part of `MenuWorldAdapter`, over its own narrow host.
public struct MenuWorldScriptMenusAdapter {
    public let game: any MenuWorldScriptMenusHost
    public let state: MenuPartState
    public let skillsRace: MenuWorldSkillsRaceAdapter
    public let teleports: MenuWorldTeleportsAdapter
}

extension MenuWorldScriptMenusAdapter {
    public func showRaceMenu(limited: Bool) {
        game.raceMenu.open(limited: limited)
    }

    public func setRaceMenuPrecached(_ isOn: Bool) {
        if isOn {
            skillsRace.precacheRaceMenu()
        } else {
            state.isRaceMenuPrecached = false
        }
    }

    public func fastTravel(to marker: ReferenceKey) -> Bool {
        guard game.mapMenu.select(key: marker) else { return false }
        game.mapMenu.travelToSelected(byScript: true)
        return true
    }

    public func setFastTravelEnabled(_ enabled: Bool) {
        game.mapMenu.fastTravelEnabled = enabled
    }

    public func setHUDCartMode(_ enabled: Bool) {
        game.hud.setCartMode(enabled)
    }

    var isFastTravelEnabled: Bool {
        game.mapMenu.fastTravelEnabled
    }

    public func canFastTravel(to marker: ReferenceKey) -> Bool {
        game.mapMenu.canTravel(to: marker)
    }

    public func addToMap(_ marker: ReferenceKey, allowFastTravel: Bool) {
        game.mapMenu.addToMap(marker, allowFastTravel: allowFastTravel)
    }

    public func isMapMarkerVisible(_ marker: ReferenceKey) -> Bool {
        game.mapMenu.isVisible(marker)
    }

    public func race(of actor: ReferenceKey) -> FormID? {
        if actor == .player {
            return skillsRace.playerIdentity?.race
        }
        guard
            let base = game.scripts.bridge?.baseObject(of: actor),
            let records = skillsRace.identityRecords
        else { return nil }
        let roll = game.worldState.leveledRoll(
            of: actor,
            base: base,
            with: records.templates.leveling
        )
        return records.race(ofBase: base, roll: roll)
    }

    /// A nil `race` gives the first race back. Nothing changes for a dead actor or for the race
    /// the actor has (docs/skyrim/magic/archetypes.md#summons-races-and-feeding).
    @discardableResult
    public func setRace(of actor: ReferenceKey, to race: FormID?) -> Bool {
        guard game.worldState.delta(for: actor)?.component(ActorDeathState.self)?.isDead != true
        else { return false }
        guard actor == .player else { return setNPCRace(of: actor, to: race) }
        guard var identity = skillsRace.playerIdentity else { return false }
        let original = state.originalPlayerRace ?? identity.race
        guard let wanted = race ?? state.originalPlayerRace, wanted != identity.race
        else { return true }
        state.originalPlayerRace = wanted == original ? nil : original
        identity.race = wanted
        skillsRace.applyPlayerIdentity(identity)
        game.scripts.runtime?.queueRaceSwitchComplete(actor: .player)
        return true
    }

    /// The changed state builds the body again, with the gear the actor wears. The race goes to
    /// the actor's base; a leveled actor has a base of its own.
    private func setNPCRace(of actor: ReferenceKey, to race: FormID?) -> Bool {
        guard
            let base = game.scripts.bridge?.baseObject(of: actor),
            let old = self.race(of: actor), let own = self.race(ofBase: base, of: actor)
        else { return false }
        let wanted = race ?? own
        let holder = ActorValueHolder(
            key: actor, subject: .actor(base: base), cell: game.streamer.cellLocation(of: actor)
        )
        guard wanted != old else { return true }
        let changed = leveledActorBase(of: actor, base: base) == nil ? base : nil
        if let changed {
            forgetRace(ofBase: changed)
        }
        // The write builds the body again, also when another actor of the base held the race.
        game.worldState.set(
            ActorRaceState(race: wanted, base: changed), for: actor, in: holder.cell
        )
        if wanted == own {
            game.worldState.reset(.actorRace, for: actor)
        }
        game.scripts.bridge?.publishLeveledEdits()
        game.magic.itemUse.changeRace(of: holder, from: old, to: wanted)
        game.scripts.runtime?.queueRaceSwitchComplete(actor: actor)
        return true
    }

    private func forgetRace(ofBase base: FormID) {
        for key in game.worldState.sortedDirtyKeys()
            where game.worldState.component(ActorRaceState.self, for: key)?.base == base
        {
            game.worldState.reset(.actorRace, for: key)
        }
    }

    /// The race of the records of `actor`, whatever race a script gave it.
    private func race(ofBase base: FormID, of actor: ReferenceKey) -> FormID? {
        guard let records = skillsRace.identityRecords else { return nil }
        let roll = game.worldState.leveledRoll(
            of: actor, base: base, with: records.templates.leveling
        )
        return records.race(ofBase: base, roll: roll.withFirstRace)
    }

    public func sex(ofBase base: FormID) -> Int? {
        let isFemale = base == MenuRecordData.playerBase
            ? skillsRace.playerIdentity?.isFemale : skillsRace.identityRecords?
            .isFemale(ofBase: base)
        return isFemale.map { $0 ? 1 : 0 }
    }

    public func race(ofBase base: FormID) -> FormID? {
        base == MenuRecordData.playerBase
            ? skillsRace.playerIdentity?.race : skillsRace.identityRecords?.race(ofBase: base)
    }

    public func recordFlags(ofBase base: FormID) -> ActorBase.Flags? {
        skillsRace.identityRecords?.templates.actors[base.rawValue]?.flags
    }

    /// The `ACBS` flags of the NPC the actor was rolled from.
    public func recordFlags(of actor: ReferenceKey) -> ActorBase.Flags? {
        let base = actor == .player
            ? MenuRecordData.playerBase : game.scripts.bridge?.baseObject(of: actor)
        return base.flatMap { recordFlags(ofBase: leveledBase(of: actor, base: $0) ?? $0) }
    }

    /// The `ATKD` attacks the actor uses while its race is `race`.
    public func attacks(of actor: ReferenceKey, race: FormID?) -> [RaceAttack] {
        let base = actor == .player
            ? MenuRecordData.playerBase : game.scripts.bridge?.baseObject(of: actor)
        guard let base, let resolver = game.menuRecords?.actorValueBaselines?.resolver
        else { return [] }
        let roll = game.worldState.leveledRoll(
            of: actor, base: base, with: resolver.templates.leveling
        )
        return resolver.rolling(roll).attacks(base: base, race: race)
    }

    public func leveledBase(of actor: ReferenceKey, base: FormID) -> FormID? {
        guard let templates = rolledTemplates(of: actor, base: base) else { return base }
        return templates.leveledBase(of: base)
    }

    public func leveledActorBase(of actor: ReferenceKey, base: FormID) -> LeveledActorBase? {
        guard
            let records = skillsRace.identityRecords,
            records.templates.actors[base.rawValue] != nil
        else { return nil }
        let roll = game.worldState.leveledRoll(
            of: actor, base: base, with: records.templates.leveling
        )
        guard
            let picked = records.templates.rolling(roll).leveledBase(of: base), picked != base
        else { return nil }
        return LeveledActorBase(
            placed: base,
            sex: records.isFemale(ofBase: base, roll: roll).map { $0 ? 1 : 0 },
            race: records.race(ofBase: base, roll: roll),
            voiceType: records.voiceType(ofBase: base, roll: roll),
            baseData: LeveledActorBase.BaseData(
                name: game.mapWorld.text(records.name(of: base, roll: roll)),
                isPicked: records.templates.leveledTemplateFlags(of: base)?
                    .contains(.useBaseData) == true
            )
        )
    }

    /// Nil only for an actor whose template chain ends at nothing.
    public func storedNPC(of actor: ReferenceKey, base: FormID) -> FormID? {
        guard
            let templates = rolledTemplates(of: actor, base: base),
            templates.actors[base.rawValue] != nil
        else { return base }
        return templates.storedNPC(of: base)
    }

    private func rolledTemplates(of actor: ReferenceKey, base: FormID) -> ActorTemplateResolver? {
        guard let templates = game.menuRecords?.actorValueBaselines?.resolver?.templates
        else { return nil }
        let roll = game.worldState.leveledRoll(of: actor, base: base, with: templates.leveling)
        return templates.rolling(roll)
    }

    public func recordShouts(ofBase base: FormID) -> [ReferenceKey] {
        guard
            let spells = skillsRace.identityRecords?.templates.actors[base.rawValue]?.spells,
            let bridge = game.scripts.bridge
        else { return [] }
        let shouts = game.magic.shouts
        return spells.compactMap(bridge.referenceKey(forFormID:)).filter { shouts[$0] != nil }
    }

    public func shoutWordSlots() -> [ReferenceKey: [ReferenceKey?]] {
        game.magic.shouts.mapValues { shout in
            shout.words.map { slot in
                slot.spell == nil ? nil : slot.word.map { ReferenceKey(resolved: $0.id) }
            }
        }
    }

    /// The names the journal's "Favorite" stats show: the magic ones, and the weapon.
    public func journalFavorites(_ stats: MiscStatsState) -> [String: String] {
        JournalReads(owner: self).journalFavorites(stats)
    }

    public func voiceType(ofBase base: FormID) -> FormID? {
        skillsRace.identityRecords?.voiceType(ofBase: base)
            ?? game.streamer.placedRecords?.voiceType(ofActivator: base)
    }

    public func giftFilter(ofBase base: FormID) -> FormID? {
        skillsRace.identityRecords?.templates.actors[base.rawValue]?.details.giftFilter
    }

    public func name(of form: FormID) -> String? {
        if form == MenuRecordData.playerBase {
            return skillsRace.playerIdentity?.name
        }
        if let name = game.mapWorld.text(skillsRace.identityRecords?.name(of: form)) {
            return name
        }
        if let item = game.inventory.runtime?.inventory.baselines.items.definition(form) {
            return game.mapWorld.text(item.name)
        }
        guard
            let key = game.scripts.bridge?.referenceKey(forFormID: form),
            case let .plugin(plugin, objectID) = key
        else { return nil }
        let location = ResolvedFormID(plugin: plugin, objectID: objectID)
        return game.mapWorld.text(
            game.menuRecords?.locationStore?.location(location)?.location.name
        )
    }

    public func movePlayer(
        to target: ReferenceKey, offset: SIMD3<Float>, matchesRotation: Bool
    ) {
        // An item in a container has no place of its own.
        let target = game.inventory.runtime?.inventory.holder(of: target)?.key ?? target
        guard
            let placed = game.scripts.bridge?.placement(of: target), placed.location != nil
        else {
            game.hud.showNotification("MoveTo: \(target) stands in no cell")
            return
        }
        teleports.movePlayerNextFrame(
            to: placed, offset: offset,
            heading: matchesRotation ? placed.state.transform.rotation.z : nil,
            seat: placed.state.isVisible ? target : nil
        )
    }

    public func openInventory(of actor: ReferenceKey) {
        game.containerMenu.openInventory(of: actor)
    }

    public func showTrainingMenu(trainer: ReferenceKey) {
        game.menuScreens.training.open(trainer: trainer)
    }

    public func showGiftMenu(
        actor: ReferenceKey, giving: Bool, filter: [ReferenceKey?]?, showsStolenItems: Bool
    ) -> UInt64? {
        let request = GiftMenuRequest(
            giving: giving, filter: filter.map { Set($0.compactMap(\.self)) },
            showsStolenItems: showsStolenItems
        )
        return game.menuScreens.gift.openForScript(actor: actor, request: request)
    }
}

extension MenuWorldScriptMenusAdapter {
    /// Builds the journal favourites.
    struct JournalReads {
        let owner: MenuWorldScriptMenusAdapter
    }
}

extension MenuWorldScriptMenusAdapter.JournalReads {
    /// The names the journal's "Favorite" stats show: the magic ones, and the weapon.
    func journalFavorites(_ stats: MiscStatsState) -> [String: String] {
        var favorites = owner.game.magic.magicMenu.favoriteTexts(stats)
        if
            let weapon = MiscStats.favorite(of: stats.recentUses[.weapon] ?? []),
            let form = owner.game.scripts.bridge?.localFormID(of: weapon),
            case let name = owner.game.inventory.name(of: form), !name.isEmpty
        {
            favorites[FavoriteUse.weapon.statName] = name
        }
        return favorites
    }
}
