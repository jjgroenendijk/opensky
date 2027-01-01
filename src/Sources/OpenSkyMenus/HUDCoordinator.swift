// The vanilla gameplay HUD: loads `Interface\hudmenu.swf`, starts its AS2
// runtime, and keeps the prompt, meters, and compass in step with the camera.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsSWF
import OpenSkyGameData
public import OpenSkyMenusInterface
import OpenSkyRenderCore
import OpenSkyRendering
public import OpenSkyWorldInterface
import simd

public final class HUDCoordinator {
    public private(set) var isLoaded = false
    private(set) var loadError: String?
    public private(set) var interactionTarget: InteractionTarget?
    /// Where the tracked quests' targets stand, for the compass.
    public private(set) var questTargets: [QuestCompassTarget] = []
    public private(set) var compassLocations: [CompassLocation] = []
    /// The player's own map marker, for the compass.
    public private(set) var playerSetMarker: SIMD3<Float>?
    /// Where the quest targets, the enemies, and the player stand in this frame.
    private(set) var compass: CompassFrame?
    public private(set) var sync = HUDSyncState()
    public private(set) var settings = HUDSettings()
    /// A loading screen hides the HUD, as `LoadingMenu` does in the game.
    public private(set) var isCovered = false

    private let movies: any MenuMovieLoading
    /// Bumped by each start, so only the newest start shows the HUD.
    private var startRequest = 0
    var framePacer = MenuMovieFramePacer()
    /// Answers the movie's `GetButtonFromUserEvent`, which turns `[Look]` into key art.
    public var buttonName: (@MainActor @Sendable (_ userEvent: String, _ gamepad: Bool) -> String?)?
    var frameRate = 0.0
    private var movieFrame: SWFRect?
    /// The menu movies holding the layer, the one drawn last on top.
    var layerHolders: [WeakLayerHolder] = []
    /// Change gate in front of the HUD meter calls.
    var meterBinding = HUDMeterBinding()
    /// What the enemy health bar last showed; nil when it is hidden.
    var publishedEnemy: HUDEnemyHealth?
    private weak let world: any SWFLayerWorld?

    public init(movies: any MenuMovieLoading, world: any SWFLayerWorld? = nil) {
        self.movies = movies
        self.world = world
    }

    var renderer: (any RendererPort)? {
        world?.renderer
    }

    /// The title screen shows no compass, crosshair, or meters, though the HUD stays open.
    public private(set) var isUnderTitle = false

    public func setUnderTitle(_ underTitle: Bool) {
        guard underTitle != isUnderTitle else { return }
        isUnderTitle = underTitle
        renderer?.swfHUDHidden = isHiddenLayer
    }

    var isHiddenLayer: Bool {
        isCovered || isUnderTitle || !settings.layerEnabled
    }

    /// Hides the HUD while a loading screen is up, and shows it again after.
    /// The loading movie draws on the overlay layer, so only the HUD layer hides.
    public func setCovered(_ covered: Bool) {
        isCovered = covered
        renderer?.swfHUDHidden = isHiddenLayer
    }

    /// `Game.SetHudCartMode` sets `cart`; the frame sets the rest from the player.
    public private(set) var modeInputs = HUDModeInputs()
    /// The stack the movie holds, bottom first.
    public private(set) var shownModes: [HUDMode] = []

    /// The HUD shows once its movie is decoded, on its own layer under the menus.
    public func start() {
        guard let renderer else { return }
        guard movies.isAvailable else {
            fail(HUDMovieError.movieLoaderUnavailable, renderer: renderer)
            return
        }
        startRequest += 1
        let request = startRequest
        movies.request(HUDMovieBridge.moviePath, while: { [weak self] in
            self?.startRequest == request
        }, then: { [weak self] result in
            self?.show(result)
        })
    }

    private func show(_ result: Result<SWFMovieScene, AssetLoadFailure>) {
        guard let renderer else { return }
        do {
            let scene = try result.get().addingPictureShapes()
            guard let runtime = try renderer.setSWFHUD(scene, prepare: registerButtonArt) else {
                return
            }
            renderer.swfHUDHidden = isHiddenLayer
            renderer.swfScale = settings.scale
            try HUDMovieBridge.validate(runtime: runtime)
            frameRate = Double(runtime.movie.frameRate)
            movieFrame = runtime.movie.frameSize
            framePacer = MenuMovieFramePacer()
            isLoaded = true
            loadError = nil
            try publish(renderer: renderer, initialize: true)
        } catch {
            fail(error, renderer: renderer)
        }
    }

