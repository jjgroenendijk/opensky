// The pause menu with the cursor: a click without the movie is accept, and a row the
// movie changed itself writes the player setting.

import Foundation
import OpenSkyFormatsSWF
@testable import OpenSkyGameData
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import Testing

struct SystemMenuPointerTests {
    @MainActor
    private static func makeMenu(
        survival: FakeSurvivalWorld? = nil
    ) -> (SystemMenuCoordinator, PlayerSettingsCoordinator) {
        let movies = SWFMovieSource()
        let settings = PlayerSettingsCoordinator(store: PlayerSettingsStore(persistence: nil))
        let menu = SystemMenuCoordinator(
            menuMode: MenuModeController(), movies: movies, hud: HUDCoordinator(movies: movies),
            settings: settings, saves: nil, survival: survival
        )
        return (menu, settings)
    }

    @Test @MainActor
    func aClickWithoutTheMovieIsAccept() {
        let (menu, _) = Self.makeMenu()
        menu.open()
        menu.route(MenuPointerEvent(.pressed, location: .zero, viewSize: SIMD2(800, 600)))
        #expect(!menu.isOpen, "accept on Resume closes the menu")
    }

    @Test @MainActor
    func aRowTheMovieChangedWritesTheSetting() {
        let (menu, settings) = Self.makeMenu()
        menu.open()
        menu.model.select(.settings)
        menu.route(.button(.accept))
        menu.openSettingsCategory(.gameplay)
        menu.changeSetting(id: 0, to: 1)
        #expect(settings.store.bool(.invertLook))
        #expect(menu.settingsPage.selectedRow == .invertLook)
        menu.changeSetting(id: 999, to: 1)
        menu.changeSetting(id: SettingsMovieBridge.masterVolumeID, to: 0)
        #expect(settings.store.bool(.invertLook), "another category's ID changes nothing")
        menu.openSettingsCategory(.audio)
        menu.changeSetting(id: 0x071E64, to: 0.25)
        #expect(settings.store.value(.categoryVolume("AudioCategoryMUS")) == 0.25)
    }

    @Test @MainActor
    func theSurvivalModeRowNeedsTheGlobalToEqualOne() {
        let world = FakeSurvivalWorld()
        let (menu, _) = Self.makeMenu(survival: world)
        let place = SettingsMovieBridge.survivalModePlace
        for (value, id) in [(Float(0), Int?.none), (1, place), (2, nil)] {
            world.values[SurvivalModeCore.canBeEnabledEditorID] = value
            let row = menu.openSettingsCategory(.gameplay)[place]
            #expect(row.definition.id == .survivalMode)
            #expect(row.id == id)
        }
    }

    @Test @MainActor
    func aCategoryRequestFillsTheMovieRows() throws {
        let (menu, _) = Self.makeMenu()
        let rows = menu.openSettingsCategory(.audio)
        let runtime = AS2Runtime()
        let master = runtime.makeObject()
        master.assign(.string("$Master"), for: "text")
        let unknown = runtime.makeObject()
        unknown.assign(.string("$Kinect"), for: "text")
        let list = runtime.makeArray([.object(master), .object(unknown)])
        SettingsMovieBridge.fill(list, with: rows, addsRows: true, runtime: runtime)
        #expect(master.lookup("ID")?.property.value == .integer(27))
        #expect(master.lookup("value")?.property.value == .number(1))
        #expect(unknown.lookup("ID") == nil, "the movie drops a row without an ID")
        #expect(list.arrayLength == 2 + rows.count - 1, "the category volumes are added")
        let added = try #require(list.element(at: 2).objectValue)
        #expect(added.lookup("movieType")?.property.value == .integer(0))
        #expect(added.lookup("ID")?.property.value == .integer(0x0172A1))
    }

    @Test func anOptionChangeCarriesTheRowAndTheValue() {
        let change = SettingsMovieBridge.optionChange([.integer(3), .number(0.25)])
        #expect(change?.row == 3)
        #expect(change?.value == 0.25)
        #expect(SettingsMovieBridge.optionChange([.number(1.5), .integer(1)]) == nil)
        #expect(SettingsMovieBridge.optionChange([.integer(1)]) == nil)
    }
}
