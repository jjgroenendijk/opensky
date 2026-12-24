// The subtitle settings decide which lines show, and a line clears on time.

import OpenSkyGameData
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import Testing

@MainActor
private final class FakeSubtitlePresenter: SubtitlePresenting {
    var shown: [String?] = []

    func presentSubtitle(_ text: String?) {
        shown.append(text)
    }
}

@MainActor
struct SubtitleCoordinatorTests {
    @Test
    func eachSettingGatesItsKindAndALineClearsOnTime() {
        let presenter = FakeSubtitlePresenter()
        let subtitles = SubtitleCoordinator(presenter: presenter)
        subtitles.apply(SubtitleSettings(dialogue: true, general: false))

        #expect(!subtitles.say("Hey, you.", kind: .general, seconds: 2, now: 0))
        #expect(subtitles.say("Hey, you.", kind: .dialogue, seconds: 2, now: 0))
        #expect(subtitles.current == "Hey, you.")
        subtitles.advance(to: 1.9)
        #expect(subtitles.current == "Hey, you.")
        subtitles.advance(to: 2)
        #expect(subtitles.current == nil)
        #expect(presenter.shown == ["Hey, you.", nil])
    }

    @Test
    func turningTheSettingOffHidesTheShownLine() {
        let presenter = FakeSubtitlePresenter()
        let subtitles = SubtitleCoordinator(presenter: presenter)
        subtitles.apply(SubtitleSettings(dialogue: false, general: true))
        #expect(subtitles.say("Run!", kind: .general, seconds: 5, now: 0))
        subtitles.apply(SubtitleSettings(dialogue: true, general: true))
        #expect(subtitles.current == "Run!")
        subtitles.apply(SubtitleSettings(dialogue: true, general: false))
        #expect(subtitles.current == nil)
        #expect(presenter.shown == ["Run!", nil])
        #expect(!subtitles.say("", kind: .dialogue, seconds: 1, now: 0))
    }
}

@MainActor
struct SubtitleSettingsTests {
    @Test
    func theStoreFeedsBothSubtitleSettings() {
        let settings = PlayerSettingsCoordinator(store: PlayerSettingsStore(persistence: nil))
        settings.store.set(.generalSubtitles, to: 1)
        #expect(settings.hud.subtitles == SubtitleSettings(dialogue: false, general: true))
        settings.store.set(.dialogueSubtitles, to: 1)
        #expect(settings.hud.subtitles.shows(.dialogue))
    }

    /// A far speaker shows no subtitle unless its line is forced; a forced or nearer
    /// line keeps its place against a later one.
    @Test
    func distanceAndForceDecideWhichLineShows() {
        let subtitles = SubtitleCoordinator(presenter: FakeSubtitlePresenter())
        subtitles.apply(SubtitleSettings(dialogue: false, general: true))
        let far = SubtitlePlacement(distance: 1300, forced: false)
        #expect(!subtitles.sayAround("Far.", placement: far, seconds: 5, now: 0))
        let forced = SubtitlePlacement(distance: 1300, forced: true)
        #expect(subtitles.sayAround("Forced.", placement: forced, seconds: 5, now: 0))
        let near = SubtitlePlacement(distance: 100, forced: false)
        #expect(!subtitles.sayAround("Near.", placement: near, seconds: 5, now: 1))
        #expect(subtitles.sayAround("Later.", placement: near, seconds: 5, now: 6))
        let nearer = SubtitlePlacement(distance: 50, forced: false)
        #expect(subtitles.sayAround("Nearer.", placement: nearer, seconds: 5, now: 7))
        #expect(subtitles.current == "Nearer.")
    }

    /// `fMaxSubtitleDistance` comes with the settings of the player's INI files.
    @Test
    func theINIDistanceDecidesHowFarALineShows() {
        let catalog = PlayerSettingsCatalog(
            definitions: PlayerSettingsCatalog.vanilla.definitions, audioCategories: [],
            maximumSubtitleDistance: 2000
        )
        let settings = PlayerSettingsCoordinator(
            store: PlayerSettingsStore(catalog: catalog, persistence: nil)
        )
        settings.store.set(.generalSubtitles, to: 1)
        let subtitles = SubtitleCoordinator(presenter: FakeSubtitlePresenter())
        subtitles.apply(settings.hud.subtitles)
        let far = SubtitlePlacement(distance: 1300, forced: false)
        #expect(subtitles.sayAround("Far.", placement: far, seconds: 5, now: 0))
        let farther = SubtitlePlacement(distance: 2001, forced: false)
        #expect(!subtitles.sayAround("Farther.", placement: farther, seconds: 5, now: 6))
    }
}
