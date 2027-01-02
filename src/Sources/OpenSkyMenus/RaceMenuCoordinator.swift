// Opens the race menu on the menu stack, routes keys and typed text to
// `RaceMenuModel`, and hands the result to the world. It shows the vanilla
// `racesex_menu.swf` movie when it loads; see docs/skyrim/ui/race-menu.md.

import Foundation
public import OpenSkyActorsInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyMenusInterface
public import OpenSkyRendering

/// What the race menu reads from and writes to the running game.
public protocol RaceMenuWorld: AnyObject {
    /// The player's identity now: the saved one, else the `Player` record's.
    var playerIdentity: PlayerIdentityState? { get }
    /// The vanilla `Player` record's identity, before any change.
    var recordIdentity: PlayerIdentityState? { get }
    var playableRaces: [RaceChoice] { get }
    /// The `sRSM` game settings the menu shows.
    var raceMenuLabels: RaceMenuLabels { get }
    /// The head parts, colours, tint masks, complexions, and presets of a race and sex.
    func raceMenuOptions(race: FormID, isFemale: Bool) -> RaceMenuOptions
    /// Stores the identity and rebuilds the player's body.
    func applyPlayerIdentity(_ identity: PlayerIdentityState)
    /// Fires `OnRaceSwitchComplete` on the player's scripts.
    func raceMenuClosed()
    /// Takes off the gear over the race's head and hair slots and the held items; returns
    /// what came off.
    func takeOffForRaceMenu() -> [FormID]
    func putBackAfterRaceMenu(_ items: [FormID])
    /// The race's preset faces (`RPRM` or `RPRF`), each read from its NPC_ record.
    func racePresets(race: FormID, isFemale: Bool) -> [RacePreset]
    var menuInputConsumer: (any MenuInputConsumer)? { get }
    var renderer: (any RendererPort)? { get }
    /// A real variable of the player's behaviour graph; nil when the graph has none.
    func playerGraphReal(named name: String) -> Float?
    func setPlayerGraphReal(_ value: Float, named name: String)
    func raisePlayerGraphEvent(_ name: String)
    /// Turns the player's head look target by the look; nil gives the view's target back.
    func setPlayerHeadLook(_ look: RaceMenuHeadLook?)
    var raceMenuDoneTexts: GameSettingTexts<RaceMenuDoneText> { get }
    /// Shows a message box over the menu; `answer` gets the picked button's index.
    func askRaceMenuQuestion(_ text: String, buttons: [String], answer: @escaping (Int) -> Void)
}

/// One preset face a race offers in the race menu.
nonisolated public struct RacePreset: Equatable, Sendable {
    public let name: String
    public let face: PlayerFace

    public init(name: String, face: PlayerFace) {
        self.name = name
        self.face = face
    }
}

public final class RaceMenuCoordinator {
    public static let identifier = MenuIdentifier.raceMenu

    public internal(set) var model: RaceMenuModel?
    /// The type counts the menu may offer, from the game settings.
    public let morphCounts: FaceMorphCounts
    public private(set) var isEditingName = false
    /// Done was confirmed and the menu waits for the name that closes it.
    public internal(set) var isNamingToFinish = false
    /// A Done question is on screen.
    public internal(set) var isAskingDone = false
    /// The name field waits for the race menu movie to be on screen again.
    var namesFieldPending = false
    /// The menu is confirmed and fades out; it closes when the camera is back.
    public internal(set) var isClosing = false
    /// How often a race or sex change reloaded the player's model since the menu opened.
    public internal(set) var modelReloads = 0
    /// The face shot, or the whole body after the movie's `ZoomPC(false)`.
    public internal(set) var isZoomedIn = true
    public internal(set) var lastResult: String?
    /// The movie is the menu the player sees; the engine rows stay the fallback.
    public private(set) var movieEnabled = true
    /// Movie calls made during input, applied once the movie returns.
    var pendingMovieRequests: [RaceMenuMovieBridge.Request] = []
    var framePacer = MenuMovieFramePacer()
    let movies: (any MenuMovieLoading)?
    let hud: (any MenuLayerOwner)?
    public internal(set) var typedName = ""
    var eraseRepeat = HeldKeyRepeat()
    /// The head look while the menu is open.
    public internal(set) var headLook: RaceMenuHeadLook?
    /// What the open menu took off, put back on when it closes.
    private var takenOff: [FormID] = []
    /// `LookAtOnGain` from before the menu, put back on close.
    var storedLookGain: Float?
    /// The preset applied last, so the next press moves on from it.
    private var presetIndex: Int?
    let menuMode: MenuModeController
    weak let world: (any RaceMenuWorld)?

