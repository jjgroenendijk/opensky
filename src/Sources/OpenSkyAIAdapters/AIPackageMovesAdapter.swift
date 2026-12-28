import OpenSkyActorPresentation
import OpenSkyActorsInterface
public import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyDialogueInterface
import OpenSkyFactionsInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyNavigation
import OpenSkyPerceptionInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyProgressionInterface
import OpenSkyQuestsInterface
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyRuntimeState
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldConditions
public import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `AIPackageMovesAdapter` reads from the session.
@MainActor
public protocol AIPackageMovesHost: AnyObject, SendableMetatype {
    var aiRecords: (any AIRecordsPort)? { get }
    var dragonFlightWorld: any DragonFlightWorldPort { get }
    var furniture: any FurniturePort { get }
    var gameSession: (any GameSessionPort)? { get }
    var idleWorld: any IdleWorldPort { get }
    var packages: any PackagePort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
    var vehicleWorld: any VehicleWorldPort { get }
    var worldState: any WorldStateStorePort { get }
}

/// Part of `AIWorldAdapter`, over its own narrow host.
public struct AIPackageMovesAdapter {
    public let game: any AIPackageMovesHost
    let cellPoints: InCellPointCache

    public init(game: any AIPackageMovesHost, cellPoints: InCellPointCache = InCellPointCache()) {
        self.game = game
        self.cellPoints = cellPoints
    }
}

/// The point of each "in cell" location, and the other cell or worldspace each walker heads
/// for, so its move asks for a route through load doors.
@MainActor
public final class InCellPointCache {
    var points: [FormID: SIMD3<Float>?] = [:]
    private var targets: [ReferenceKey: [Target]] = [:]
    /// More places than one package names.
    private static let mostTargets = 16

    private struct Target {
        let point: SIMD3<Float>
        let space: NavigationTargetSpace
    }

    /// A package can name more places than one before the actor walks, so each keeps its space.
    func note(_ space: NavigationTargetSpace?, at point: SIMD3<Float>, for actor: ReferenceKey) {
        var known = (targets[actor] ?? []).filter { $0.point != point }
        if let space {
            known.append(Target(point: point, space: space))
        }
        targets[actor] = known.suffix(Self.mostTargets)
    }

    func space(at point: SIMD3<Float>, for actor: ReferenceKey) -> NavigationTargetSpace? {
        targets[actor]?.first { $0.point == point }?.space
    }

    /// The worldspaces of the load order, read once.
    var worldspaces: WorldspaceTree?

    public init() {}
}

extension AIPackageMovesAdapter {
    var worldspaces: WorldspaceTree? {
        if cellPoints.worldspaces == nil {
            cellPoints.worldspaces = game.streamer.placedRecords?.worldspaceTree()
        }
        return cellPoints.worldspaces
    }

    public func packageActorPosition(_ actor: ReferenceKey) -> SIMD3<Float>? {
        guard actor != .player else { return game.gameSession?.locomotion.status.feetPosition }
        let streamer = game.streamer
        if let live = streamer.npcTransform(for: actor) {
            return live.position
        }
        // A rider set down off its cart has no mover yet; its pose is in the world state.
        if let rest = game.worldState.component(ReferenceTransformOverride.self, for: actor) {
            return rest.position
        }
        return streamer.referenceEntry(key: actor).flatMap(Self.Places.placedPosition)
    }

    public func packageActorSpace(_ actor: ReferenceKey) -> SceneSpace? {
        guard actor != .player else { return playerSpace }
        return SceneSpace(
            location: game.streamer.cellLocation(of: actor),
            worldspace: game.streamer.residentWorldspace
        )
    }

    /// No cell's references hold the player, so its space is the loaded interior or the
    /// worldspace it stands in.
    private var playerSpace: SceneSpace? {
        let streamer = game.streamer
        return SceneSpace(
            location: streamer.interiorScene?.location
                ?? packageActorPosition(.player)
                .map { .exterior(CellCoordinate(containing: $0)) },
            worldspace: streamer.worldspaceEditorID
        )
    }

    var packageDrivesPlayer: Bool {
        game.vehicleWorld.isPlayerAIDriven
    }

