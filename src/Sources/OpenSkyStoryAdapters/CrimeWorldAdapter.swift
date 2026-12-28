// App side of `CrimeCoordinator`: builds it from the provider, attaches the
// perception pass as its witnesses, and answers `CrimeSessionWorld` from the
// session systems. The rules live in the coordinator (docs/opensky/core/coordinators.md).

import OpenSkyActorsInterface
import OpenSkyAIPackages
public import OpenSkyCells
import OpenSkyCombatInterface
public import OpenSkyCrime
public import OpenSkyCrimeInterface
import OpenSkyDialogue
import OpenSkyFactionsInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyPlayer
import OpenSkyQuestsInterface
import OpenSkyRendering
public import OpenSkySessionInterface
import OpenSkyWorld
public import OpenSkyWorldInterface
public import OpenSkyWorldState
import simd

/// What `CrimeWorldAdapter` reads from the session. `GameViewController` conforms.
@MainActor
public protocol CrimeWorldHost: AnyObject, SendableMetatype {
    var dialogueWorld: any DialogueWorldPort { get }
    var storyWorld: any StoryWorldPort { get }
    var factions: any FactionPort { get }
    var hud: any HUDPort { get }
    var inventory: any InventoryPort { get }
    var inventoryWorld: any InventoryWorldPort { get }
    var magic: any MagicPort { get }
    var mapWorld: any MapWorldPort { get }
    var perception: any PerceptionPort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
    var worldState: any WorldStateStorePort { get }
}

/// Answers `CrimeSessionWorld` from the session systems `game` owns.
/// Every host a `CrimeWorldAdapter` part reads, all one object.
public typealias CrimeWorldHosts =
    CrimeActorsHost & CrimeFactionsHost & CrimeJailHost & CrimeWorldHost

public final class CrimeWorldAdapter {
    public let game: any CrimeWorldHost

    let hosts: any CrimeWorldHosts

    public var factions: CrimeFactionsAdapter {
        CrimeFactionsAdapter(game: hosts)
    }

    public var jail: CrimeJailAdapter {
        CrimeJailAdapter(game: hosts)
    }

    public var actors: CrimeActorsAdapter {
        CrimeActorsAdapter(game: hosts)
    }

    public init(game: some CrimeWorldHosts) {
        hosts = game
        self.game = game
    }

    /// Perception is built first: its pass answers "did anybody see it" for every crime.
    public func witnesses() -> PerceptionCrimeWitnesses {
        sessionReads.witnesses()
    }

    public func isOffStealthMeter(_ actor: ReferenceKey) -> Bool {
        sessionReads.isOffStealthMeter(actor)
    }

    /// Ownership reads the same FACT store as the hostility derivation.
    public func sessionData(
        _ provider: WorldDataStores,
        store: WorldStateStore
    ) -> CrimeSessionData? {
        guard
            let factionStore = provider.factionStore,
            let pluginName = provider.magicItemPluginName
        else { return nil }
        var runtime = CrimeRuntime(
            store: store, factions: factionStore,
            settings: CrimeSettings.resolve(store: provider.gameSettings)
        )
        runtime.authoredFactions = provider.actorValueBaselines?.resolver.map {
            AuthoredFactions(
                baselines: ActorFactionBaselineResolver(actorValues: $0), pluginName: pluginName
            )
        }
        return CrimeSessionData(
            runtime: runtime,
            locations: provider.locationStore,
            pluginName: pluginName,
            texts: CrimeTexts
                .resolve(store: provider.gameSettings) { [game] in game.mapWorld.text($0) },
            encounterZones: provider.rules.encounterZoneStore,
            formLists: provider.formListStore,
            relationships: provider.rules.relationshipStore
        )
    }

    public func run(_ commands: [CrimeCommand]) {
        sessionReads.run(commands)
    }

    public func crimeFavourTerms(of witness: ReferenceKey, target: ReferenceKey?)
        -> CrimeFavourTerms?
    {
        actors.crimeFavourTerms(of: witness, target: target)
    }
}

