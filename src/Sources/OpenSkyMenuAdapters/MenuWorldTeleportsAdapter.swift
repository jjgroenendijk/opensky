import Foundation
import OpenSkyActorsInterface
public import OpenSkyAgentControl
import OpenSkyAudio
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyLaunch
import OpenSkyLoading
import OpenSkyMagicInterface
import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyPlayer
import OpenSkyProgressionInterface
import OpenSkyRenderCore
public import OpenSkyRendering
public import OpenSkySaveInterface
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `MenuWorldTeleportsAdapter` reads from the session.
@MainActor
public protocol MenuWorldTeleportsHost: AnyObject, SendableMetatype {
    var agentWorld: any AgentWorldPort { get }
    var furniture: any FurniturePort { get }
    var gameSession: (any GameSessionPort)? { get }
    var hud: any HUDPort { get }
    var inventory: any InventoryPort { get }
    var loadingScreens: any LoadingScreenPort { get }
    var mapMenu: any MapMenuPort { get }
    var mountWorld: any MountWorldPort { get }
    var raceMenu: any RaceMenuPort { get }
    var renderer: (any RendererPort)? { get }
    var simulationClock: any SteppedWallClockPort { get }
    var streamer: any CellStreamerPort { get }
}

/// Part of `MenuWorldAdapter`, over its own narrow host.
public struct MenuWorldTeleportsAdapter {
    public let game: any MenuWorldTeleportsHost
    public let state: MenuPartState
}

extension MenuWorldTeleportsAdapter {
    /// Moves the player the way `debug.teleport` does.
    public func teleportPlayer(_ target: AgentTeleportTarget, openingRaceMenu: Bool) {
        movePlayer(openingRaceMenu: openingRaceMenu) { [game] () throws(AgentFailure) in
            try game.agentWorld.teleportJob(to: target)
        }
    }

    /// A new game takes the player off the opening ride.
    public func endRides() {
        game.mountWorld.endRides()
    }

    /// A load puts the player back where the save was made, behind the loading screen.
    public func restorePlayerPlace(_ place: SavePlayerPlace) {
        var indoors = false
        if case .interior = place.cell {
            indoors = true
        }
        game.mapMenu.gameLoaded(indoors: indoors)
        game.streamer.gameLoaded(indoors: indoors)
        if let zoom = place.zoom {
            game.gameSession?.motion.setThirdPersonZoom(target: zoom.target, saved: zoom.saved)
            if let offset = zoom.offset {
                game.gameSession?.motion.setThirdPersonOffset(offset)
            }
        }
        let turn = place.zoom?.freeTurn ?? .zero
        game.gameSession?.motion.freeTurn = FreeTurn(yaw: turn.x, pitch: turn.y)
        game.inventory.teammateTrades.saveLoadBegan()
        state.coverNextTeleport = true
        movePlayer(openingRaceMenu: false) { [game] () throws(AgentFailure) in
            try game.agentWorld.teleportJob(to: place)
        }
    }

    /// The launcher's Follow Windows Game, behind the loading screen like a load.
    public func followView(_ target: AgentViewTarget) {
        state.coverNextTeleport = true
        movePlayer(openingRaceMenu: false) { [game] () throws(AgentFailure) in
            try game.agentWorld.viewJob(target)
        }
    }

    public func movePlayer(
        openingRaceMenu: Bool,
        job: () throws(AgentFailure) -> any AgentTeleportJobPort
    ) {
        state.raceMenuAfterTeleport = openingRaceMenu
        if state.coverNextTeleport {
            state.coverNextTeleport = false
            state.teleportCovered = true
            game.loadingScreens.beginLoad(at: state.now().timeIntervalSinceReferenceDate)
        }
        // After the load's cover is up, so no world shows between the two covers.
        liftNewGameCover()
        do {
            state.newGameTeleport = try job().wait
        } catch {
            game.hud.showNotification("Move: \(error.message)")
            liftTeleportCover(at: state.now().timeIntervalSinceReferenceDate)
            finishArrival()
            return
        }
        installStartTicker()
    }

    /// `MoveTo` on the player: the call only stores the place. Without a `heading` the
    /// player keeps the present one. `seat` is the target, unless it is disabled.
    func movePlayerNextFrame(
        to placed: ReferencePlacement, offset: SIMD3<Float>, heading: Float?, seat: ReferenceKey?
    ) {
        guard let cell = placed.location else { return }
        let feet = placed.state.transform.position + offset
        let yaw = heading.map { CombatActorObservation.heading(fromYaw: $0) }
            ?? game.gameSession?.playerYaw ?? 0
        state.scriptMove = ScriptMove(
            place: SavePlayerPlace(cell: cell, feet: feet, yaw: yaw, worldspace: placed.worldspace),
            target: seat, frame: game.simulationClock.frame
        )
        installStartTicker()
    }

    /// Makes the move a script asked for in an earlier frame. Only a short one shows no
    /// loading screen (docs/skyrim/scripting/papyrus-moveto.md#the-player).
    func runScriptMove(from feet: SIMD3<Float>) {
        guard let move = state.scriptMove, game.simulationClock.frame > move.frame else { return }
        state.scriptMove = nil
        let isShort = isShortMove(from: feet, to: move.place)
        state.coverNextTeleport = !isShort
        // A long move unloads the mount, and that ends the tie to its saddle.
        if !isShort {
            game.mountWorld.fallOff()
        }
        movePlayer(openingRaceMenu: false) { [game] () throws(AgentFailure) in
            try game.agentWorld.moveJob(to: move.place, isShort: isShort)
        }
        state.arrivalFurniture = state.newGameTeleport == nil ? nil : move.target
    }