    public func updateFrame() {
        guard isLoaded, let renderer, let camera = world?.viewCamera else { return }
        refreshActivateKey()
        let heading = HUDCore.headingDegrees(camera.yaw)
        let markers = compassMarkers
        let floating = floatingMarkers(renderer: renderer)
        let update = HUDCore.frameUpdate(
            sync: sync,
            markers: markers, floating: floating,
            heading: heading
        )
        guard !update.isEmpty else { return }
        do {
            try renderer.updateSWFHUD { runtime in
                if update.prompt {
                    publishPrompt(runtime: runtime)
                }
                if update.markers {
                    HUDMovieBridge.setCompassMarkers(markers, runtime: runtime)
                }
                if update.floating {
                    HUDMovieBridge.setFloatingMarkers(floating, runtime: runtime)
                }
                if update.heading {
                    HUDMovieBridge.setCompassHeading(
                        heading, visible: settings.compassEnabled, runtime: runtime
                    )
                }
            }
            markSynced(markers: markers, floating: floating, heading: heading)
        } catch {
            fail(error, renderer: renderer)
        }
    }

    /// Lines the movie showed, newest last, for the readout.
    public private(set) var shownNotifications: [String] = []
    var noticeFilter = NoticeRepeatFilter()
    /// The real time of the last `tick`, in seconds; the notice filter reads it.
    var clock = 0.0

    public func showNotification(_ text: String) {
        post(text)
    }

    /// False when the text showed less than 5 s ago, so the notice and its sound drop.
    @discardableResult
    func post(_ text: String) -> Bool {
        guard noticeFilter.admit(text, now: clock) else { return false }
        shownNotifications = Array((shownNotifications + [text]).suffix(5))
        callMovie { HUDMovieBridge.showNotification(text, runtime: $0) }
        return true
    }

    /// Big notices the movie showed, newest last, for the readout.
    public internal(set) var shownBigNotices: [HUDBigNotice] = []

    public private(set) var shownSubtitle: String?

    /// How open the sneak eye is, 0 to 100; nil while it does not show.
    public internal(set) var shownSneakEye: Int?
    /// The red look of the HUD, which a cast at a bad place gives.
    public internal(set) var shownAlert = false

    /// The help message text last sent to the movie; nil once it is hidden.
    public private(set) var shownHelpMessage: String?

    public func setHelpMessage(_ text: String?) {
        shownHelpMessage = text
        callMovie { HUDMovieBridge.setHelpMessage(text, runtime: $0) }
    }

    func callMovie(_ body: (SWFMovieRuntime) -> Void) {
        guard isLoaded, let renderer else { return }
        do {
            try renderer.updateSWFHUD(body)
        } catch {
            fail(error, renderer: renderer)
        }
    }

    /// The crosshair item's weight, value, and damage or armour rating.
    public private(set) var targetItem: HUDTargetItem?

    /// The key picture the movie shows beside the prompt.
    public private(set) var shownActivateKey: String?

    /// The To line the movie keeps; it shows while no other target is under the crosshair.
    private(set) var shownDoorLine: String?

    /// Text the crosshair shows with no target, such as command mode's Wait There.
    public private(set) var idlePrompt: String?

    /// The game shows no prompt while a script locks the activate control.
    public private(set) var isActivateLocked = false

    /// Applies one readout change. The layer toggle and the scale reach the
    /// renderer only; every other change republishes the movie state.
    public func update(_ change: (inout HUDSettings) -> Void) {
        let old = settings
        change(&settings)
        settings.scale = HUDCore.clampedScale(settings.scale)
        guard isLoaded, let renderer else { return }
        renderer.swfHUDHidden = isHiddenLayer
        renderer.swfScale = settings.scale
        var presentation = settings
        presentation.layerEnabled = old.layerEnabled
        presentation.scale = old.scale
        guard presentation != old else { return }
        do {
            try publish(renderer: renderer, initialize: false)
        } catch {
            fail(error, renderer: renderer)
        }
    }

