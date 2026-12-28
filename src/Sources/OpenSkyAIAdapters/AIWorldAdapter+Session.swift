// `AIWorldAdapter` built over the started session: it registers its frame steps and
// session events as it is built (docs/opensky/decisions/session-scope.md).

import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyDialogueInterface
import OpenSkyFactionsInterface
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyFormatsMesh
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
import OpenSkySessionInterface
public import OpenSkyWorld
import OpenSkyWorldConditions
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

extension AIWorldAdapter {
    /// Without a stage, as in a test, it registers nothing.
    public convenience init(
        game: some AIWorldHosts,
        stage: SessionStage?
    ) {
        self.init(game: game)
        guard let stage else { return }
        let gameSession = stage.gameSession
        let streamer = stage.streamer
        streamer.actors.npcMovementConfiguration = gameSession.locomotion.configuration.forActors
        if let settings = game.aiRecords?.gameSettings {
            streamer.actors.npcMovement.turnRate =
                MovementSpeedSettings.resolve(store: settings).defaultTurnRate
        }
        gameSession.motion.onPlayerWalkArrived = { [weak game] in
            game?.packages.movementSettled(actor: .player, reason: .arrival)
        }
        streamer.actors.onNPCPosesChanged = { [weak gameSession] deltas in
            gameSession?.instancePoses.npcDeltas = deltas
        }
        // A rider and its mount both stay in the test, each by its own body.
        streamer.actors.npcTriggerActors = { [weak game] in
            game?.actorWorld.combatActors().filter { !$0.isDead }.map {
                TriggerActorPose(key: $0.key, feet: $0.feet, yaw: $0.yaw, scale: $0.scale)
            } ?? []
        }
        streamer.actors.npcWaterPushRace = { [weak game] actor in
            game?.effectsWorld.waterPushRace(of: actor) ?? .normal
        }
        streamer.actors.npcIsPushable = { [weak game] actor in
            !(game?.effectsWorld.race(of: actor)?.flags.contains(.notPushable) ?? false)
        }
        streamer.actors.npcUsesProxyController = { [weak game] actor in
            game?.effectsWorld.race(of: actor)?.flags.contains(.usesProxyController) ?? false
        }
        // An actor without a race steers by velocity obstacles too.
        streamer.actors.npcUsesVelocityObstacles = { [weak game] actor in
            guard let race = game?.effectsWorld.race(of: actor) else { return true }
            return race.details.properties?.behaviourFlags
                .contains(.velocityObstacleAvoidance) ?? false
        }
        streamer.actors.npcDetectsPlayer = { [weak game] actor in
            game?.perception.runtime?.state(observer: actor, target: .player).state == .detected
        }
        streamer.actors.npcStartMoves = AIStartMoves.hooks(game: game)
        streamer.actors.npcPathFallback = AIPathFallbackHooks.hooks(
            game: game, renderer: { [weak gameSession] in gameSession?.renderer }
        )
        streamer.actors.onPlayerPushed = { [weak gameSession] velocity in
            gameSession?.walkController.takeCharacterPush(velocity)
        }
        AINPCMovementSteps(hosts: game).register(on: streamer.actors)
        let sizing = AINPCMovementSteps.bodySizing(hosts: game)
        gameSession.motion.playerBodySizing = { sizing(.player) }
        gameSession.motion.playerFurniture = furnitureWorlds
        frames.registerAIPackages(stage: stage)
        frames.registerAIPerception(stage: stage)
        frames.registerAIFurniture(stage: stage)
        frames.registerAIOverlay(stage: stage)
    }

    /// Loads each skeleton's BBX half extents; nil when the script files are not loaded.
    public func bodyBoundsLoader() -> AssetLoader<String, SIMD3<Float>>? {
        records.bodyBoundsLoader()
    }

    /// The speeds of the movement type the actor's graph is in.
    public func movementSpeeds(of actor: ReferenceKey) -> MovementType.Speeds? {
        records.movementSpeeds(of: actor)
    }
}

/// The package data, body bounds, and movement speeds `AIWorldAdapter` reads from the records.
struct AIRecordReads {
    let game: any AIWorldHost

