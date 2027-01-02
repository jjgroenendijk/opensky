// App side of `ScriptCoordinator`: builds the world bridge, gives its natives
// their collaborators, binds script lifetime to cell streaming, and ticks the
// VM from the renderer. The readout logic lives in the coordinator.

import Foundation
import OpenSkyActorPresentation
import OpenSkyAIPackages
public import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyEffects
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyMenusInterface
import OpenSkyPerceptionInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyQuestsInterface
import OpenSkyRendering
import OpenSkyRuntimeState
public import OpenSkyScripting
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWeather
public import OpenSkyWorld
import OpenSkyWorldInterface
public import OpenSkyWorldState
import simd

/// What `ScriptWorldAdapter` reads from the session. `GameViewController` conforms.
@MainActor
public protocol ScriptWorldHost: AnyObject, SendableMetatype {
    /// The leveled-list edits scripts made, saved with the session.
    var worldRecords: (any WorldRecordsPort)? { get }
    var containerMenu: any ContainerMenuPort { get }
    var hud: any HUDPort { get }
    var player: any PlayerPort { get }
    var ragdoll: any RagdollPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var runtimeState: any RuntimeStatePort { get }
    var runtimeStateWorld: any RuntimeStateWorldPort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
    var vehicleWorld: any VehicleWorldPort { get }
    var mountWorld: any MountWorldPort { get }
}

/// Every host a `ScriptWorldAdapter` part reads, all one object.
public typealias ScriptWorldHosts = ScriptActorBindingsHost & ScriptActorResetHost &
    ScriptBodyFadeHost &
    ScriptFeatureBindingsHost &
    ScriptNodeBindingsHost &
    ScriptPerkBindingsHost & ScriptPhysicsBindingsHost & ScriptPlayerBindingsHost &
    ScriptReferenceBindingsHost & ScriptSessionBindingsHost & ScriptSkyBindingsHost &
    ScriptSoundBindingsHost & ScriptWorldHost

public final class ScriptWorldAdapter {
    public let game: any ScriptWorldHost
    public let state = ScriptPartState()

    let hosts: any ScriptWorldHosts

    public var actorBindings: ScriptActorBindingsAdapter {
        ScriptActorBindingsAdapter(
            game: hosts, resets: hosts, skyBindings: skyBindings,
            physicsBindings: physicsBindings
        )
    }

    var bodyFades: ScriptBodyFadeAdapter {
        ScriptBodyFadeAdapter(game: hosts, state: state)
    }

    public var perkBindings: ScriptPerkBindingsAdapter {
        ScriptPerkBindingsAdapter(game: hosts)
    }

    public var sessionBindings: ScriptSessionBindingsAdapter {
        ScriptSessionBindingsAdapter(
            game: hosts, state: state, playerBindings: playerBindings,
            referenceBindings: referenceBindings, soundBindings: soundBindings,
            nodeBindings: nodeBindings
        )
    }

    var playerBindings: ScriptPlayerBindingsAdapter {
        ScriptPlayerBindingsAdapter(game: hosts, physicsBindings: physicsBindings)
    }

    var referenceBindings: ScriptReferenceBindingsAdapter {
        ScriptReferenceBindingsAdapter(game: hosts, nodeBindings: nodeBindings)
    }

    private(set) lazy var soundBindings = ScriptSoundBindingsAdapter(
        game: hosts, state: state
    )
    var physicsBindings: ScriptPhysicsBindingsAdapter {
        ScriptPhysicsBindingsAdapter(
            game: hosts, state: state, nodeBindings: nodeBindings
        )
    }

    public var nodeBindings: ScriptNodeBindingsAdapter {
        ScriptNodeBindingsAdapter(game: hosts, state: state)
    }

    public private(set) lazy var skyBindings = ScriptSkyBindingsAdapter(
        game: hosts, state: state
    )
    public var featureBindings: ScriptFeatureBindingsAdapter {
        ScriptFeatureBindingsAdapter(
            game: hosts, skyBindings: skyBindings, soundBindings: soundBindings
        )
    }