    /// A target that is no loaded furniture with a free place leaves the player standing
    /// (docs/skyrim/scripting/papyrus-moveto.md#the-player).
    private func seatArrivedPlayer() {
        guard let target = state.arrivalFurniture else { return }
        state.arrivalFurniture = nil
        if case let .failure(refusal) = game.furniture.use(target, by: .player, instantly: true) {
            MenusLog.logger.info("[INFO] MoveTo seats nobody: \(refusal.rawValue)")
        }
    }

    /// No world is loaded before the first move of a new game, so that move is never short.
    private func isShortMove(from feet: SIMD3<Float>, to place: SavePlayerPlace) -> Bool {
        guard state.newGameCoverSince == nil else { return false }
        guard case .exterior = place.cell else {
            return game.streamer.interiorScene?.location == place.cell
        }
        guard
            game.streamer.interiorScene == nil,
            place.worldspace == nil || place.worldspace == game.streamer.worldspaceEditorID
        else { return false }
        return simd_distance(SIMD2(feet.x, feet.y), SIMD2(place.feet.x, place.feet.y))
            <= Self.shortMoveDistance
    }

    /// One console-style change of a new game; a refusal shows as a notification.
    func run(_ command: AgentDebugCommand) {
        do {
            _ = try game.agentWorld.perform(command)
        } catch {
            game.hud.showNotification("New game: \(error.message)")
        }
    }

    /// What a new game asked for on arrival, then the race menu.
    private func finishArrival() {
        let steps = state.arrivalSteps
        state.arrivalSteps = []
        steps.forEach(run)
        seatArrivedPlayer()
        openRaceMenuIfAsked()
    }

    private func installStartTicker() {
        guard !state.startTickerInstalled, let gameSession = game.gameSession else { return }
        state.startTickerInstalled = true
        gameSession.frameSteps.register(.newGameTeleport) { [weak game, state] feet in
            guard let game else { return }
            let teleports = MenuWorldTeleportsAdapter(game: game, state: state)
            teleports.runScriptMove(from: feet)
            teleports.pollNewGameTeleport(now: state.now().timeIntervalSinceReferenceDate)
        }
    }

    public func coverUntilFirstMove() {
        state.newGameCoverSince = game.simulationClock.now
        state.newGameCoverFrame = game.simulationClock.frame
        game.loadingScreens.coverRunningWorld()
        installStartTicker()
    }

    private func liftNewGameCover() {
        guard state.newGameCoverSince != nil else { return }
        state.newGameCoverSince = nil
        game.loadingScreens.liftRunningWorldCover()
    }

    /// The opening quest did not move the player, so the world loads where it stands.
    public func abandonNewGameCover() {
        liftNewGameCover()
        game.streamer.isHeld = false
    }

    private func pollNewGameTeleport(now: Double) {
        if
            let since = state.newGameCoverSince,
            game.simulationClock.now - since > Self.newGameCoverLimitSeconds,
            game.simulationClock.frame - state.newGameCoverFrame > Self.newGameCoverLimitFrames
        {
            MenusLog.logger.warning("[WARNING] the opening quest did not move the player")
            abandonNewGameCover()
        }
        if let since = state.arrivalSince {
            liftCoverOnceTheAreaIsIn(since: since, now: now)
            return
        }
        guard let wait = state.newGameTeleport, let result = wait.poll(now).finish else { return }
        state.newGameTeleport = nil
        if case let .failure(error) = result {
            game.hud.showNotification("Move: \(error.message)")
            state.arrivalFurniture = nil
        } else if state.teleportCovered {
            // The move ends once the player's own cell is in. The cover stays until the
            // near grid and its distant ring are in too, as at a session start.
            state.arrivalSince = now
            return
        }
        liftTeleportCover(at: now)
        finishArrival()
    }

    /// The cover waits for the near grid and its ring around the arrival, or a time limit.
    private func liftCoverOnceTheAreaIsIn(since: Double, now: Double) {
        let timedOut = now - since > Self.arrivalCoverLimitSeconds
        guard game.streamer.startAreaReady || timedOut else { return }
        if timedOut {
            MenusLog.logger.warning("[WARNING] the area around the arrival was not ready")
        }
        state.arrivalSince = nil
        liftTeleportCover(at: now)
        finishArrival()
    }

    /// A new or loaded game is played, so the player walks rather than flies.
    private func liftTeleportCover(at now: Double) {
        guard state.teleportCovered else { return }
        state.teleportCovered = false
        game.streamer.beginBodyArrival()
        game.loadingScreens.loadFinished(at: now)
        game.inventory.teammateTrades.saveLoadEnded()
        game.gameSession?.setMovementMode(.walk)
    }

    private func openRaceMenuIfAsked() {
        guard state.raceMenuAfterTeleport else { return }
        state.raceMenuAfterTeleport = false
        game.raceMenu.open(limited: false)
    }
}

extension MenuWorldTeleportsAdapter {
    static let newGameCoverLimitSeconds = 30.0
    /// Scripts advance by the frame, so a slow device gets as many frames as a fast one.
    static let newGameCoverLimitFrames = 900
    /// The farthest horizontal `MoveTo` in one worldspace without a loading screen.
    static let shortMoveDistance: Float = 4096
    /// A stuck build must not trap the player behind the cover.
    static let arrivalCoverLimitSeconds = 90.0
}
