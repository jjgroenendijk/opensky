// The race menu rules and its shell over the real menu stack and a fake world.

import OpenSkyActorsInterface
import OpenSkyEngineTesting
import OpenSkyFormatsESM
import OpenSkyFormatsSWF
import OpenSkyFormatsTesting
import OpenSkyGameData
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyRendering
import simd
import Testing

@MainActor
final class FakeRaceMenuWorld: RaceMenuWorld, MenuInputConsumer {
    let raceMenuLabels = RaceMenuLabels()
    var playerIdentity: PlayerIdentityState? = PlayerIdentityState(
        race: FormID(0x13746), isFemale: false, name: "Prisoner"
    )
    let recordIdentity: PlayerIdentityState? = PlayerIdentityState(
        race: FormID(0x13748), isFemale: true, name: "Record"
    )
    let playableRaces = [
        RaceChoice(formID: FormID(0x13746), name: "Nord"),
        RaceChoice(formID: FormID(0x13748), name: "Redguard")
    ]
    var applied: [PlayerIdentityState] = []
    var worn: [FormID] = [FormID(0x12E4D)]
    var takenOff: [FormID] = []

    func takeOffForRaceMenu() -> [FormID] {
        takenOff = worn
        worn = []
        return takenOff
    }

    func putBackAfterRaceMenu(_ items: [FormID]) {
        worn += items
    }

    var closedCount = 0

    func applyPlayerIdentity(_ identity: PlayerIdentityState) {
        applied.append(identity)
    }

    func raceMenuClosed() {
        closedCount += 1
    }

    func racePresets(race: FormID, isFemale: Bool) -> [RacePreset] {
        race == FormID(0x13746) ? [
            RacePreset(name: "NordPreset01", face: PlayerFace(morphs: [0.5], weight: 20)),
            RacePreset(name: "NordPreset02", face: PlayerFace(weight: 80))
        ] : []
    }

    func raceMenuOptions(race: FormID, isFemale: Bool) -> RaceMenuOptions {
        RaceMenuOptions(presets: racePresets(race: race, isFemale: isFemale))
    }

    var menuInputConsumer: (any MenuInputConsumer)? {
        self
    }

    var port: FakeRendererPort?

    var renderer: (any RendererPort)? {
        port
    }

    func handleMenuInput(_ event: MenuInputEvent) {}

    var graphReals: [String: Float] = ["LookAtOnGain": 0.3]
    var graphEvents: [String] = []
    var headLook: RaceMenuHeadLook?

    func playerGraphReal(named name: String) -> Float? {
        graphReals[name]
    }

    func setPlayerGraphReal(_ value: Float, named name: String) {
        graphReals[name] = value
    }

    func raisePlayerGraphEvent(_ name: String) {
        graphEvents.append(name)
    }

    func setPlayerHeadLook(_ look: RaceMenuHeadLook?) {
        headLook = look
    }

    let raceMenuDoneTexts = GameSettingTexts<RaceMenuDoneText>.vanilla
    var questions: [(text: String, buttons: [String])] = []
    var answer: ((Int) -> Void)?

    func askRaceMenuQuestion(
        _ text: String, buttons: [String], answer: @escaping (Int) -> Void
    ) {
        questions.append((text, buttons))
        self.answer = answer
    }

    func pick(_ button: Int) {
        let answer = answer
        self.answer = nil
        answer?(button)
    }
}

@MainActor
final class AnyLayerOwner: MenuLayerOwner {
    func takeLayer(for _: any MenuLayerHolder) {}
    func release(by _: any MenuLayerHolder) {}
}

struct RaceMenuCoordinatorTests {
    private static let identity = PlayerIdentityState(
        race: FormID(0x13746), isFemale: false, name: "Prisoner"
    )
    private static let races = [
        RaceChoice(formID: FormID(0x13746), name: "Nord"),
        RaceChoice(formID: FormID(0x13748), name: "Redguard")
    ]

