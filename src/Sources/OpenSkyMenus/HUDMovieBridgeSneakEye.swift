// The sneak eye of `hudmenu.swf`. See docs/skyrim/ui/hud.md#the-sneak-eye.

import OpenSkyFormatsSWF

nonisolated extension HUDMovieBridge {
    static let sneakEyePath = "/HUDMovieBaseInstance/StealthMeterInstance"
    static let sneakEyeAnimationPath = "\(sneakEyePath)/SneakAnimInstance"
    static let sneakTextHolderPath = "\(sneakEyePath)/SneakTextHolder"
    static let sneakTextPath = "\(sneakTextHolderPath)/SneakTextClip/SneakTextInstance"

    /// Moves the eye from `last` to `eye`, each 0 to 100, or nil while it does not show.
    static func setSneakEye(_ eye: Int?, after last: Int?, runtime: SWFMovieRuntime) {
        guard let eye else {
            play("FadeOut", atPath: sneakEyePath, runtime: runtime)
            return
        }
        if last == nil {
            play("FadeIn", atPath: sneakEyePath, runtime: runtime)
        }
        if let animation = runtime.node(atPath: sneakEyeAnimationPath, from: runtime.root) {
            runtime.gotoFrame(sneakEyeFrame(eye), of: animation, play: false)
        }
        if last != nil, let text = sneakText(eye) {
            if let field = runtime.node(atPath: sneakTextPath, from: runtime.root) {
                runtime.setText(text, of: field)
            }
            play("Start", atPath: sneakTextHolderPath, runtime: runtime)
        }
    }

    /// The HUD clip has one frame for each look. The movie then shows the crosshair of that
    /// frame (docs/skyrim/ui/hud.md#the-alert-look).
    static func setAlert(_ isAlert: Bool, runtime: SWFMovieRuntime) {
        guard let hud = runtime.node(atPath: targetPath, from: runtime.root) else { return }
        runtime.gotoLabel(isAlert ? "Alert" : "Normal", of: hud, play: false)
        runtime.callMovie("ValidateCrosshair", atPath: targetPath)
    }

    /// The frame counted from 0; the movie counts from 1.
    static func sneakEyeFrame(_ eye: Int) -> Int {
        max(eye * 101 / 100 - 1, 0)
    }

    /// Only the two ends of the eye send a text.
    private static func sneakText(_ eye: Int) -> String? {
        switch eye {
        case 0: "$HIDDEN"
        case 100: "$DETECTED"
        default: nil
        }
    }

    private static func play(_ label: String, atPath path: String, runtime: SWFMovieRuntime) {
        guard let node = runtime.node(atPath: path, from: runtime.root) else { return }
        runtime.gotoLabel(label, of: node, play: true)
    }
}