    /// `initialize` also fills the meters, so only a fresh movie asks for it.
    private func publish(renderer: any RendererPort, initialize: Bool) throws {
        let camera = world?.viewCamera ?? renderer.frameInput.view
        let heading = HUDCore.headingDegrees(camera.yaw)
        let markers = compassMarkers
        let floating = floatingMarkers(renderer: renderer)
        try renderer.updateSWFHUD { runtime in
            if initialize {
                HUDMovieBridge.initialize(
                    runtime: runtime,
                    headingDegrees: heading,
                    markers: markers
                )
                shownDoorLine = nil
                shownActivateKey = activateKey
                HUDMovieBridge.setActivateKey(shownActivateKey, runtime: runtime)
                publishPrompt(runtime: runtime)
                if let shownSneakEye {
                    HUDMovieBridge.setSneakEye(shownSneakEye, after: nil, runtime: runtime)
                }
                if shownAlert {
                    HUDMovieBridge.setAlert(true, runtime: runtime)
                }
            } else {
                HUDMovieBridge.setCompassMarkers(markers, runtime: runtime)
                publishPrompt(runtime: runtime)
            }
            HUDMovieBridge.setFloatingMarkers(floating, runtime: runtime)
            HUDMovieBridge.setCrosshairEnabled(settings.crosshairEnabled, runtime: runtime)
            if initialize {
                shownModes = []
            }
            HUDMovieBridge.setCompassHeading(
                heading, visible: settings.compassEnabled, runtime: runtime
            )
            applyModes(
                HUDModeRules.stacked(HUDModeRules.modes(modeInputs), after: shownModes),
                runtime: runtime
            )
        }
        markSynced(markers: markers, floating: floating, heading: heading)
    }

    private func markSynced(
        markers: [HUDCompassMarker], floating: [HUDFloatingMarker?], heading: Float
    ) {
        sync.promptNeedsUpdate = false
        sync.markers = markers
        sync.floating = floating
        sync.lastHeadingDegrees = heading
    }

    private func fail(_ error: any Error, renderer: any RendererPort) {
        attempt { try renderer.setSWFHUD(nil, prepare: nil) }
        isLoaded = false
        loadError = String(describing: error)
        Self.logger.error("[ERROR] HUD disabled: \(String(describing: error), privacy: .public)")
    }

    private static let logger = EngineLogger(subsystem: "nl.jjgroenendijk.opensky", category: "HUD")
}

extension HUDCoordinator: SubtitlePresenting {
    public func presentSubtitle(_ text: String?) {
        shownSubtitle = text
        callMovie { HUDMovieBridge.setSubtitleText(text, runtime: $0) }
    }
}

extension HUDCoordinator {
    var controlSnapshot: HUDControlSnapshot {
        HUDControlSnapshot(
            prompt: effectivePrompt,
            cameraHeading: world?.viewCamera.map { HUDCore.headingDegrees($0.yaw) },
            scale: settings.scale
        )
    }
}

// MARK: - Modes

extension HUDCoordinator {
    public func setCartMode(_ enabled: Bool) {
        var inputs = modeInputs
        inputs.cart = enabled
        updateModes(inputs)
    }

    /// Keeps the script's cart mode; every other input comes from `inputs`.
    public func updatePlayerModes(_ inputs: HUDModeInputs) {
        var inputs = inputs
        inputs.cart = modeInputs.cart
        updateModes(inputs)
    }

    private func updateModes(_ inputs: HUDModeInputs) {
        modeInputs = inputs
        let modes = HUDModeRules.stacked(HUDModeRules.modes(inputs), after: shownModes)
        guard isLoaded, modes != shownModes else { return }
        callMovie { applyModes(modes, runtime: $0) }
    }

    /// Pops every shown mode, then pushes the new stack, so the movie's own
    /// stack always matches `shownModes`.
    private func applyModes(_ modes: [HUDMode], runtime: SWFMovieRuntime) {
        for mode in shownModes.reversed() {
            HUDMovieBridge.showElements(mode, false, runtime: runtime)
        }
        for mode in modes {
            HUDMovieBridge.showElements(mode, true, runtime: runtime)
        }
        shownModes = modes
        applyClipSwitches(runtime: runtime)
    }

    /// OpenSky's switches write the same `_visible` the movie's modes write, so each
    /// one is applied again after a mode change, and never shows what the top mode hides.
    private func applyClipSwitches(runtime: SWFMovieRuntime) {
        let meters = Set([HUDModeClip.health, .magicka, .stamina].filter {
            settings.metersEnabled && shows($0)
        })
        HUDMovieBridge.setMetersVisible(meters, runtime: runtime)
        HUDMovieBridge.setAuthoredPlaceholderTextEnabled(
            settings.placeholderTextEnabled && shows(.itemInfo), runtime: runtime
        )
        showItemInfo(runtime: runtime)
        if let shownSubtitle {
            HUDMovieBridge.setSubtitleText(shownSubtitle, runtime: runtime)
        }
    }

    public var isCartMode: Bool {
        modeInputs.cart
    }