    func packageData() -> PackageSessionData? {
        guard let provider = game.aiRecords, let store = provider.packageStore else {
            return nil
        }
        let settings = provider.gameSettings
        var data = PackageSessionData(store: store, conditionFunctions: .standard)
        data.guardWarnings = AggroWarningSettings.resolve(store: settings)
        data.sandboxSettings = SandboxSettings.resolve(store: settings)
        data.bumpSettings = BumpReactionSettings.resolve(store: settings)
        data.followSettings = FollowSettings.resolve(store: settings)
        data.flightDistances = FlightDistances.resolve(store: settings)
        data.movementSpeeds = MovementSpeedSettings.resolve(store: settings)
        data.furnitureArrival = FurnitureArrivalSettings.resolve(store: settings)
        return data
    }

    func bodyBoundsLoader() -> AssetLoader<String, SIMD3<Float>>? {
        guard let fileSystem = game.aiRecords?.scriptFileSystem else { return nil }
        return AssetLoader<String, SIMD3<Float>> { path in
            let file = try NIFFile(data: fileSystem.contents(forPath: path))
            guard let halfExtents = file.boundHalfExtents else {
                throw AssetLoadFailure(reason: "\(path) has no BBX bound")
            }
            return halfExtents
        }
    }

    /// The type the actor's graph state names, else its race's walk type, with the race's
    /// override pair for that type in place of the type's own speeds.
    func movementSpeeds(of actor: ReferenceKey) -> MovementType.Speeds? {
        let name = game.actorGraphWorld.graphs.movementStateName(of: actor)
        guard let types = game.aiRecords?.movementTypes else { return nil }
        let race = game.effectsWorld.race(of: actor)?.details
        let type = name.map { types.type(named: $0) }
            ?? race?.baseMovementType("WKMV").flatMap { types.type(formID: $0) }
        return type.flatMap { ActorMovementSpeeds.speeds(of: $0, race: race) }
    }
}

extension AIWorldAdapter {
    var records: AIRecordReads {
        AIRecordReads(game: game)
    }
}

extension AIFrameSteps {
    func registerAIPackages(stage: SessionStage) {
        let gameSession = stage.gameSession
        gameSession.worldTick.register(.packages) { [weak self] delta in
            guard let self, hosts.packages.runtime != nil else { return }
            hosts.packages.advance(by: Float(delta))
            bumps.advanceBumps()
            CellLockListPursuit(hosts: hosts).step(&lockListPursuit, seconds: Float(delta))
        }
    }

    func registerAIPerception(stage: SessionStage) {
        let gameSession = stage.gameSession
        let renderer = gameSession.renderer
        gameSession.worldTick.register(.perception) { [weak self] delta in
            guard let adapter = self?.perceptionSense else { return }
            adapter.run(adapter.game.perception.advance(by: delta))
            // After the pass, so a trespass is judged against this frame's detection.
            adapter.game.crime.advanceTrespass(by: Double(delta))
            adapter.game.crime.advanceReports(by: Double(delta))
            adapter.game.crime.advanceJail()
            // After the trespass, so the guards see a bounty charged this frame.
            adapter.game.crimeWorld.run(adapter.game.crime.advanceGuardResponse())
        }
        renderer.worldOverlaySources
            .register(identifier: "detection") { [weak self] context, list in
                self?.perceptionSense.game.perception
                    .appendWorldOverlay(context: context, to: &list)
            }
    }

    func registerAIFurniture(stage: SessionStage) {
        let gameSession = stage.gameSession
        gameSession.worldTick.register(.furniture) { [weak self] delta in
            self?.seating.poses.releaseMovedPlayer()
            self?.seating.poses.releaseMovedActors()
            self?.seating.game.furniture.advance(by: delta)
        }
    }

    func registerAIOverlay(stage: SessionStage) {
        let streamer = stage.streamer
        stage.gameSession.renderer.worldOverlaySources
            .register(identifier: "navigation") { [weak streamer] context, list in
                streamer?.navigation.appendNavigationWorldOverlay(context: context, to: &list)
            }
    }
}
