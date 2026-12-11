// The "HDR display" option: on a display with headroom, the tone map pass lets the
// brightest scene colours go past the white of the HUD (docs/rendering/image-space.md).

import MetalKit
import QuartzCore

/// What the HDR display option did this frame.
nonisolated public struct DisplayHeadroomState: Equatable, Sendable {
    /// The player setting.
    public var enabled = false
    /// How many times brighter than white the screen can show now; 1 without headroom.
    public var screenHeadroom: Float = 1
    /// The headroom the tone map uses: the screen's while the option is on, else 1.
    public var headroom: Float = 1

    public init() {}

    /// The headroom the tone map uses, from the option and the screen's value.
    public static func headroom(enabled: Bool, screen: Float) -> Float {
        guard enabled, screen.isFinite, screen > 1 else { return 1 }
        return screen
    }

    /// How much a pixel past white is lifted: 1 at or below white, and towards the
    /// headroom as the pre-curve luminance grows. The shader holds the same formula.
    public static func lift(luminance: Float, headroom: Float) -> Float {
        guard headroom > 1, luminance.isFinite else { return 1 }
        let over = max(luminance - 1, 0)
        return 1 + (headroom - 1) * over / (1 + over)
    }
}

extension Renderer {
    /// Reads the screen's headroom and switches the layer to extended range while the option
    /// is on. With it off, the layer keeps the plain linear sRGB space, so the picture is
    /// the same as before.
    func updateDisplayHeadroom(view: MTKView, layer: CAMetalLayer) {
        let value = unsafe view.window?.screen?.maximumExtendedDynamicRangeColorComponentValue
        let screen = Float(value ?? 1)
        displayHeadroom.screenHeadroom = screen
        displayHeadroom.headroom = DisplayHeadroomState.headroom(
            enabled: displayHeadroom.enabled, screen: screen
        )
        let extended = displayHeadroom.enabled && view.colorPixelFormat == .rgba16Float
        guard layer.wantsExtendedDynamicRangeContent != extended else { return }
        layer.wantsExtendedDynamicRangeContent = extended
        view.colorspace = CGColorSpace(
            name: extended ? CGColorSpace.extendedLinearSRGB : CGColorSpace.linearSRGB
        )
    }
}
