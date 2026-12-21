// The HUD's big quest and shout notices, and notice lines that play a sound.
// See docs/skyrim/ui/journal.md#hud-notices.

import OpenSkyFormatsSWF
public import OpenSkyMenusInterface
import OpenSkyRendering

extension HUDCoordinator {
    public func showBigNotice(_ notice: HUDBigNotice) {
        shownBigNotices = Array((shownBigNotices + [notice]).suffix(5))
        callMovie { HUDMovieBridge.showBigNotice(notice, runtime: $0) }
    }

    /// A plain notice line with its sound.
    public func showNotice(_ text: String, sound: String) {
        if post(text) {
            renderer?.swfSoundPlayer?(sound)
        }
    }
}