    public init(game: some ScriptWorldHosts) {
        hosts = game
        self.game = game
    }

    /// Builds the bridge with every seam, then the VM over it. The streamer, the
    /// renderer, and the provider each feed the VM one way, so the engine never
    /// depends on it. Without compiled scripts there is no VM.
    public func makeBridge(
        provider: WorldDataStores,
        gameSession: GameSession,
        streamer: CellStreamer,
        worldState: WorldStateStore
    ) -> PapyrusWorldStateBridge {
        let bridge = PapyrusWorldStateBridge(
            worldState: worldState, references: streamer,
            seams: featureBindings.seams(provider: provider, worldState: worldState)
        )
        state.bridge = bridge
        playerNatives.fillSessionNatives(
            bridge: bridge, placedRecords: provider.placedRecords, locations: provider.locationStore
        )
        actorBindings.fillActorNatives(bridge: bridge)
        bodyFades.fill(bridge: bridge)
        ScriptLineOfSightNatives(nodes: nodeBindings).fill(bridge: bridge)
        perkBindings.fillSpellNatives(bridge: bridge, provider: provider)
        skyBindings.fillSky(bridge: bridge)
        nodeBindings.fillModelNodes(provider: provider, gameSession: gameSession)
        sessionBindings.fillGameNatives(bridge: bridge)
        bridge.formIDResolver = provider.scriptFormIDResolver
        fillPlayerNatives(bridge: bridge)
        return bridge
    }

    /// The natives that reach the player's mount, sneak state, and HUD.
    public func fillPlayerNatives(bridge: PapyrusWorldStateBridge) {
        playerNatives.fillPlayerNatives(bridge: bridge)
    }

    /// An `AttachAshPile` pile opens its actor's inventory, as activating the body would.
    func searchAshPileOwner(of event: InteractionEvent, bridge: PapyrusWorldStateBridge) {
        playerNatives.searchAshPileOwner(of: event, bridge: bridge)
    }
}

extension ScriptWorldAdapter: ScriptWorld {
    public var crosshairReference: FormID? {
        playerNatives.crosshairReference
    }

    public func referenceKey(formID: FormID) -> ReferenceKey? {
        playerNatives.referenceKey(formID: formID)
    }

    public var gameClock: GameClock? {
        playerNatives.gameClock
    }

    public var playerPlacements: Int {
        hosts.gameSession.map { $0.playerPlacements - $0.loadPlacements } ?? 0
    }

    public var playerLocation: ResolvedFormID?? {
        playerNatives.playerLocation
    }

    public func actorLocations() -> [ReferenceKey: ResolvedFormID?] {
        playerNatives.locations(of: hosts.actorWorld.combatActors().map { ($0.key, $0.feet) })
    }

    public func location(
        ofCell cell: CellSceneLocation, worldspace: String?
    ) -> ResolvedFormID?? {
        playerNatives.location(ofCell: cell, worldspace: worldspace)
    }
}

/// The player natives and the crosshair, clock, and location reads of `ScriptWorldAdapter`.
struct ScriptPlayerNatives {
    let game: any ScriptWorldHost

    /// The globals, clocks, and item scripts of the session natives.
    func fillSessionNatives(
        bridge: PapyrusWorldStateBridge, placedRecords: PlacedRecordLookup?,
        locations: LocationStore? = nil
    ) {
        bridge.stores.globals = game.runtimeState.globalStore
        bridge.natives.session.clockSource = { [weak game] in game?.gameSession?.gameClock }
        // The game counts real time from its launch, without frozen time:
        // the time before this session, then its frames.
        let beforeSession = BenchmarkAppStart.processStart().map { -$0.timeIntervalSinceNow } ?? 0
        bridge.natives.session.realTimeSource = { [weak game] in
            beforeSession + (game?.gameSession?.gameTime.realSecondsRun ?? 0)
        }
        bridge.natives.session.itemScripts = Self.itemScripts(placedRecords)
        bridge.natives.session.persistentReferences = Self.persistentReferences(
            placedRecords, locations
        )
    }