extension CrimeWorldAdapter: CrimeSessionWorld {
    // MARK: - Places and references

    public var references: (any PapyrusWorldReferenceSource)? {
        game.streamer
    }

    public var currentCellLocation: CellSceneLocation? {
        CrimeItemReads(owner: self).currentCellLocation
    }

    public func cellOwnership(at location: CellSceneLocation) -> RecordOwnership? {
        sessionReads.cellOwnership(at: location)
    }

    public func cellTrespassFlags(at location: CellSceneLocation) -> CellTrespassFlags {
        sessionReads.cellTrespassFlags(at: location)
    }

    public func cellLocationLink(at location: CellSceneLocation)
        -> (link: FormID, plugin: String)?
    {
        sessionReads.cellLocationLink(at: location)
    }

    public func encounterZoneLink(of key: ReferenceKey) -> (link: FormID, plugin: String)? {
        sessionReads.encounterZoneLink(of: key)
    }

    public func itemValue(of item: FormID) -> Int64 {
        CrimeItemReads(owner: self).itemValue(of: item)
    }

    public func isAmmunition(_ item: FormID) -> Bool {
        game.inventory.itemDefinitions?.definition(item)?.family == .ammunition
    }

    public func actorName(_ key: ReferenceKey) -> String {
        CrimeItemReads(owner: self).actorName(key)
    }

    public var crosshairInteraction: PlacedInteraction? {
        game.hud.interactionTarget?.interaction
    }

    // MARK: - Factions

    // MARK: - Items and vendors

    public var inventory: (any InventoryAccess)? {
        CrimeItemReads(owner: self).inventory
    }

    /// The items go back clean, because their owner holds them again.
    public func giveBack(_ item: FormID, count: Int32, to actor: ReferenceKey) -> Bool {
        CrimeItemReads(owner: self).giveBack(item, count: count, to: actor)
    }

    public func targetOwnership() -> ReferenceOwnershipReadout? {
        game.inventory.itemPanels.targetOwnership()
    }

    public func stolenPlayerStacks() -> [ItemStackReadout] {
        sessionReads.stolenPlayerStacks()
    }

    public func vendor(faction key: ReferenceKey) -> Vendor? {
        CrimeItemReads(owner: self).vendor(faction: key)
    }

    public func vendor(of actor: ReferenceKey) -> Vendor? {
        game.inventory.vendors?.vendor(of: actor)
    }

    // MARK: - Clock and player

    // MARK: - Guards
}

extension CrimeWorldAdapter: CrimeWorldPort {}

/// The witnesses, commands, cell, and stolen-item reads of `CrimeWorldAdapter`.
struct CrimeSessionReads {
    let game: any CrimeWorldHost

    func witnesses() -> PerceptionCrimeWitnesses {
        let store = game.worldState
        let factions = game.factions
        return PerceptionCrimeWitnesses(
            perception: game.perception.runtime,
            isAlive: { [weak store] key in
                store?.component(ActorDeathState.self, for: key)?.isDead != true
            },
            hasCrimeFaction: { key in factions.profile(of: key)?.crimeFaction != nil },
            isOffStealthMeter: { [weak game = self.game] key in
                game.map { CrimeSessionReads(game: $0).isOffStealthMeter(key) } == true
            }
        )
    }

    func isOffStealthMeter(_ actor: ReferenceKey) -> Bool {
        game.scripts.bridge?.isOffStealthMeter(actor) == true
            || game.magic.commanded.contains { $0.actor == actor && $0.caster == .player }
    }

