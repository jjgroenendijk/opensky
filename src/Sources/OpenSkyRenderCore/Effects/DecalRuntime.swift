// Live decals: flat marks an impact leaves on a surface, such as blood under a
// struck actor. Placing one picks its size, turn, and subtexture; the oldest goes
// when the limit is reached. Pure values, so it tests without Metal. See
// docs/skyrim/rendering/decals.md.

import Foundation
public import OpenSkyFormatsESM
import simd

/// What one decal looks like: a `TXST` diffuse and the `DODT` that sizes and tints it.
nonisolated public struct DecalLook: Equatable, Sendable {
    /// The diffuse texture's VFS key.
    public let texture: String
    public let width: ClosedRange<Float>
    public let height: ClosedRange<Float>
    /// Linear 0-1 tint.
    public let color: SIMD3<Float>
    /// Without the flag the texture is a 2 x 2 grid of variants.
    public let hasSubtextures: Bool
    /// `DODT` `0x2`: blends by the texture's alpha. Without it the decal is opaque.
    public var blends = true
    /// `DODT` `0x4`: pixels with alpha below 128 are thrown away.
    public var alphaTests = false
    /// False for a texture set with no normal map, which draws unlit.
    public var isLit = true
    /// The sun specular exponent of a lit decal; 0 turns specular off.
    public var specular: Float = 0
    /// `DODT` depth: the clip box reaches this far to each side of the surface.
    public var depth: Float = 0
    /// The height map's VFS key; a lit decal with one has parallax.
    public var heightTexture: String?
    /// `DODT` parallax scale and passes, and flag `0x1`: occlusion instead of plain parallax.
    public var parallaxScale: Float = 0
    public var parallaxPasses = 0
    public var parallaxOcclusion = false

    /// The parallax the decal shaders read: 0 none, 1 plain, 2 occlusion.
    public var parallaxMode: Float {
        guard isLit, heightTexture != nil else { return 0 }
        return parallaxOcclusion ? 2 : 1
    }

    /// The colour's fourth value the decal shaders read: 1 blends, 2 alpha-tests, 4 lights,
    /// and 8 times the whole specular exponent above that.
    public var shaderMode: Float {
        let exponent = specular.isFinite ? min(max(specular, 0), Self.largestExponent) : 0
        return (blends ? 1 : 0) + (alphaTests ? 2 : 0) + (isLit ? 4 : 0) + 8 * exponent.rounded()
    }

    /// Keeps `shaderMode` a whole number a 32-bit float holds exactly.
    static let largestExponent: Float = 4096

    /// Nil when the decal data gives no positive size, so nothing could show.
    public init?(texture: String, decal: DecalData, isLit: Bool = true) {
        guard
            decal.maxWidth > 0, decal.maxHeight > 0,
            decal.maxWidth.isFinite, decal.maxHeight.isFinite
        else { return nil }
        self.texture = texture
        width = Self.range(decal.minWidth, decal.maxWidth)
        height = Self.range(decal.minHeight, decal.maxHeight)
        color = SIMD3<Float>(decal.color) / 255
        hasSubtextures = !decal.flags.contains(.noSubtextures)
        blends = decal.flags.contains(.alphaBlending)
        alphaTests = decal.flags.contains(.alphaTesting)
        self.isLit = isLit
        depth = decal.depth.isFinite ? max(decal.depth, 0) : 0
        parallaxScale = decal.parallaxScale.isFinite ? decal.parallaxScale : 0
        parallaxPasses = Int(decal.parallaxPasses)
        parallaxOcclusion = decal.flags.contains(.parallax)
    }

    init(
        texture: String,
        width: ClosedRange<Float>,
        height: ClosedRange<Float>,
        color: SIMD3<Float>,
        hasSubtextures: Bool
    ) {
        self.texture = texture
        self.width = width
        self.height = height
        self.color = color
        self.hasSubtextures = hasSubtextures
    }

    private static func range(_ low: Float, _ high: Float) -> ClosedRange<Float> {
        let lower = low.isFinite ? max(min(low, high), 0) : high
        return lower ... high
    }
}