    func fillPlayerNatives(bridge: PapyrusWorldStateBridge) {
        bridge.natives.session.leveledEdits = { [weak game] in
            game?.worldRecords?.leveledScriptEdits
        }
        bridge.natives.player
            .playersLastMount = { [weak game] in game?.vehicleWorld.vehicles.playersLastMount }
        bridge.natives.player.dismount = { [weak game] actor in
            game?.mountWorld.dismount(actor) ?? false
        }
        bridge.natives.player
            .togglePlayerSneaking = { [weak game] in game?.player.isSneaking.toggle() }
        bridge.natives.player
            .toggleMenus = { [weak game] in game?.hud.update { $0.layerEnabled.toggle() } }
        bridge.natives.player
            .isViewLocked = { [weak game] in game?.gameSession?.rigs.isViewLocked ?? false }
    }

    func searchAshPileOwner(of event: InteractionEvent, bridge: PapyrusWorldStateBridge) {
        guard
            let entry = game.streamer.referenceEntry(formID: event.target.interaction.reference),
            let actor = bridge.ashPileOwner(of: entry.key),
            game.ragdoll.searchCorpse(actor)
        else { return }
        game.containerMenu.open()
    }

    /// Read once per session, because each load attaches them again.
    private static func persistentReferences(
        _ lookup: PlacedRecordLookup?, _ locations: LocationStore?
    ) -> () -> [RuntimeReferenceEntry] {
        var known: [RuntimeReferenceEntry]?
        return {
            if let known {
                return known
            }
            let keys = locations?.persistentPlacements.map(\.key) ?? []
            let entries = lookup?.scriptedEntries(of: keys) ?? []
            known = entries
            return entries
        }
    }

    /// Decoded once per base form, because each equip asks again.
    static func itemScripts(
        _ lookup: PlacedRecordLookup?
    ) -> (ReferenceKey) -> [AttachedScript] {
        var cache: [ReferenceKey: [AttachedScript]] = [:]
        return { base in
            if let known = cache[base] {
                return known
            }
            let scripts = lookup?.scripts(ofBase: base) ?? []
            cache[base] = scripts
            return scripts
        }
    }

    var crosshairReference: FormID? {
        game.hud.interactionTarget?.interaction.reference
    }

    func referenceKey(formID: FormID) -> ReferenceKey? {
        game.streamer.referenceEntry(formID: formID)?.key
    }

    var gameClock: GameClock? {
        game.gameSession?.gameClock
    }

    var playerLocation: ResolvedFormID?? {
        let streamer = game.streamer
        guard
            let current = streamer.currentCellLocation,
            let scene = streamer.residentScene(at: current)
        else { return nil }
        return .some(game.runtimeStateWorld.location(of: scene.locationKey))
    }

    func location(ofCell cell: CellSceneLocation, worldspace: String?) -> ResolvedFormID?? {
        game.streamer.placedRecords?.locationKey(at: cell, worldspace: worldspace)
            .map(game.runtimeStateWorld.location(of:))
    }

    /// The location of each actor's cell. An actor outdoors is in the cell its feet are in;
    /// one whose cell is not resident is left out.
    func locations(
        of actors: [(key: ReferenceKey, feet: SIMD3<Float>)]
    ) -> [ReferenceKey: ResolvedFormID?] {
        let streamer = game.streamer
        guard let current = streamer.currentCellLocation else { return [:] }
        var byCell: [CellSceneLocation: ResolvedFormID?] = [:]
        var locations: [ReferenceKey: ResolvedFormID?] = [:]
        for actor in actors where actor.key != .player {
            let cell: CellSceneLocation = switch current {
            case .interior: current
            case .exterior: .exterior(CellCoordinate(containing: actor.feet))
            }
            if byCell[cell] == nil, let scene = streamer.residentScene(at: cell) {
                byCell[cell] = .some(game.runtimeStateWorld.location(of: scene.locationKey))
            }
            guard let location = byCell[cell] else { continue }
            locations[actor.key] = .some(location)
        }
        return locations
    }
}

extension ScriptWorldAdapter {
    var playerNatives: ScriptPlayerNatives {
        ScriptPlayerNatives(game: game)
    }
}
