import OpenSkyAIPackages
import OpenSkyConditions
import OpenSkyCrimeInterface
public import OpenSkyFactionsInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyInventory
public import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyMenusInterface
import OpenSkyPerceptionInterface
import OpenSkyPlayer
import OpenSkyProgressionInterface
import OpenSkyRendering
import OpenSkyRuntimeState
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorldConditions
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `InventoryVendorAdapter` reads from the session.
@MainActor
public protocol InventoryVendorHost: AnyObject, SendableMetatype {
    var actorValues: any ActorValuePort { get }
    var factions: any FactionPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var inventory: any InventoryPort { get }
    var packages: any PackagePort { get }
    var runtimeState: any RuntimeStatePort { get }
    var storyWorld: any StoryWorldPort { get }
    var streamer: any CellStreamerPort { get }
    /// The faction records that resolve a `PLVD` rule's links, and the plugin they name.
    var worldRecords: (any WorldRecordsPort)? { get }
    var worldState: any WorldStateStorePort { get }
}

/// Part of `InventoryWorldAdapter`, over its own narrow host.
public struct InventoryVendorAdapter {
    public let game: any InventoryVendorHost
}

extension InventoryVendorAdapter {
    public func factionMemberships(of actor: ReferenceKey) -> ActorFactionState? {
        game.factions.memberships(of: actor)
    }

    /// A merchant chest in a cell that is not loaded reads its plugin placement.
    public func placedOwner(of key: ReferenceKey) -> InventoryOwner? {
        let streamer = game.streamer
        guard
            let entry = streamer.referenceEntry(key: key) ?? streamer.pluginPlacement(of: key)?
                .entry
        else { return nil }
        if let actor = entry.placedActor {
            return .actor(base: actor.base)
        }
        return entry.placedReference.map { .container(base: $0.base) }
    }

    public func cellLocation(of key: ReferenceKey) -> CellSceneLocation? {
        game.streamer.cellLocation(of: key) ?? game.streamer.pluginPlacement(of: key)?.home
    }

    public func itemKeywords(of item: FormID) -> [FormID]? {
        game.inventory.itemDefinitions?.definition(item)?.keywords
    }

    public func warmthKeywords(of item: FormID) -> Set<String>? {
        let survival = game.runtimeState.globalResolution()
            .floatValue(editorID: "Survival_ModeToggle")
        guard survival == 1 else { return nil }
        guard
            let store = game.worldRecords?.locationKeywords,
            let id = store.resolvedID(item, fromPlugin: FormIDResolver.loadOrderSpaceName)
        else { return [] }
        return Set(ArmourWarmth.keywords.filter { name in
            store.keyword(editorID: name).map { store.hasKeyword($0.id, on: id) == true } ?? false
        })
    }

    var unpausedSeconds: Double {
        game.storyWorld.sceneSeconds
    }

    var hourOfDay: Float? {
        game.gameSession?.gameClock.hourOfDay
    }

    public func vendorPlaceFacts(
        of actor: ReferenceKey,
        for place: VendorPlace
    ) -> VendorPlaceFacts? {
        let streamer = game.streamer
        guard
            let placed = streamer.referenceEntry(key: actor)?.placedActor,
            let position = currentPosition(of: actor)
        else { return nil }
        let cell: ReferenceKey? = switch streamer.cellLocation(of: actor) {
        case let .interior(formID)?: recordKey(formID)
        case .exterior?, nil: nil
        }
        let named = target(of: place, actor: actor, placed: placed)
        return VendorPlaceFacts(
            position: position, cell: cell, target: named?.position,
            sharesSpace: SceneSpace.match(space(of: actor), named?.space)
        )
    }

