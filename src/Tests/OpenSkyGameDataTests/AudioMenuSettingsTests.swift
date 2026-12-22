// The audio menu's category rows and the `[AudioMenu]` slots that start them.
// Rules: docs/skyrim/formats/sound.md#menu-values-and-audiomenu.

import Foundation
@testable import OpenSkyGameData
import Testing

private final class MemoryPersistence: PlayerSettingsPersistence {
    var data: Data?

    func loadSettings() throws -> Data? {
        data
    }

    func saveSettings(_ data: Data) throws {
        self.data = data
    }
}

@MainActor
struct AudioMenuSettingsTests {
    private static let effects = AudioMenuCategory(
        key: "AudioCategorySFX", formID: 94881, title: "$Effects", defaultValue: 1
    )
    private static let music = AudioMenuCategory(
        key: "AudioCategoryMUS", formID: 466_532, title: "$Music", defaultValue: 0.5
    )
    private static let modded = AudioMenuCategory(
        key: "ModCategoryBells", formID: 0x0100_0800, title: "Bells", defaultValue: 0.25
    )

    private static func ini(_ text: String) -> INISettings {
        INISettings(sources: [INISettingsSource(
            name: "SkyrimPrefs.ini", file: INIFile(data: Data(text.utf8))
        )])
    }

    @Test func aSavedSlotWinsAndANewCategoryTakesTheFirstFreeSlot() {
        var slots = AudioMenuSlots(ini: Self.ini("""
        [AudioMenu]
        uID0=94881
        fVal0=0.3
        uID1=12345
        fVal1=0.9
        """))
        let values = slots.assign([Self.effects, Self.music])
        #expect(values == ["AudioCategorySFX": Double(Float(0.3)), "AudioCategoryMUS": 0.5])
        // The slot naming no menu category was freed, then taken by Music.
        #expect(slots.slots[0] == AudioMenuSlots.Slot(formID: 94881, value: Double(Float(0.3))))
        #expect(slots.slots[1] == AudioMenuSlots.Slot(formID: 466_532, value: 0.5))
        #expect(slots.slots[2] == AudioMenuSlots.Slot(formID: 0, value: 1))
    }

    @Test func aNinthCategoryStartsAtItsDefaultAndIsNotSaved() {
        let eight = (1 ... 8).map {
            AudioMenuCategory(key: "C\($0)", formID: UInt32($0), title: "", defaultValue: 1)
        }
        var slots = AudioMenuSlots()
        let values = slots.assign(eight + [Self.modded])
        #expect(values["ModCategoryBells"] == 0.25)
        #expect(!slots.slots.contains { $0.formID == Self.modded.formID })
    }

    @Test func aLabelLosesAnIDPrefixAndNoTextIsEmpty() {
        #expect(AudioMenuCategory.label("<ID=000012AB>Bells") == "Bells")
        #expect(AudioMenuCategory.label("$Music") == "$Music")
        #expect(AudioMenuCategory.label(nil).isEmpty)
    }

    @Test func theCategoryRowsFollowMasterInMenuOrder() {
        let catalog = PlayerSettingsCatalog.vanilla.withAudioCategories([Self.music, Self.modded])
        let audio = catalog.definitions(in: .audio)
        #expect(audio.map(\.id) == [
            .masterVolume, .categoryVolume("AudioCategoryMUS"), .categoryVolume("ModCategoryBells")
        ])
        #expect(audio.map(\.title) == ["$Master", "$Music", "Bells"])
        #expect(catalog.definition(.categoryVolume("ModCategoryBells"))?.defaultValue == 0.25)
        #expect(catalog.audioCategoryKeys == ["AudioCategoryMUS", "ModCategoryBells"])
        #expect(catalog.audioCategories == [Self.music, Self.modded])
        let loaded = catalog.applyingINIDefaults(Self.ini(""))
        #expect(loaded.audioCategories == [Self.music, Self.modded])
    }

    @Test func theVanillaRowsStartAtTheGamesDefaults() {
        let catalog = PlayerSettingsCatalog.vanilla
        #expect(catalog.definition(.categoryVolume("AudioCategorySFX"))?.defaultValue == 1)
        let music = catalog.definition(.categoryVolume("AudioCategoryMUS"))?.defaultValue ?? 0
        #expect(abs(music - 0.5) < 0.001)
    }

    @Test func aCategoryThatOnlyChangedItsFormIDIsAdopted() {
        let store = PlayerSettingsStore(
            catalog: PlayerSettingsCatalog.vanilla.withAudioCategories([Self.modded]),
            persistence: nil
        )
        let moved = AudioMenuCategory(
            key: Self.modded.key, formID: 0x0200_0800, title: Self.modded.title,
            defaultValue: Self.modded.defaultValue
        )
        store.adoptAudioCategories([moved])
        #expect(store.catalog.audioCategories == [moved])
    }

    @Test func adoptingCategoriesBringsBackASavedValueAndStartsOthersFromTheirSlot() {
        let disk = MemoryPersistence()
        let saved = PlayerSettingsStore(
            catalog: PlayerSettingsCatalog.vanilla.withAudioCategories([Self.modded]),
            persistence: disk
        )
        saved.set(.categoryVolume("ModCategoryBells"), to: 0.75)

        let catalog = PlayerSettingsCatalog.vanilla.applyingINIDefaults(Self.ini("""
        [AudioMenu]
        uID0=94881
        fVal0=0.4
        """))
        let store = PlayerSettingsStore(catalog: catalog, persistence: disk)
        #expect(store.value(.categoryVolume("ModCategoryBells")) == 0)
        store.adoptAudioCategories([Self.effects, Self.modded])
        #expect(store.value(.categoryVolume("ModCategoryBells")) == 0.75)
        #expect(store.value(.categoryVolume("AudioCategorySFX")) == Double(Float(0.4)))
        #expect(store.catalog.definition(.categoryVolume("AudioCategoryMUS")) == nil)
    }
}