    public init(
        menuMode: MenuModeController, movies: (any MenuMovieLoading)? = nil,
        hud: (any MenuLayerOwner)? = nil,
        world: (any RaceMenuWorld)? = nil, morphCounts: FaceMorphCounts = .vanilla
    ) {
        self.menuMode = menuMode
        self.movies = movies
        self.hud = hud
        self.world = world
        self.morphCounts = morphCounts
    }

    lazy var movie = MenuMovieSession(
        movies: movies, hud: hud, label: "race menu movie", logger: nil
    ) { [weak self] in self?.world?.renderer }

    public var movieLoaded: Bool {
        movie.isLoaded
    }

    var movieError: String? {
        movie.error
    }

    /// The movie was asked for and is not on screen yet, as after a question covered it.
    var movieIsComing: Bool {
        movie.holdsLayer && !movieLoaded && movieError == nil
    }

    public var isOpen: Bool {
        model != nil
    }

    /// False when there is no identity to edit, such as before a world loads.
    @discardableResult
    public func open(limited: Bool) -> Bool {
        guard model == nil, let world, let identity = world.playerIdentity else { return false }
        model = RaceMenuModel(
            identity: identity, races: world.playableRaces, limited: limited,
            options: world.raceMenuOptions(race: identity.race, isFemale: identity.isFemale)
        )
        model?.labels = world.raceMenuLabels
        model?.morphCounts = morphCounts
        // The reset tint list and its skin colour show at once, before any slider moves.
        if !limited, let reset = model?.identity {
            world.applyPlayerIdentity(reset)
        }
        headLook = RaceMenuHeadLook()
        takenOff = world.takeOffForRaceMenu()
        posePlayer()
        isEditingName = false
        isNamingToFinish = false
        isAskingDone = false
        isClosing = false
        modelReloads = 0
        // The limited menu opens on the body framing.
        isZoomedIn = !limited
        menuMode.inputConsumer = world.menuInputConsumer
        menuMode.present(Self.identifier)
        if movieEnabled {
            startMovie()
        }
        return true
    }

    public func route(_ event: MenuInputEvent) {
        guard !isClosing else { return }
        if isNamingToFinish {
            routeFinishingName(event)
            return
        }
        // The movie's Done button only answers a click, so the engine reads its key.
        if movieLoaded, event == .button(.xButton) {
            requestDone()
            return
        }
        if case let .pointer(deltaX, deltaY) = event, headLook?.isDragging == true {
            headLook?.drag(deltaX: deltaX, deltaY: deltaY)
            world?.setPlayerHeadLook(headLook)
            return
        }
        if movieLoaded, let renderer = world?.renderer {
            routeMovie(event, renderer: renderer)
            return
        }
        routeModel(event)
    }

    /// The menu without its movie: the model takes the event.
    private func routeModel(_ event: MenuInputEvent) {
        guard var model else { return }
        if isEditingName {
            switch event {
            case .button(.accept): finishName(apply: true)
            case .button(.cancel): finishName(apply: false)
            default: break
            }
            return
        }
        let before = model.identity
        let action = model.handle(event)
        _ = refreshOptions(&model, before: (before.race, before.isFemale))
        self.model = model
        // A slider shows on the head at once, not only when the menu closes.
        if model.identity != before, action != .done {
            show(model.identity, after: before)
        }
        switch action {
        case .done: requestDone()
        case .editName: startName()
        case nil: break
        }
    }

    /// Typed characters while the name row is being edited. False when the
    /// menu does not take text now, so the key goes elsewhere.
    public func type(_ text: String) -> Bool {
        guard isEditingName || isNamingToFinish else { return false }
        for character in text {
            if character == "\u{7F}" || character == "\u{8}" {
                if !typedName.isEmpty {
                    typedName.removeLast()
                }
            } else if Self.isText(character), typedName.count < PlayerIdentityState.nameLimit {
                typedName.append(character)
            }
        }
        if isNamingToFinish {
            publishMovieName(typedName)
        }
        return true
    }

