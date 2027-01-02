// App side of the idle runtime and the head assembly switch. It answers their
// ports from the session systems and runs the idle pass in the frame loop.
// See docs/opensky/core/coordinators.md.

import Foundation
public import OpenSkyActorPresentation
import OpenSkyAIPackages
import OpenSkyBehavior
import OpenSkyCells
import OpenSkyCombatInterface
public import OpenSkyConditions
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyNavigation
import OpenSkyPlayer
import OpenSkyRendering
import OpenSkyRuntimeState
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldConditions
public import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `IdleWorldAdapter` reads from the session. `GameViewController` conforms.
@MainActor
public protocol IdleWorldHost: AnyObject, SendableMetatype {
    var aiWorld: any AIWorldPort { get }
    var audioFileSystem: (any GameFileSource)? { get }
    var furniture: any FurniturePort { get }
    var gameSession: (any GameSessionPort)? { get }
    var idles: any IdlePort { get }
    var loadingScreens: any LoadingScreenPort { get }
    var runtimeStateWorld: any RuntimeStateWorldPort { get }
    var animationClips: ActorClipLoader? { get }
    var vehicleWorld: any VehicleWorldPort { get }
    var actorRecords: (any ActorRecordsPort)? { get }
    var worldState: any WorldStateStorePort { get }
}

public final class IdleWorldAdapter {
    public let game: any IdleWorldHost
    public var idles: any IdlePort {
        game.idles
    }

    public let placementHost: any IdlePlacementHost

    public var placement: IdlePlacementAdapter {
        IdlePlacementAdapter(game: placementHost)
    }

    public init(game: some IdleWorldHost & IdlePlacementHost) {
        placementHost = game
        self.game = game
    }

    /// The clip loader is built first.
    public func sessionData() -> IdleSessionData? {
        guard
            let store = game.actorRecords?.idleStore,
            let files = game.audioFileSystem,
            let clips = game.animationClips
        else { return nil }
        let table: (String) -> ActorResponseTable = { path in
            guard files.exists(path) else { return ActorResponseTable() }
            return attempt { try ActorResponseTable(data: files.contents(forPath: path)) }
                ?? ActorResponseTable()
        }
        return IdleSessionData(
            store: store, files: files, clips: clips, conditionFunctions: .standard,
            markerSettings: (game.actorRecords?.gameSettings)
                .map { IdleMarkerSettings.resolve(store: $0) } ?? .vanilla,
            responses: ActorResponses(
                actor: table(ActorResponses.actorPath), player: table(ActorResponses.playerPath)
            )
        )
    }
}

extension IdleWorldAdapter: IdleWorld {
    public func idleAnimationEvent(_ name: String, on actor: ReferenceKey) {
        game.vehicleWorld.handleIdleAnimationEvent(name, from: actor)
        handleFurnitureEvent(name, from: actor)
    }

    public func idleConditionContext() -> ConditionContext {
        guard let clock = game.gameSession?.gameClock else { return ConditionContext() }
        var context = game.aiWorld.packageConditionContext(clock: clock)
        // Idle trees test keywords, such as the chopping block's `isExecutioner`.
        context.setDeferred { [game] in game.runtimeStateWorld.conditionData() }
        return context
    }

    public var idleStateSequence: UInt64 {
        game.worldState.nextJournalSequence
    }

    public func walkActor(
        _ actor: ReferenceKey, to point: SIMD3<Float>, heading: Float, within radius: Float
    ) -> NPCMoveCommandResult {
        placement.walkActor(actor, to: point, heading: heading, within: radius)
    }
}

extension IdleWorldAdapter: IdleWorldPort {
    /// A get-up event frees the furniture, as the response files say. The clip trigger
    /// `IdleFurnitureExit` takes the game's graph to its top state, which sends
    /// `IdleChairGetUp`; an idle played without that graph step gets the event here.
    public func handleFurnitureEvent(_ name: String, from actor: ReferenceKey) {
        let leavesGraphState =
            name.caseInsensitiveCompare(IdleCore.furnitureExitEvent) == .orderedSame
        let event = leavesGraphState
            ? game.idles.eventChanges(for: actor).listedEvent(for: IdleCore.chairGetUpEvent) : name
        guard let response = game.idles.respondToFurnitureEvent(event, from: actor) else {
            return
        }
        if response.isExit {
            game.furniture.freeByGraph(actor)
        }
    }
}