/// One placed decal. The axes are half its width and height on the surface.
nonisolated public struct Decal: Equatable, Sendable {
    public let id: Int
    public let look: DecalLook
    public let center: SIMD3<Float>
    public let axisU: SIMD3<Float>
    public let axisV: SIMD3<Float>
    /// Origin and extent of the texture cell it shows.
    public let uvRect: SIMD4<Float>
    /// The hit point and the full width as placed, for the spacing rule.
    var hitPoint: SIMD3<Float>
    var width: Float
    /// Seconds since it was placed.
    var age: Float = 0

    var normal: SIMD3<Float> {
        simd_normalize(simd_cross(axisU, axisV))
    }
}

nonisolated public struct DecalRuntime: Sendable {
    /// The game's `[Decals] uMaxDecals` when the settings give none.
    public static let defaultLimit = 1000
    /// The game's `[Display] iMaxDecalsPerFrame` when the settings give none.
    public static let defaultPerFrameLimit = 100
    /// The game's decal distance from the player, a `[Display]` setting.
    public static let defaultDistance: Float = 800
    /// The spacing rule's divisor; the game passes 16 for projectile decals.
    public static let spacingDensity: Float = 16
    /// The shared angle cosine before the first impact sets it.
    public static let startingAngleCosine: Float = 0.25
    /// The smallest angle cosine an impact can set.
    static let smallestAngleCosine: Float = 0.01
    /// How long a decal lives, the game's `[Display]` default.
    public static let defaultLifetime: Float = 30
    /// A decal sits this far off its surface, so it does not flicker in the depth test.
    public static let surfaceOffset: Float = 0.5

    public var enabled = true
    /// The oldest decal goes when a new one would pass this.
    public var limit = Self.defaultLimit {
        didSet { trim() }
    }

    /// The game's `iMaxDecalsPerFrame`: places past it in one frame are dropped. 0 is no cap.
    public var perFrameLimit = Self.defaultPerFrameLimit
    /// A decal farther than this from the viewer is not placed; nil places any distance.
    public var maximumDistance: Float? = Self.defaultDistance
    /// Seconds a decal lives; 0 or less keeps decals until the limit pushes them out.
    public var lifetime = Self.defaultLifetime
    /// The spacing rule refuses a decal too close to an old one. Skin decals turn it off.
    public var spacesDecals = true
    /// One cosine for every world decal: each impact with an angle threshold sets it.
    public private(set) var angleCosine = Self.startingAngleCosine
    public private(set) var placedThisFrame = 0
    public private(set) var decals: [Decal] = []
    public private(set) var placedTotal = 0
    private var nextID = 1
    private var random = DecalRandom(state: 0x5DEC_A15E)

    public init() {}

    /// Places `look` on the surface at `position`, its box along `normal` and turned by a
    /// random angle around it. Nil when decals are off, the normal has no direction, the
    /// hit is beyond `maximumDistance` of `viewer`, or an old decal is too close by the
    /// `spacing` divisor; nil or 0 or less skips that rule. A projectile's decal is
    /// `square`. A `forced` one skips the distance, the spacing, and both count limits.
    /// An impact's `angle`, in degrees, sets the cosine every world decal shares.
    @discardableResult
    public mutating func place(
        _ look: DecalLook,
        at position: SIMD3<Float>,
        normal: SIMD3<Float>,
        square: Bool = false,
        angle: Float? = nil,
        viewer: SIMD3<Float>? = nil,
        spacing: Float? = Self.spacingDensity,
        forced: Bool = false
    ) -> Int? {
        guard
            enabled, simd_length_squared(normal) > 1e-8,
            forced || hasRoomThisFrame
        else { return nil }
        if
            !forced, let viewer, let maximumDistance,
            simd_distance(viewer, position) > maximumDistance
        {
            return nil
        }
        let up = simd_normalize(normal)
        let (tangent, bitangent) = Self.basis(around: up, angle: random.unit() * 2 * .pi)
        let width = Self.pick(look.width, random.unit())
        let height = square ? width : Self.pick(look.height, random.unit())
        if
            !forced, spacesDecals, let spacing, spacing > 0,
            isCrowded(at: position, size: max(width, height), divisor: spacing)
        {
            return nil
        }
        if let angle, angle.isFinite {
            angleCosine = Self.angleCosine(degrees: angle)
        }
        placedThisFrame += 1
        let cell = look.hasSubtextures ? random.cell() : nil
        let decal = Decal(
            id: nextID,
            look: look,
            center: position + up * Self.surfaceOffset,
            axisU: tangent * (width * 0.5),
            axisV: bitangent * (height * 0.5),
            uvRect: cell.map { SIMD4(Float($0.x) * 0.5, Float($0.y) * 0.5, 0.5, 0.5) }
                ?? SIMD4(0, 0, 1, 1),
            hitPoint: position,
            width: width
        )
        nextID += 1
        placedTotal += 1
        decals.append(decal)
        if !forced {
            trim()
        }
        return decal.id
    }

    private var hasRoomThisFrame: Bool {
        limit > 0 && (perFrameLimit <= 0 || placedThisFrame < perFrameLimit)
    }

    /// Starts a new frame's count for `perFrameLimit`.
    public mutating func beginFrame() {
        placedThisFrame = 0
    }

    /// Ages every decal by `seconds` and drops those past `lifetime`. True when one went.
    @discardableResult
    public mutating func advance(_ seconds: Float) -> Bool {
        guard lifetime > 0, seconds.isFinite, seconds > 0, !decals.isEmpty else { return false }
        let count = decals.count
        for index in decals.indices {
            decals[index].age += seconds
        }
        decals.removeAll { $0.age >= lifetime }
        return decals.count != count
    }

    /// Places `look` over decal `id` with the same shape, as an `IPCT` `ENAM` layer draws.
    /// It is not counted against the frame or spaced.
    @discardableResult
    public mutating func layer(_ look: DecalLook, over id: Int) -> Int? {
        guard let base = decals.last(where: { $0.id == id }) else { return nil }
        let decal = Decal(
            id: nextID, look: look, center: base.center, axisU: base.axisU, axisV: base.axisV,
            uvRect: base.uvRect, hitPoint: base.hitPoint, width: 0, age: base.age
        )
        nextID += 1
        decals.append(decal)
        trim()
        return decal.id
    }

    /// Drops one decal, as a per-actor cap does.
    public mutating func remove(id: Int) {
        decals.removeAll { $0.id == id }
    }

    /// The game's spacing rule: refused when the squared distance to an old hit point is at
    /// most (size + old width)² / divisor, newest first (docs/skyrim/rendering/decals.md).
    private func isCrowded(at position: SIMD3<Float>, size: Float, divisor: Float) -> Bool {
        decals.reversed().contains { old in
            let reach = size + old.width
            return simd_distance_squared(position, old.hitPoint) <= reach * reach / divisor
        }
    }

    /// The cosine of an `IPCT` angle threshold in degrees, at least 0.01.
    public static func angleCosine(degrees: Float) -> Float {
        max(cos(degrees * .pi / 180), smallestAngleCosine)
    }

    /// How much of a decal shows on a surface whose normal meets the axis at `cosine`:
    /// none at or below the threshold, rising to all of it facing the axis.
    public static func angleFade(cosine: Float, threshold: Float) -> Float {
        guard cosine > threshold, threshold < 1 else { return 0 }
        return max(0, (cosine - threshold) / (1 - threshold))
    }

    public mutating func removeAll() {
        decals.removeAll()
    }

    private mutating func trim() {
        let excess = decals.count - max(limit, 0)
        if excess > 0 {
            decals.removeFirst(excess)
        }
    }

    private static func pick(_ range: ClosedRange<Float>, _ unit: Float) -> Float {
        range.lowerBound + (range.upperBound - range.lowerBound) * unit
    }

    /// Two directions on the plane of `normal`, turned by `angle`, with
    /// `cross(tangent, bitangent) == normal`.
    public static func basis(
        around normal: SIMD3<Float>,
        angle: Float
    ) -> (SIMD3<Float>, SIMD3<Float>) {
        let helper: SIMD3<Float> = abs(normal.z) < 0.9 ? SIMD3(0, 0, 1) : SIMD3(1, 0, 0)
        let first = simd_normalize(simd_cross(helper, normal))
        let second = simd_cross(normal, first)
        let tangent = first * cos(angle) + second * sin(angle)
        return (tangent, simd_cross(normal, tangent))
    }
}

/// A small fixed-seed generator, so a run places the same decals every time.
nonisolated struct DecalRandom: Sendable {
    var state: UInt64

    /// SplitMix64.
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }

    /// A value in 0 ..< 1.
    mutating func unit() -> Float {
        Float(next() >> 40) / Float(1 << 24)
    }

    mutating func cell() -> SIMD2<Int> {
        let value = Int(next() >> 62)
        return SIMD2(value & 1, value >> 1)
    }
}