    private func startName() {
        guard let model, !model.isLimited else { return }
        typedName = model.identity.name
        isEditingName = true
    }

    private func finishName(apply: Bool) {
        if apply {
            model?.setName(typedName)
        }
        isEditingName = false
    }

    public func close() {
        guard let model else { return }
        self.model = nil
        releasePlayer()
        stopMovie()
        isEditingName = false
        isNamingToFinish = false
        isAskingDone = false
        isClosing = false
        menuMode.dismiss(Self.identifier)
        world?.applyPlayerIdentity(model.identity)
        world?.putBackAfterRaceMenu(takenOff)
        takenOff = []
        world?.raceMenuClosed()
        let race = model.value(.race)
        lastResult = "\(model.identity.name), \(race), \(model.value(.sex))"
    }

    /// Puts the player back to the `Player` record; only while the menu is closed.
    func resetToRecord() {
        guard !isOpen, let world, let identity = world.recordIdentity else { return }
        world.applyPlayerIdentity(identity)
        lastResult = "Reset to the Player record"
    }

    /// Puts the next or previous preset face of the player's race on the player;
    /// only while the menu is closed.
    func applyPreset(offset: Int) {
        guard !isOpen, let world, var identity = world.playerIdentity else { return }
        let presets = world.racePresets(race: identity.race, isFemale: identity.isFemale)
        guard !presets.isEmpty else {
            lastResult = "No presets for this race"
            return
        }
        let index = presetIndex.map {
            ($0 + offset % presets.count + presets.count) % presets.count
        } ?? (offset < 0 ? presets.count - 1 : 0)
        presetIndex = index
        identity.face = presets[index].face
        world.applyPlayerIdentity(identity)
        lastResult = "Preset \(index + 1) of \(presets.count): \(presets[index].name)"
    }

    public var snapshot: RaceMenuSnapshot {
        RaceMenuSnapshot(
            isLimited: model?.isLimited ?? false,
            rows: model.map { model in
                model.rows.map { row in
                    let typing = (isEditingName || isNamingToFinish) && row == .name
                    let value = typing ? typedName + "_" : model.value(row)
                    return "\(model.label(row)): \(value)"
                }
            } ?? [],
            selectedIndex: model?.selectedIndex ?? 0,
            lastResult: lastResult,
            headLook: headLook?.value,
            face: ((model?.identity ?? world?.playerIdentity).map { Self.faceLines($0.face) } ?? [])
                + (model?.bodyToneLine.map { [$0] } ?? []),
            movie: TitleMenuMovieSnapshot(
                isLoaded: movieLoaded,
                error: movieError
            ),
            doneStep: isAskingDone ? "question" : isNamingToFinish ? "name"
                : isClosing ? "closing" : nil
        )
    }
}

extension RaceMenuCoordinator {
    nonisolated static func faceLines(_ face: PlayerFace) -> [String] {
        let labels = RaceMenuModel.sliderLabels + ["Vampire"]
        let complexion = face.faceTexture.map { "Complexion: \($0)" } ?? "Complexion: race default"
        let sliders = face.morphs.enumerated().filter { $0.element != 0 }.map { index, value in
            let label = labels.indices.contains(index) ? labels[index] : "Slider \(index)"
            return unsafe String(format: "%@ %.2f", label, value)
        }
        let tints = face.tints.map { tint in
            unsafe String(
                format: "mask %d rgb %d %d %d at %.2f", tint.maskIndex, tint.color.x, tint.color.y,
                tint.color.z, tint.strength
            )
        }
        let weight = unsafe String(format: "Weight: %.0f", face.weight)
        return [
            weight,
            "Sliders: " + (sliders.isEmpty ? "all 0" : sliders.joined(separator: ", ")),
            "Parts: " + face.parts.map(String.init).joined(separator: " "),
            "Tints: " + (tints.isEmpty ? "none" : tints.joined(separator: "; ")),
            "Head parts: " + (face.headParts.isEmpty
                ? "record" : face.headParts.map { "\($0)" }.joined(separator: " ")),
            "Hair color: " + (face.hairColor.map { "\($0)" } ?? "record"), complexion
        ]
    }
}