    func run(_ commands: [CrimeCommand]) {
        for command in commands {
            switch command {
            case let .showNotice(text): game.hud.showNotification(text)
            case let .applyGuardHostility(hostility): game.factions.setCrimeHostility(hostility)
            case let .incrementStat(name, amount): game.worldState.incrementMiscStat(
                    name,
                    by: amount
                )
            case let .stoleFromFaction(faction, value, witnessed):
                game.scripts.bridge?.noteStolenValue(value, from: faction, witnessed: witnessed)
            case let .setPlayerEnemy(isEnemy, faction):
                game.scripts.bridge?.setPlayerEnemy(isEnemy, of: faction)
            case let .settlePickpocketCatches(faction, forgotten):
                game.inventoryWorld.settlePickpocketCatches(
                    chargedTo: faction,
                    forgotten: forgotten
                )
            case let .sayTopic(subtype, speaker):
                game.storyWorld.sayTopic(FourCC(code: subtype), speaker: speaker, lookAt: .player)
            case let .setStat(name, value):
                let current = game.worldState.miscStats.value(name)
                game.worldState.incrementMiscStat(
                    name, by: Int32(clamping: Int64(value) - Int64(current))
                )
            case let .raiseStat(name, value):
                let current = game.worldState.miscStats.value(name)
                if value > current {
                    game.worldState.incrementMiscStat(
                        name, by: Int32(clamping: Int64(value) - Int64(current))
                    )
                }
            }
        }
    }

    func cellOwnership(at location: CellSceneLocation) -> RecordOwnership? {
        game.streamer.residentScene(at: location)?.owner
    }

    func cellTrespassFlags(at location: CellSceneLocation) -> CellTrespassFlags {
        game.streamer.residentScene(at: location)?.trespass ?? CellTrespassFlags()
    }

    func cellLocationLink(at location: CellSceneLocation)
        -> (link: FormID, plugin: String)?
    {
        guard
            let scene = game.streamer.residentScene(at: location),
            let link = scene.locationLink,
            let plugin = scene.ownerPluginName
        else { return nil }
        return (link, plugin)
    }

    /// The reference's own `XEZN`, else its cell's; an actor uses only its own owner.
    func encounterZoneLink(of key: ReferenceKey) -> (link: FormID, plugin: String)? {
        guard
            let entry = game.streamer.referenceEntry(key: key),
            let reference = entry.placedReference,
            let location = game.streamer.cellLocation(of: key)
        else { return nil }
        if let own = reference.details.links["XEZN"] {
            return (own, FormIDResolver.loadOrderSpaceName)
        }
        return cellZoneLink(at: location)
    }

    func stolenPlayerStacks() -> [ItemStackReadout] {
        guard let runtime = game.inventory.runtime else { return [] }
        return game.inventory.readout(
            runtime.inventory.judgedInventory(of: runtime.player).stacks.filter(\.stolen)
        )
    }
}

extension CrimeWorldAdapter {
    var sessionReads: CrimeSessionReads {
        CrimeSessionReads(game: game)
    }
}

extension CrimeWorldAdapter {
    /// Reads the cell, item values, names, and vendors for crimes.
    struct CrimeItemReads {
        let owner: CrimeWorldAdapter

        var currentCellLocation: CellSceneLocation? {
            let game = owner.game
            return game.streamer.currentCellLocation
        }

        func itemValue(of item: FormID) -> Int64 {
            let game = owner.game
            return Int64(game.inventory.itemDefinitions?.gameValue(of: item) ?? 0)
        }

        func actorName(_ key: ReferenceKey) -> String {
            let game = owner.game
            return game.dialogueWorld.speakerLabel(for: key)
        }

        var inventory: (any InventoryAccess)? {
            let game = owner.game
            return game.inventory.runtime?.inventory
        }

        func giveBack(_ item: FormID, count: Int32, to actor: ReferenceKey) -> Bool {
            let game = owner.game
            guard
                let runtime = game.inventory.runtime,
                let holder = game.streamer.inventoryHolder(of: actor)
            else { return false }
            let inventory = runtime.inventory
            let held = min(count, inventory.count(of: item, in: runtime.player))
            guard held > 0 else { return false }
            inventory.clearStolen(item, count: held, in: runtime.player)
            return attempt {
                try inventory.transfer(item, count: held, from: runtime.player, to: holder)
            } != nil
        }

        func vendor(faction key: ReferenceKey) -> Vendor? {
            let game = owner.game
            return game.inventory.vendors?.core.vendor(faction: key)
        }
    }
}
