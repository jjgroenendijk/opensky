// The screen-space effects the image-space composite draws, chosen by the game's
// graphics options. docs/rendering/post-effects.md has the effects and their values.

import Foundation

nonisolated public struct PostEffectSettings: Equatable, Sendable {
    /// `[Display] bSAOEnable`.
    public var ambientOcclusion = false
    /// `[Display] bVolumetricLightingEnable`.
    public var volumetricLight = false
    /// `[Display] iVolumetricLightingQuality`: 0 low, 1 medium, 2 high.
    public var volumetricQuality = 1
    /// `[ImageSpace] bDoDepthOfField`: the image space's `DNAM` focus blur.
    public var depthOfField = false
    /// `[ImageSpace] bLensFlare`.
    public var lensFlare = false
    /// `[ImageSpace] iRadialBlurLevel`: 0 to 2, 5, 13, or 21 radial blur taps.
    public var radialBlurLevel = 2
    /// `[Display] bIBLFEnable`: the image-based lens flare.
    public var imageFlare = false
    /// `[Display] bFXAAEnabled`.
    public var fxaa = false
    /// The game's screen-space indirect light, off by default as in the game.
    public var indirectLight = false
    /// `[Display] bScreenSpaceReflectionEnabled`: shiny lit surfaces reflect the screen.
    public var reflections = false
    /// The game's snow subsurface pass (docs/engine/terrain.md#snow-subsurface). The player
    /// setting turns it on by default, as in the game.
    public var snowSubsurface = false

    public init() {}

    /// Whether the composite must read neighbour pixels and the scene depth.
    public var isActive: Bool {
        ambientOcclusion || volumetricLight || depthOfField || lensFlare || fxaa || indirectLight
            || imageFlare || reflections || snowSubsurface
    }

    /// The game's volumetric light grid for the quality.
    public var volumetricGrid: VolumetricLightGrid {
        VolumetricLightGrid.byQuality[min(max(volumetricQuality, 0), 2)]
    }

    /// The game's occluder reach in world units.
    public static let ambientOcclusionRadius: Float = 250
    /// The bias at the screen centre; it grows toward the edge and with depth.
    public static let ambientOcclusionBias: Float = 2.5
    /// The game divides its intensity 15 by the radius to the sixth power.
    public static let ambientOcclusionIntensity: Float = 15
    /// The game's contrast value 0.11 below 0.5 raises the occlusion to `2 × 0.11`.
    public static let ambientOcclusionContrastExponent: Float = 0.22
    /// The history weight falls by 0.3 for each unit the occlusion changed.
    public static let ambientOcclusionHistoryDifference: Float = 0.3
    /// The history weight falls by 200 for each 7000 units the depth changed.
    public static let ambientOcclusionHistoryDepth: Float = 200
    /// The game's indirect light reach in world units.
    public static let indirectLightRadius: Float = 100
    /// The game's default indirect light strength.
    public static let indirectLightStrength: Float = 50
    /// The game's default indirect light bias at the screen centre.
    public static let indirectLightBias: Float = 2.5
    /// The screen-space reflection history weight is scaled by the game's intensity, 0.8;
    /// the scale's source is not confirmed.
    public static let reflectionHistoryScale: Float = 0.8
    /// Past this distance depth precision makes the normals noisy, so occlusion fades
    /// out by here; unverified.
    public static let ambientOcclusionFadeDistance: Float = 4096

    /// How bright the flare ghosts get; unverified.
    public static let lensFlareStrength: Float = 0.6
    /// The near plane of the game's depth buffer, `fNearDistance`, in world units. The
    /// volumetric slices are even in that buffer's depth raised to the sampling range.
    public static let volumetricNearPlane: Float = 15
    /// World units of one density noise cell for each unit of `VOLI` density size;
    /// unverified.
    public static let volumetricCellPerDensitySize: Float = 64
    /// World units per second the noise drifts for each unit of `VOLI` wind speed;
    /// unverified.
    public static let volumetricDriftPerWindSpeed: Float = 4
    /// World units per second the noise falls for each unit of `VOLI` falling speed;
    /// unverified.
    public static let volumetricFallPerFallingSpeed: Float = 64
}

/// The volumetric light grid: screen columns across and down, and depth slices
/// (docs/rendering/post-effects.md#volumetric-light).
nonisolated public struct VolumetricLightGrid: Equatable, Sendable, CustomStringConvertible {
    public let width: Int
    public let height: Int
    public let slices: Int

    /// The game's sizes for `iVolumetricLightingQuality` 0, 1, and 2.
    public static let byQuality = [
        Self(width: 160, height: 96, slices: 50),
        Self(width: 224, height: 128, slices: 70),
        Self(width: 320, height: 192, slices: 90)
    ]

    public var description: String {
        "\(width) x \(height) x \(slices)"
    }
}