    public func shows(_ clip: HUDModeClip) -> Bool {
        HUDModeRules.shows(clip, under: shownModes)
    }

    public func setActivateLocked(_ locked: Bool) {
        guard locked != isActivateLocked else { return }
        let oldPrompt = effectivePrompt
        isActivateLocked = locked
        sync.promptNeedsUpdate = sync.promptNeedsUpdate || oldPrompt != effectivePrompt
    }
}

// MARK: - Target and compass

extension HUDCoordinator {
    public func setIdlePrompt(_ text: String?) {
        guard text != idlePrompt else { return }
        let oldPrompt = effectivePrompt
        idlePrompt = text
        sync.promptNeedsUpdate = sync.promptNeedsUpdate || oldPrompt != effectivePrompt
    }

    /// The key bound to Activate, on the device in use.
    private var activateKey: String? {
        buttonName?("Activate", (renderer?.swfGamepadCount ?? 0) > 0)
    }

    /// A new binding or another device changes the picture.
    private func refreshActivateKey() {
        let key = activateKey
        guard key != shownActivateKey else { return }
        shownActivateKey = key
        callMovie { HUDMovieBridge.setActivateKey(key, runtime: $0) }
    }

    public func updateTargetItem(_ item: HUDTargetItem?) {
        guard item != targetItem else { return }
        targetItem = item
        sync.promptNeedsUpdate = true
    }

    public func updateTarget(_ target: InteractionTarget?) {
        let oldPrompt = effectivePrompt
        interactionTarget = target
        sync.promptNeedsUpdate = oldPrompt != effectivePrompt
    }

    public func updateQuestTargets(_ targets: [QuestCompassTarget]) {
        questTargets = targets
    }

    public func updateCompassLocations(_ locations: [CompassLocation]) {
        compassLocations = locations
    }

    public func updatePlayerSetMarker(_ position: SIMD3<Float>?) {
        playerSetMarker = position
    }

    public func updateCompass(_ frame: CompassFrame?) {
        compass = frame
    }

    /// The markers the movie holds now, for the readout.
    public var shownCompassMarkers: [HUDCompassMarker] {
        sync.markers
    }

    public var shownFloatingMarkers: [HUDFloatingMarker] {
        sync.floating.compactMap(\.self)
    }

    /// The To line first: clearing it also clears the crosshair text.
    private func publishPrompt(runtime: SWFMovieRuntime) {
        let line = doorLine
        if line != shownDoorLine {
            HUDMovieBridge.setLoadDoorLine(line, runtime: runtime)
            shownDoorLine = line
        }
        HUDMovieBridge.setActivationPrompt(
            line == nil ? effectivePrompt : nil, item: shownItem, runtime: runtime
        )
        showItemInfo(runtime: runtime)
    }

    private func showItemInfo(runtime: SWFMovieRuntime) {
        HUDMovieBridge.setItemInfoVisible(
            (shownItem != nil || settings.placeholderTextEnabled) && shows(.itemInfo),
            runtime: runtime
        )
    }

    /// No item shows without a prompt.
    var shownItem: HUDTargetItem? {
        effectivePrompt == nil ? nil : targetItem
    }

    /// The To line of an automatic door. The Activate lock does not hide it, because the
    /// streamer already stops the door while only Activate is locked.
    var doorLine: String? {
        guard interactionTarget?.interaction.isAutomaticDoor == true else { return nil }
        return HUDCore.effectivePrompt(settings, target: interactionTarget)
    }

    public var effectivePrompt: String? {
        if let doorLine {
            return doorLine
        }
        return isActivateLocked ? nil : HUDCore.effectivePrompt(settings, target: interactionTarget)
            ?? (interactionTarget == nil && settings.promptEnabled ? idlePrompt : nil)
    }

    private var compassMarkers: [HUDCompassMarker] {
        compass.map {
            CompassRules.markers(in: $0, locations: compassLocations, playerSet: playerSetMarker)
        } ?? []
    }

    /// The HUD covers the whole view, so the view's own projection places the markers.
    private func floatingMarkers(renderer: any RendererPort) -> [HUDFloatingMarker?] {
        guard
            settings.floatingMarkersEnabled, let compass, let camera = world?.viewCamera,
            let frameSize = movieFrame
        else { return [] }
        let projection = renderer.projectionMatrix
        return FloatingMarkerRules.markers(in: compass, view: FloatingMarkerRules.View(
            viewProjection: projection * camera.viewMatrix(),
            aspect: projection.columns.1.y / projection.columns.0.x,
            frameSize: frameSize, movieScale: settings.scale
        ))
    }
}