    @Test
    func fullMenuStepsRaceSexSlidersAndParts() {
        var model = RaceMenuModel(identity: Self.identity, races: Self.races, limited: false)
        #expect(model.identity.face.morphs.count == 19, "short NAM9 pads to 19")
        #expect(model.rows.first == .race)
        #expect(model.rows.last == .name)
        model.step(.race, by: 1)
        #expect(model.identity.race == FormID(0x13748))
        model.step(.race, by: 1)
        #expect(model.identity.race == FormID(0x13746), "the race list wraps")
        model.step(.sex, by: 1)
        #expect(model.identity.isFemale)
        for _ in 0 ..< 15 {
            model.step(.slider(0), by: 1)
        }
        #expect(model.identity.face.morphs[0] == 1, "sliders clamp at 1")
        model.step(.part(0), by: -1)
        #expect(model.identity.face.parts[0] == 0, "parts clamp at 0")
        model.step(.weight, by: 20)
        #expect(model.identity.face.weight == 100)
    }

    @Test
    func limitedMenuHidesNameAndSexAndLocksTheRace() {
        var model = RaceMenuModel(identity: Self.identity, races: Self.races, limited: true)
        #expect(!model.rows.contains(.sex))
        #expect(!model.rows.contains(.name))
        model.moveSelection(by: 1)
        #expect(model.raceLocked)
        #expect(!model.rows.contains(.race))
        model.setName("Other")
        #expect(model.identity.name == "Prisoner")
    }

    @Test @MainActor
    func aMovieEventRunsInTheRunningMovieThroughThePort() throws {
        let port = try #require(FakeRendererPort())
        port.swfRuntime = try SWFRuntimeFixture.started(tags: [SWFDisplayFixture.showFrameTag])
        let world = FakeRaceMenuWorld()
        let menu = RaceMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.routeMovie(.button(.accept), renderer: port)
        #expect(menu.pendingMovieRequests.isEmpty)
    }

    @Test @MainActor
    func theMenuTakesOffHeadGearWhileOpenAndPutsItBack() {
        let world = FakeRaceMenuWorld()
        let menu = RaceMenuCoordinator(menuMode: MenuModeController(), world: world)
        #expect(menu.open(limited: false))
        #expect(world.worn.isEmpty)
        #expect(world.takenOff == [FormID(0x12E4D)])
        menu.close()
        #expect(world.worn == [FormID(0x12E4D)])
    }

    @Test @MainActor
    func coordinatorTypesTheNameAndAppliesOnClose() {
        let menuMode = MenuModeController()
        let world = FakeRaceMenuWorld()
        let menu = RaceMenuCoordinator(menuMode: menuMode, world: world)
        #expect(menu.open(limited: false))
        #expect(menuMode.topMenu == RaceMenuCoordinator.identifier)
        menu.route(.move(.up))
        menu.route(.button(.accept))
        #expect(menu.isEditingName)
        #expect(menu.type("\u{7F}\u{7F}\u{7F}\u{7F}\u{7F}\u{7F}\u{7F}\u{7F}Ada"))
        menu.route(.button(.accept))
        #expect(!menu.isEditingName)
        #expect(!menu.type("x"), "text goes elsewhere when not editing")
        menu.route(.button(.cancel))
        world.pick(0)
        #expect(menu.type("Ada"))
        menu.route(.button(.accept))
        menu.finishClosing()
        #expect(!menu.isOpen)
        #expect(!menuMode.isMenuMode)
        #expect(world.applied.map(\.name) == ["Prisoner", "Ada"], "opening applies the reset look")
        #expect(world.closedCount == 1)
        #expect(menu.snapshot.lastResult == "Ada, Nord, Male")
    }

    @Test @MainActor
    func aSliderStepReachesTheHeadAtOnce() {
        let world = FakeRaceMenuWorld()
        let menu = RaceMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.open(limited: true)
        menu.route(.move(.down))
        menu.route(.move(.right))
        #expect(world.applied.count == 1, "the first slider applies while the menu is open")
        menu.route(.move(.down))
        #expect(world.applied.count == 1, "moving between rows changes nothing")
    }