    public func packageActorHoldsIdleMarker(_ actor: ReferenceKey) -> Bool {
        game.idleWorld.idles.holdsMarker(actor)
    }

    /// A dragon outdoors may fly for its package's walks; indoors it walks them.
    public func packageActorFlies(_ actor: ReferenceKey) -> Bool {
        actor != .player && game.streamer.interiorScene == nil
            && game.dragonFlightWorld.actorFliesPackages(actor)
    }

    func packageActorFlightPhase(_ actor: ReferenceKey) -> DragonFlightPhase {
        game.dragonFlightWorld.flyingStates[actor]
            .flatMap(DragonFlightPhase.init(rawValue:)) ?? .grounded
    }

    func packageIsSkyMarker(_ reference: ReferenceKey) -> Bool {
        placedReference(reference)?.isSkyMarker == true
    }

    private func placedReference(_ key: ReferenceKey) -> PlacedReference? {
        let entry = game.streamer.referenceEntry(key: key)
            ?? game.streamer.pluginPlacement(of: key)?.entry
        return entry?.placedReference
    }

    public func packageSandboxActivityEnded(_ activity: SandboxActivity, actor: ReferenceKey) {
        switch activity {
        case .idleMarker: game.idleWorld.idles.leaveMarker(actor)
        default:
            game.idleWorld.idles.stopEating(actor)
            game.idleWorld.idles.allowPreviousMarker(actor)
        }
    }

    func packageActorIsSeated(_ actor: ReferenceKey) -> Bool {
        game.idleWorld.idles.furnitureResolution.uses[actor]?.sitState == .sitting
    }

    public func movePackageActor(_ move: PackageMove) -> PackageMoveResult {
        let actor = move.actor
        if actor == .player {
            return walkPlayer(to: move.point, staticVia: move.direct ? move.via : nil) ? .started :
                .failed
        }
        // The exit clip carries the actor out of its seat first.
        if game.furniture.isLeavingSeat(actor) {
            return .busy
        }
        var request = ActorMoveRequest(actor, to: move.point)
        request.staticVia = move.direct ? move.via : nil
        request.gait = move.gait
        request.runSlowdown = game.packages.followRunSlowdown(for: actor)
        request.walkRunBlend = move.walkRunBlend
        request.targetSpace = cellPoints.space(at: move.point, for: actor)
        request.goalRadius = move.goalRadius
        request.asksFacing = move.asksFacing
        request.limits = move.limits
        let result = game.streamer.actors.moveActor(request)
        game.packages.recordMove(result, for: actor)
        switch result {
        case .started: return .started
        case .ridden: return .busy
        default: return .failed
        }
    }

    /// The player has no NPC mover, so the renderer walks the navmesh path. A static
    /// path walks the smoothed curve through `staticVia`, as an NPC's does. Without a
    /// path the player walks straight.
    private func walkPlayer(to point: SIMD3<Float>, staticVia: [SIMD3<Float>]?) -> Bool {
        guard let gameSession = game.gameSession else { return false }
        let feet = gameSession.walkController.feetPosition
        let query = NavigationPathQuery(
            start: feet, target: point, capsuleRadius: PlayerCapsule.standard.radius
        )
        let found = staticVia.map { via in
            NavigationPathResult.path(.through(
                StaticPathCurve.samples(through: [feet] + via + [point])
            ))
        } ?? game.streamer.findPath(query)
        switch found {
        case let .path(path):
            gameSession.playerWalkPath = path.waypoints + [point]
            game.packages.recordMove(.started, for: .player)
        case let .miss(reason):
            gameSession.playerWalkPath = [point]
            game.packages.recordMove(.noPath(reason), for: .player)
        }
        return true
    }

    /// The idle of a package event, with the idle's own conditions.
    func playEventIdle(_ idle: ResolvedFormID, on actor: ReferenceKey) {
        game.idleWorld.idles.fireIdle(idle, on: actor, ignoringConditions: false)
    }

    public func packageProcedure(_ event: PackageScriptEvent) {
        game.scripts.bridge?.runPackageFragment(
            of: event.package, slot: event.fragmentSlot, actor: event.actor
        )
        game.scripts.bridge?.queuePackageEvent(
            slot: event.fragmentSlot, package: event.package.formID, actor: event.actor
        )
    }
}
