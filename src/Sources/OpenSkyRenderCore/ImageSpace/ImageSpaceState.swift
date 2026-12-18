// What the composite pass reads each frame: the resolved baseline, the running
// modifiers, and the debug overrides. Set on the main actor between frames.

import Foundation
import OpenSkyFormatsESM

nonisolated public struct ImageSpaceState: Equatable, Sendable {
    /// Off draws the frame without the composite pass, for an A/B.
    public var passEnabled = true
    public var baseline = BaselineImageSpace.none
    /// Replaces the baseline while set, for a strong-tint check.
    public var forcedBaseline: ResolvedImageSpace?
    public var modifiers = ImageSpaceModifierRuntime()
    /// `Game.FadeOutGame`'s fader, over every modifier.
    public var screenFade = ScreenFade()
    /// The engine's fade for sleep, the skills menu, the world map, and fast travel.
    public var transitionFade = TransitionFade()
    /// A loading screen or its black hold covers the frame; it draws its own cover.
    public var loadingCoverOpen = false
    public var toneMapping = ToneMappingState()

    public init() {}

    /// Whether any fade overlay is open: a script fade, the engine's fade, or a loading cover.
    public var isFadeOverlayOpen: Bool {
        screenFade.isOpen || transitionFade.isOpen || loadingCoverOpen
    }

    /// The baseline in effect: the forced one, else the resolved one.
    public var effectiveBaseline: ImageSpaceParameters {
        forcedBaseline.map { ImageSpaceParameters($0.record) } ?? baseline.parameters
    }

    /// This frame's values, with every modifier and the screen fade applied.
    public var current: ImageSpaceParameters {
        current(withScreenFade: true)
    }

    /// A loading screen leaves out the screen fade, because it draws over the fader.
    public func current(withScreenFade: Bool) -> ImageSpaceParameters {
        var result = modifiers.apply(to: effectiveBaseline)
        if withScreenFade {
            result.fade = ImageSpaceParameters.layer(
                result.fade, over: screenFade.fade, strength: 1
            )
            result.fade = ImageSpaceParameters.layer(
                result.fade, over: transitionFade.fade, strength: 1
            )
        }
        return result
    }
}