    /// The full menu applies its reset look at once; the limited one changes nothing.
    @Test @MainActor
    func openingTheFullMenuAppliesTheLookBeforeAnySlider() {
        let world = FakeRaceMenuWorld()
        let limited = RaceMenuCoordinator(menuMode: MenuModeController(), world: world)
        limited.open(limited: true)
        #expect(world.applied.isEmpty)
        limited.close()
        world.applied.removeAll()
        let full = RaceMenuCoordinator(menuMode: MenuModeController(), world: world)
        full.open(limited: false)
        #expect(world.applied.count == 1)
    }

    @Test @MainActor
    func openWithoutAnIdentityFails() {
        let world = FakeRaceMenuWorld()
        world.playerIdentity = nil
        let menu = RaceMenuCoordinator(menuMode: MenuModeController(), world: world)
        #expect(!menu.open(limited: true))
    }

    @Test @MainActor
    func resetAppliesTheRecordIdentityOnlyWhileClosed() {
        let world = FakeRaceMenuWorld()
        let menu = RaceMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.open(limited: false)
        world.applied.removeAll()
        menu.resetToRecord()
        #expect(world.applied.isEmpty, "the open menu owns the identity")
        menu.close()
        world.applied.removeAll()
        menu.resetToRecord()
        #expect(world.applied.map(\.name) == ["Record"])
        #expect(menu.snapshot.lastResult == "Reset to the Player record")
    }

    @Test @MainActor
    func presetsCycleTheRacesFacesAndTheReadoutShowsThem() {
        let world = FakeRaceMenuWorld()
        let menu = RaceMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.applyPreset(offset: 1)
        #expect(world.applied.last?.face.weight == 20)
        #expect(menu.lastResult == "Preset 1 of 2: NordPreset01")
        world.playerIdentity = world.applied.last
        #expect(menu.snapshot.face.contains("Sliders: Nose Length 0.50"))
        menu.applyPreset(offset: 1)
        #expect(world.applied.last?.face.weight == 80)
        menu.applyPreset(offset: 1)
        #expect(menu.lastResult == "Preset 1 of 2: NordPreset01", "the list wraps")
        world.playerIdentity = PlayerIdentityState(race: FormID(0x1), isFemale: false, name: "A")
        menu.applyPreset(offset: 1)
        #expect(menu.lastResult == "No presets for this race")
    }

    @Test @MainActor
    func movieRequestsReachTheHeadAndDoneCloses() throws {
        let world = FakeRaceMenuWorld()
        let menu = RaceMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.open(limited: false)
        #expect(menu.snapshot.movie.error == "No game data located.")
        let model = try #require(menu.model)
        let morph = try #require(model.rows.firstIndex(of: .slider(0)))
        menu.pendingMovieRequests = [.slider(id: morph, value: 0.5), .race(1)]
        menu.applyMovieRequests(renderer: nil)
        #expect(world.applied.last?.face.morphs.first == 0.5)
        #expect(world.applied.last?.race == FormID(0x13748))
        menu.pendingMovieRequests = [.done]
        menu.applyMovieRequests(renderer: nil)
        #expect(menu.snapshot.doneStep == "question")
        world.pick(0)
        #expect(menu.type("Ada"))
        menu.route(.button(.accept))
        menu.finishClosing()
        #expect(!menu.isOpen)
    }

    @Test @MainActor
    func doneAsksThenTakesTheNameThatCloses() {
        let world = FakeRaceMenuWorld()
        let menu = RaceMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.open(limited: false)
        menu.route(.button(.xButton))
        #expect(world.questions.map(\.text) == ["Are you sure you want to be this character?"])
        #expect(world.questions.first?.buttons == ["Ok", "Cancel"])
        menu.route(.button(.xButton))
        #expect(world.questions.count == 1, "a second Done waits for the first answer")
        world.pick(0)
        #expect(menu.snapshot.doneStep == "name")
        menu.route(.button(.accept))
        #expect(menu.snapshot.doneStep == "name", "an empty name does not close the menu")
        menu.route(.button(.cancel))
        #expect(menu.isOpen && menu.snapshot.doneStep == nil, "cancel goes back to the menu")
        menu.route(.button(.xButton))
        world.pick(1)
        #expect(menu.isOpen && menu.snapshot.doneStep == nil, "Cancel keeps the menu")
        menu.route(.button(.xButton))
        world.pick(0)
        #expect(menu.type("Ada"))
        menu.route(.button(.accept))
        menu.finishClosing()
        #expect(!menu.isOpen)
        #expect(world.applied.last?.name == "Ada")
    }
}