    /// The point `place` names, with the interior or worldspace it is in. The space is nil
    /// where the rule does not compare it.
    private func target(
        of place: VendorPlace, actor: ReferenceKey, placed: PlacedActor
    ) -> (position: SIMD3<Float>, space: SceneSpace?)? {
        let streamer = game.streamer
        switch place {
        case let .nearReference(reference?):
            guard isEnabled(reference), let point = currentPosition(of: reference)
            else { return nil }
            return (point, space(of: reference))
        case .nearPackageStart:
            return game.packages.packageStart(of: actor).map { ($0.position, $0.space) }
        case .nearEditorLocation:
            let home = streamer.pluginPlacement(of: actor)
            let space = SceneSpace(location: home?.home, worldspace: home?.worldspace)
            return (placed.placement.position, space)
        case let .linkedReference(keyword):
            return placed.details.linkedReferences
                .first { $0.keyword.flatMap(recordKey) == keyword }
                .flatMap { streamer.referenceEntry(formID: $0.ref)?.key }
                .flatMap(currentPosition(of:))
                .map { ($0, nil) }
        default:
            return nil
        }
    }

    private func space(of key: ReferenceKey) -> SceneSpace? {
        SceneSpace(
            location: game.streamer.cellLocation(of: key),
            worldspace: game.streamer.residentWorldspace
        )
    }

    private func isEnabled(_ key: ReferenceKey) -> Bool {
        if let state = game.worldState.component(ReferenceEnableState.self, for: key) {
            return state.isEnabled
        }
        let entry = game.streamer.referenceEntry(key: key)
        return entry?.placedReference?.isInitiallyDisabled != true
            && entry?.placedActor?.isInitiallyDisabled != true
    }

    public func failingVendorCondition(
        _ conditions: ConditionList, sourcePlugin _: String, merchant: ReferenceKey
    ) -> String? {
        var context = game.runtimeState.conditionContext()
        context.subject = merchant
        context.target = merchant
        var evaluator = ConditionEvaluator(context: context)
        return evaluator.firstFailure(in: conditions.conditions).map(evaluator.functionName(of:))
    }

    var totalGameHours: Double? {
        game.gameSession.map { $0.gameClock.totalGameSeconds / GameClock.secondsPerHour }
    }

    var vendorRestockLedger: VendorRestockLedger {
        get { game.worldState.component(VendorRestockLedger.self, for: .player) ?? .init() }
        nonmutating set { game.worldState.set(newValue, for: .player) }
    }

    public func restockMerchantChest(_ chest: ReferenceKey) {
        for kind: WorldStateComponentKind in [.inventory, .itemCopies] {
            game.worldState.reset(kind, for: chest)
        }
    }

    var playerVendorBypass: VendorBypass {
        let values = game.actorValues.runtime
        func isSet(_ name: String) -> Bool {
            guard let index = ActorValueIdentity.index(named: name) else { return false }
            return (values?.value(at: index, on: .player) ?? 0) != 0
        }
        return VendorBypass(
            keywords: isSet("Bypass Vendor Keyword Check"),
            stolen: isSet("Bypass Vendor Stolen Check")
        )
    }

    /// A record link from the loaded plugin as the identity a `PLVD` rule holds.
    private func recordKey(_ formID: FormID) -> ReferenceKey? {
        guard
            let store = game.worldRecords?.factionStore,
            let plugin = game.worldRecords?.magicItemPluginName,
            let resolved = store.resolvedID(formID, fromPlugin: plugin)
        else { return nil }
        return ReferenceKey(resolved: resolved)
    }

    /// Where a loaded reference stands now: moved, or as the plugin placed it.
    private func currentPosition(of key: ReferenceKey) -> SIMD3<Float>? {
        let streamer = game.streamer
        guard let entry = streamer.referenceEntry(key: key) else {
            return nil
        }
        let moved = streamer.npcTransform(for: key)
            ?? game.worldState.component(ReferenceTransformOverride.self, for: key)
        return moved?.position
            ?? entry.placedReference?.placement.position
            ?? entry.placedActor?.placement.position
    }
}
