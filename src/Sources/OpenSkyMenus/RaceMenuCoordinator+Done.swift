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
        guard
            let model, let world, !isAskingDone, !isNamingToFinish, !isEditingName, !isClosing
        else {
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
                startClosing()
            } else {
                startFinishingName()
            }
        }
    }

    /// The question's movie covers the race menu's while it answers, so the name field shows
    /// on the first tick with the race menu's movie back on screen.
    private func startFinishingName() {
        typedName = ""
        isNamingToFinish = true
        namesFieldPending = true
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

    /// The menu fades out while the camera glides back, and closes at the end of the glide.
    func startClosing() {
        guard isOpen, !isClosing else { return }
        endNaming()
        isClosing = true
        guard movieLoaded, let renderer = world?.renderer else { return }
        attempt { try renderer.updateSWFRuntime { $0.callMovie("FadeOut") } }
    }

    /// The camera is back on the stored pose.
    public func finishClosing() {
        guard isClosing else { return }
        close()
    }

    /// Whether every character is in the font configuration's `validNameChars`. The name is
    /// taken as typed, spaces included.
    private func accepts(_ name: String) -> Bool {
        SWFFontConfig.accepts(
            name: name, allowed: movie.validNameCharacters, language: movie.nameLanguage
        )
    }

    /// Accept with a valid name closes the menu, an empty one does nothing, and one with a
    /// character that is not allowed goes back to the menu without a new name.
    /// Cancel goes back to the menu, which stays open.
    /// Until the field shows, a key answers nothing.
    func routeFinishingName(_ event: MenuInputEvent) {
        guard !movieIsComing else { return }
        switch event {
        case .button(.accept):
            guard !typedName.isEmpty else { return }
            let name = typedName
            callNameEntry("onAccept")
            answerField(name)
        case .button(.cancel):
            endNaming()
            callNameEntry("onCancel")
        default:
            break
        }
    }

    /// The field's own answer after a click on its buttons: a text accepts, none cancels.
    /// The field sends its text again when it has faded out, which is no answer any more.
    func takeFieldAnswer(_ name: String?) {
        guard isNamingToFinish else { return }
        guard let name else { return endNaming() }
        answerField(name)
    }

    private func answerField(_ name: String) {
        guard accepts(name) else { return endNaming() }
        finishNaming(name)
    }

    /// The erase key of the keyboard went down or up. A held one erases again and again.
    public func holdErase(_ held: Bool) {
        eraseRepeat = HeldKeyRepeat(isHeld: held && isNamingToFinish)
    }

    func repeatErase(now: Double) {
        for _ in 0 ..< eraseRepeat.due(at: now) {
            _ = type("\u{8}")
        }
    }

    /// AppKit gives arrow and function keys as characters of a private range.
    static func isText(_ character: Character) -> Bool {
        !character.isNewline && character != "\t"
            && !character.unicodeScalars.contains { (0xF700 ... 0xF8FF).contains($0.value) }
    }

    private func finishNaming(_ name: String) {
        model?.setName(name)
        publishAcceptedName()
        startClosing()
    }

    private func endNaming() {
        isNamingToFinish = false
        namesFieldPending = false
        eraseRepeat = HeldKeyRepeat()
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

    private func publishAcceptedName() {
        guard movieLoaded, let name = model?.identity.name, let renderer = world?.renderer else {
            return
        }
        attempt {
            try renderer.updateSWFRuntime {
                $0.callMovie("SetNameText", arguments: [.string(name)])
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