@MainActor
extension RaceMenuCoordinatorTests {
    @Test func aPendingNameFieldShowsOnceWhileTheRaceMenuIsOnTop() throws {
        let port = try #require(FakeRendererPort())
        port.swfRuntime = try SWFRuntimeFixture.started(tags: [SWFDisplayFixture.showFrameTag])
        let world = FakeRaceMenuWorld()
        let menu = RaceMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.namesFieldPending = true
        menu.showPendingNameField(renderer: port)
        #expect(menu.namesFieldPending, "a closed menu keeps the field waiting")
        menu.open(limited: false)
        menu.showPendingNameField(renderer: port)
        #expect(!menu.namesFieldPending)
    }

    /// The menu stays open, and takes no input, until the camera is back.
    @Test func aConfirmedMenuClosesWhenTheCameraIsBack() {
        let world = FakeRaceMenuWorld()
        let menu = RaceMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.finishClosing()
        menu.open(limited: false)
        menu.finishClosing()
        #expect(menu.isOpen, "only a confirmed menu closes with the camera")
        menu.route(.button(.xButton))
        world.pick(0)
        #expect(menu.type("Ada"))
        menu.route(.button(.accept))
        #expect(menu.isOpen && menu.isClosing)
        #expect(menu.snapshot.doneStep == "closing")
        #expect(world.closedCount == 0)
        menu.route(.button(.xButton))
        menu.route(MenuPointerEvent(.pressed, location: SIMD2(1, 1), viewSize: SIMD2(9, 9)))
        #expect(world.questions.count == 1)
        menu.finishClosing()
        #expect(!menu.isOpen && !menu.isClosing)
        #expect(world.closedCount == 1)
    }

    @Test func aRaceOrSexChangeCountsAsAReload() {
        let world = FakeRaceMenuWorld()
        let menu = RaceMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.open(limited: false)
        menu.pendingMovieRequests = [.slider(id: 3, value: 0.5)]
        menu.applyMovieRequests(renderer: nil)
        #expect(menu.modelReloads == 0)
        menu.pendingMovieRequests = [.race(1)]
        menu.applyMovieRequests(renderer: nil)
        #expect(menu.modelReloads == 1)
    }

