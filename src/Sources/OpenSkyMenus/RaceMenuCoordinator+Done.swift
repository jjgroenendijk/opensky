// Done in the race menu: a question, then the name field, then the menu closes. The
// limited menu asks only "Finished?". See docs/skyrim/ui/race-menu-done.md.

import Foundation
import OpenSkyActorsInterface
import OpenSkyFormatsCore
import OpenSkyFormatsSWF
import OpenSkyGameData
import OpenSkyMenusInterface
import OpenSkyRendering

extension RaceMenuCoordinator {
    /// The movie's name field. It is part of the race menu movie, not `textentry.swf`.
    static let nameEntryPath = "/RaceSexMenuBaseInstance/RaceSexPanelsInstance/NameEntryInstance"
    static let nameInputPath = nameEntryPath + "/TextInputInstance"

    /// The Done key or button. Ignored while a question or the name field is up.
    func requestDone() {
        guard let model, let world, !isAskingDone, !isNamingToFinish, !isEditingName else {
            return
        }
        let texts = world.raceMenuDoneTexts
        let question = model.isLimited ? texts[.finished] : texts[.confirm]
        isAskingDone = true
        let buttons = [texts[.ok], texts[.cancel]]
        world.askRaceMenuQuestion(question, buttons: buttons) { [weak self] button in
            guard let self, isAskingDone else { return }
            isAskingDone = false
            guard button == 0, let model = self.model else { return }
            if model.isLimited {
                close()
            } else {
                startFinishingName(model.identity.name)
            }
        }
    }

    /// The question's box is still the movie on screen while it answers, so the name
    /// field shows on the race menu's next tick.
    private func startFinishingName(_ name: String) {
        typedName = name
        isNamingToFinish = true
        namesFieldPending = movieLoaded
    }

    func showPendingNameField(renderer: any RendererPort) {
        guard namesFieldPending, menuMode.topMenu == Self.identifier else { return }
        namesFieldPending = false
        attempt {
            try renderer.updateSWFRuntime { runtime in
                runtime.callMovie("ShowTextEntry", arguments: [.boolean(true)])
                runtime.callMovie("ShowTextEntryField")
            }
        }
        publishMovieName(typedName)
    }

    /// Accept with a name that is not empty closes the menu; an empty one does nothing.
    /// Cancel goes back to the menu, which stays open.
    func routeFinishingName(_ event: MenuInputEvent) {
        switch event {
        case .button(.accept):
            let name = typedName.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { return }
            model?.setName(name)
            close()
        case .button(.cancel):
            isNamingToFinish = false
            callNameEntry("onCancel")
        default:
            break
        }
    }

    func publishMovieName(_ name: String) {
        guard movieLoaded, let renderer = world?.renderer else { return }
        attempt {
            try renderer.updateSWFRuntime { runtime in
                MenuMovieText.assign(
                    .string(name), member: "text", atPath: Self.nameInputPath, runtime: runtime
                )
            }
        }
    }

    private func callNameEntry(_ method: String) {
        guard movieLoaded, let renderer = world?.renderer else { return }
        attempt {
            try renderer.updateSWFRuntime { $0.callMovie(method, atPath: Self.nameEntryPath) }
        }
    }
}
