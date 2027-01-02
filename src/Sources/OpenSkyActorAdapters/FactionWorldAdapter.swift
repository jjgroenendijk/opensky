// App side of `FactionCoordinator`: builds it from the provider, hands its
// runtimes to the Papyrus bridge, and answers `FactionWorld` from the session
// systems. The rules live in the coordinator (docs/opensky/core/coordinators.md).

public import OpenSkyCells
import OpenSkyCombatInterface
public import OpenSkyFactions
import OpenSkyFactionsInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyMagicInterface
public import OpenSkyScriptingInterface
public import OpenSkySessionInterface
public import OpenSkyWorld
import OpenSkyWorldInterface
public import OpenSkyWorldState

/// What the faction adapter reads. The streamer is a closure, because a reload
/// replaces it; the coordinators are, because they are built after this adapter.
public struct FactionWorldDependencies {
    public let factions: () -> FactionCoordinator
    public let perception: () -> any PerceptionPort
    public let magic: () -> any MagicPort
    public let combat: () -> any CombatPort
    public let actorValues: () -> any ActorValuePort
    public let packages: () -> any PackagePort
    public let clock: () -> GameClock?
    public let actors: any ActorWorldPort
    public let streamer: () -> CellStreamer?

    public init(
        factions: @escaping () -> FactionCoordinator,
        perception: @escaping () -> any PerceptionPort,
        magic: @escaping () -> any MagicPort,
        combat: @escaping () -> any CombatPort,
        actorValues: @escaping () -> any ActorValuePort,
        packages: @escaping () -> any PackagePort,
        clock: @escaping () -> GameClock?,
        actors: any ActorWorldPort,
        streamer: @escaping () -> CellStreamer?
    ) {
        self.factions = factions
        self.perception = perception
        self.magic = magic
        self.combat = combat
        self.actorValues = actorValues
        self.packages = packages
        self.clock = clock
        self.actors = actors
        self.streamer = streamer
    }
}

/// Answers `FactionWorld` from the session systems it is given.
public final class FactionWorldAdapter {
    private let dependencies: FactionWorldDependencies

    public init(_ dependencies: FactionWorldDependencies) {
        self.dependencies = dependencies
    }

    public var factions: FactionCoordinator {
        dependencies.factions()
    }

    /// An actor's `SNAM` run resolves through the same template resolver as its stats.
    public static func sessionData(_ provider: WorldDataStores?) -> FactionSessionData? {
        guard
            let provider,
            let factionStore = provider.factionStore,
            let relationshipStore = provider.rules.relationshipStore
        else { return nil }
        return FactionSessionData(
            factions: factionStore,
            relationships: relationshipStore,
            baselines: provider
                .actorValueBaselines?
                .resolver
                .map(ActorFactionBaselineResolver.init(actorValues:)),
            pluginName: provider.magicItemPluginName
        )
    }

    /// One family value for the Papyrus bridge.
    public func papyrusNatives() -> PapyrusFactionNatives {
        let factions = factions
        return PapyrusFactionNatives(
            runtime: { [weak factions] key in factions?.seededRuntime(for: key) },
            relationships: { [weak factions] in factions?.relationships },
            socialDecision: { [weak factions] observer, target in
                factions?.socialDecision(of: observer, toward: target).map {
                    PapyrusSocialDecision(
                        isHostile: $0.isHostile, factionReaction: $0.factionReaction
                    )
                }
            },
            socialBase: { [weak factions] key in factions?.relationshipBase(of: key) },
            relationIndex: { [weak factions] in factions?.relations },
            reactionsChanged: { [weak factions] in
                factions?.setScriptedReactions($0, reset: $1)
            },
            socialProfile: { [weak factions] key in factions?.profile(of: key) }
        )
    }
}

extension FactionWorldAdapter: FactionWorld {
    public func actorValueHolder(for key: ReferenceKey) -> ActorValueHolder? {
        dependencies.actors.actorValueHolder(for: key)
    }

    public func residentActorKeys() -> [ReferenceKey] {
        dependencies.actors.combatActors().map(\.key)
    }

    public func placedActorBase(of key: ReferenceKey) -> FormID? {
        guard let streamer = dependencies.streamer() else { return nil }
        return streamer.residents.residentActorPlacement(key: key)?.base
            ?? (streamer.referenceEntry(key: key) ?? streamer.pluginPlacement(of: key)?.entry)?
            .placedActor?.base
    }

    public func cellLocation(of key: ReferenceKey) -> CellSceneLocation? {
        dependencies.streamer()?.residents.cellLocation(of: key)
    }

    public func commander(of key: ReferenceKey) -> ReferenceKey? {
        dependencies.magic().commanded.first { $0.actor == key }?.caster
    }

    public func combatTargets(of key: ReferenceKey) -> Set<ReferenceKey> {
        dependencies.combat().loop?.combatTargets(of: key) ?? []
    }

    public func isChild(_ key: ReferenceKey) -> Bool {
        guard let holder = actorValueHolder(for: key) else { return false }
        return dependencies.actorValues().runtime?.baseline(of: holder).isChild ?? false
    }

    public func packageStopsWarnings(of key: ReferenceKey) -> Bool {
        guard let package = dependencies.packages().runtime?.currentPackage(for: key)
        else { return false }
        return package.package.general.interruptFlags & Package.warnsStrangersFlag == 0
    }

    public var gameClock: GameClock? {
        dependencies.clock()
    }

    public func detectAgain(_ observer: ReferenceKey) {
        dependencies.perception().detectAgain(observer)
    }
}

extension FactionWorldAdapter: FactionWorldPort {}