    /// A movie with the panels the bridge looks for, and their built lists.
    static func panelMovie() throws -> SWFMovieRuntime {
        let clip: (UInt16, [SWFFixture.Tag]) -> SWFFixture.Tag = { id, tags in
            SWFDisplayFixture.spriteTag(
                characterId: id, frameCount: 1, tags: tags + [SWFDisplayFixture.showFrameTag]
            )
        }
        let runtime = try SWFRuntimeFixture.started(tags: [
            clip(1, []),
            clip(2, [SWFRuntimeFixture.place(1, depth: 1, name: "RaceSexPanelsInstance")]),
            SWFRuntimeFixture.place(2, depth: 1, name: "RaceSexMenuBaseInstance"),
            SWFDisplayFixture.showFrameTag
        ])
        let panels = try #require(
            runtime.node(atPath: RaceMenuMovieBridge.panelsPath, from: runtime.root)
        )
        panels.object.assign(.boolean(true), for: "_CategoriesList")
        return runtime
    }

    /// The font configuration's list is the whole check, spaces and case included. The
    /// accepted name goes to the movie, which then fades out.
    @Test func aNameOutsideTheFontsSetIsRefused() throws {
        let port = try #require(FakeRendererPort())
        port.startsMenuMovies = true
        let runtime = try Self.panelMovie()
        port.swfRuntime = runtime
        let world = FakeRaceMenuWorld()
        world.port = port
        let layers = AnyLayerOwner()
        let menu = try RaceMenuCoordinator(
            menuMode: MenuModeController(), movies: ImmediateMovies(nameCharacters: " Aad"),
            hud: layers, world: world
        )
        menu.open(limited: false)
        #expect(menu.movieLoaded)
        var sent: [String] = []
        for name in ["SetNameText", "FadeOut"] {
            AS2Runtime.method(runtime.runtime, on: runtime.root.object, name: name) { _ in
                sent.append(name)
                return .undefined
            }
        }
        menu.isNamingToFinish = true
        menu.typedName = "Ada!"
        menu.route(.button(.accept))
        #expect(!menu.isClosing && !menu.isNamingToFinish)
        menu.isNamingToFinish = true
        menu.typedName = "Ada A"
        menu.route(.button(.accept))
        #expect(menu.isClosing)
        #expect(menu.model?.identity.name == "Ada A")
        #expect(sent == ["SetNameText", "FadeOut"])
    }

    @Test func theLimitedMenuAsksFinishedWithNoName() {
        let world = FakeRaceMenuWorld()
        let menu = RaceMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.open(limited: true)
        menu.route(.button(.xButton))
        #expect(world.questions.map(\.text) == ["Finished?"])
        world.pick(0)
        #expect(menu.isClosing)
        menu.finishClosing()
        #expect(!menu.isOpen)
    }

    @Test func theMenuPosesThePlayerAndPutsTheLookGainBack() {
        let world = FakeRaceMenuWorld()
        let menu = RaceMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.open(limited: true)
        #expect(world.graphEvents == ["OffsetBoundStandingPlayerInstant"])
        #expect(world.graphReals["LookAtOnGain"] == 0.06)
        #expect(world.headLook == RaceMenuHeadLook())
        menu.close()
        #expect(world.graphReals["LookAtOnGain"] == 0.3)
        #expect(world.headLook == nil)
    }

    /// A race change reloads the model, so the pose runs again and stores 0.06, as in the game.
    @Test func aRaceChangePosesAgainAndKeepsTheSlowGain() {
        let world = FakeRaceMenuWorld()
        let menu = RaceMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.open(limited: false)
        let race = menu.model?.identity.race
        menu.pendingMovieRequests = [.race(race == FormID(0x13746) ? 1 : 0)]
        menu.applyMovieRequests(renderer: nil)
        #expect(menu.model?.identity.race != race)
        #expect(world.graphEvents.count == 2)
        menu.close()
        #expect(world.graphReals["LookAtOnGain"] == 0.06)
    }

    @Test func aDragRightOfTheMenuAndTheStickTurnTheHead() throws {
        let world = FakeRaceMenuWorld()
        let menu = RaceMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.open(limited: true)
        let size = SIMD2<Float>(1000, 500)
        menu.lookPointer(MenuPointerEvent(.pressed, location: SIMD2(300, 200), viewSize: size))
        menu.route(.pointer(deltaX: 60, deltaY: 0))
        #expect(world.headLook?.value == .zero, "a press over the menu side does not look")
        menu.lookPointer(MenuPointerEvent(.pressed, location: SIMD2(600, 200), viewSize: size))
        menu.route(.pointer(deltaX: 60, deltaY: -30))
        #expect(world.headLook?.value == SIMD2(-0.1, 0.1))
        menu.lookPointer(MenuPointerEvent(.released, location: SIMD2(600, 200), viewSize: size))
        menu.route(.pointer(deltaX: 60, deltaY: 0))
        #expect(world.headLook?.value == SIMD2(-0.1, 0.1), "a release ends the look")
        menu.lookStick(SIMD2(1, 0))
        #expect(world.headLook?.value == SIMD2(1, 0))
        menu.lookStick(.zero)
        #expect(world.headLook?.value == SIMD2(1, 0), "a centred stick keeps the look")
        let look = try #require(world.headLook)
        let target = look.target(eye: SIMD3(0, 0, 100), facingYaw: 0)
        #expect(abs(look.yaw + 120 * .pi / 180) < 1e-5, "full right turns 120 degrees clockwise")
        #expect(abs(simd_distance(target, SIMD3(0, 0, 100)) - 50) < 1e-3)
        #expect(target.y < 0, "a clockwise turn from +X looks towards -Y")
    }
}
