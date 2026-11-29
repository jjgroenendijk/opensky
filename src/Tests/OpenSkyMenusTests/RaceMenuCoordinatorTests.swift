// The race menu rules and its shell over the real menu stack and a fake world.

import OpenSkyActorsInterface
import OpenSkyEngineTesting
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyRendering
import Testing

@MainActor
private final class FakeRaceMenuWorld: RaceMenuWorld, MenuInputConsumer {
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

    var renderer: (any RendererPort)? {
        nil
    }

    func handleMenuInput(_ event: MenuInputEvent) {}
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
        #expect(!menu.isOpen)
    }

    @Test @MainActor
    func theDoneKeyCloses() {
        let menu = RaceMenuCoordinator(menuMode: MenuModeController(), world: FakeRaceMenuWorld())
        menu.open(limited: false)
        menu.route(.button(.xButton))
        #expect(!menu.isOpen)
    }
}
