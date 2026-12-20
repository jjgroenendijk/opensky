// The membrane half of an `EFSH` effect shader, reduced to what the additive
// overlay draws: a fill color, an edge color, and their alpha envelopes.
// See docs/skyrim/formats/effect-shaders.md and docs/opensky/rendering/visual-effects.md.

import Foundation
public import OpenSkyFormatsESM
import simd

/// One alpha curve: ramp up, hold, ramp down to a persistent level, plus a pulse.
nonisolated public struct MembraneAlphaEnvelope: Equatable, Sendable {
    public var fadeIn: Float = 0
    public var full: Float = 0
    public var fadeOut: Float = 0
    public var fullRatio: Float = 1
    public var persistentRatio: Float = 0
    public var pulseAmplitude: Float = 0
    public var pulseFrequency: Float = 0

    /// Seconds until the curve settles at its persistent level.
    public var settleTime: Float {
        fadeIn + full + fadeOut
    }

    /// Alpha in 0...1 at `time` seconds since the membrane started.
    public func alpha(at time: Float) -> Float {
        let time = max(0, time.isFinite ? time : 0)
        let base: Float = if time < fadeIn {
            fullRatio * time / fadeIn
        } else if time < fadeIn + full {
            fullRatio
        } else if time < settleTime, fadeOut > 0 {
            fullRatio + (persistentRatio - fullRatio) * (time - fadeIn - full) / fadeOut
        } else {
            persistentRatio
        }
        let pulse = pulseAmplitude * sin(2 * Float.pi * pulseFrequency * time)
        return min(max(base + pulse, 0), 1)
    }
}

/// A fill colour key: the colour, its scale, and the effect age it applies at.
nonisolated public struct MembraneColorKey: Equatable, Sendable {
    public var color: SIMD3<Float>
    public var scale: Float
    public var time: Float

    public init(color: SIMD3<Float>, scale: Float = 1, time: Float = 0) {
        self.color = color
        self.scale = scale
        self.time = time
    }
}

/// The holes alpha-test reference over the effect's age, 0 to 255.
nonisolated public struct MembraneHoles: Equatable, Sendable {
    public var startTime: Float = 0
    public var endTime: Float = 0
    public var startValue: Float = 0
    public var endValue: Float = 0

    public init() {}

    /// A straight blend from the start value to the end value, clamped; with equal times
    /// the start value (docs/skyrim/formats/effect-shaders.md).
    public func reference(at time: Float) -> Float {
        guard endTime > startTime else { return clamp(startValue) }
        let share = min(max((time - startTime) / (endTime - startTime), 0), 1)
        return clamp(startValue + (endValue - startValue) * share)
    }

    private func clamp(_ value: Float) -> Float {
        min(max(value.isFinite ? value : 0, 0), 255)
    }
}

nonisolated public struct MembraneLook: Equatable, Sendable {
    /// Linear RGB of the first fill colour key.
    public var fillColor: SIMD3<Float>
    /// Keys 1 to 3; empty keeps `fillColor`.
    public var fillKeys: [MembraneColorKey] = []
    public var edgeColor: SIMD3<Float>
    public var edgeFalloff: Float
    public var fill: MembraneAlphaEnvelope
    public var edge: MembraneAlphaEnvelope
    /// `ICON`, relative to `textures\`.
    public var fillTexture: String?
    /// `NAM8`, relative to `textures\`.
    public var paletteTexture: String?
    /// Flag 0x2: the palette gives the colour.
    public var paletteColor = false
    /// Flag 0x4: the palette gives the alpha.
    public var paletteAlpha = false
    /// Fill UV scroll per second.
    public var fillScroll: SIMD2<Float> = .zero
    /// The mesh UV is multiplied by this before the scroll is added.
    public var fillScale: SIMD2<Float> = .one
    public var holes = MembraneHoles()
    /// `NAM7`, relative to `textures\`: where its green is below the holes reference, the
    /// target itself is cut away.
    public var holesTexture: String?
    /// Flag 0x20: only skin and face geometry gets the membrane.
    public var skinOnly = false
    /// Flag 0x01000000: on a weapon, only its first blood or decal shape gets the membrane.
    public var bloodGeometry = false

    /// Nil when the shader sets the no-membrane flag (0x01) or names no fill color.
    public init?(shader: EffectShader) {
        let flags = shader.flags ?? 0
        if flags & 0x01 != 0 {
            return nil
        }
        guard let fill = Self.color(shader, .fillColorKey1) else { return nil }
        fillColor = fill
        let inverse = flags & 0x10 != 0
        edgeColor = Self.color(shader, .edgeColor, inverse: inverse) ?? .zero
        edgeFalloff = Self.float(shader, .edgeFalloff) ?? 1
        self.fill = Self.envelope(shader, fill: true)
        edge = Self.envelope(shader, fill: false)
        fillKeys = Self.fillKeys(shader)
        fillTexture = shader.fillTexture.flatMap { $0.isEmpty ? nil : $0 }
        paletteTexture = shader.membranePaletteTexture.flatMap { $0.isEmpty ? nil : $0 }
        paletteColor = flags & 0x02 != 0
        paletteAlpha = flags & 0x04 != 0
        skinOnly = flags & 0x20 != 0
        bloodGeometry = flags & EffectShader.bloodGeometryFlag != 0
        fillScroll = SIMD2(
            Self.signed(shader, .fillAnimationSpeedU) ?? 0,
            Self.signed(shader, .fillAnimationSpeedV) ?? 0
        )
        fillScale = SIMD2(
            Self.signed(shader, .fillTextureScaleU) ?? 1,
            Self.signed(shader, .fillTextureScaleV) ?? 1
        )
        holesTexture = shader.holesTexture.flatMap { $0.isEmpty ? nil : $0 }
        holes.startTime = Self.float(shader, .holesStartTime) ?? 0
        holes.endTime = Self.float(shader, .holesEndTime) ?? 0
        holes.startValue = Self.float(shader, .holesStartValue) ?? 0
        holes.endValue = Self.float(shader, .holesEndValue) ?? 0
    }

    init(
        fillColor: SIMD3<Float>,
        edgeColor: SIMD3<Float> = .zero,
        edgeFalloff: Float = 1,
        fill: MembraneAlphaEnvelope = MembraneAlphaEnvelope(),
        edge: MembraneAlphaEnvelope = MembraneAlphaEnvelope()
    ) {
        self.fillColor = fillColor
        self.edgeColor = edgeColor
        self.edgeFalloff = edgeFalloff
        self.fill = fill
        self.edge = edge
    }

    /// Seconds a hit-shader membrane plays: until both curves settle, at least half a second.
    public var hitDuration: Float {
        max(fill.settleTime, edge.settleTime, 0.5)
    }

    /// The fill colour and its scale at `time`: the age is clamped to the key 1 to key 3
    /// times, and both blend straight between the two keys around it.
    public func fillKey(at time: Float) -> MembraneColorKey {
        guard let first = fillKeys.first, let last = fillKeys.last else {
            return MembraneColorKey(color: fillColor)
        }
        let age = min(max(time, first.time), max(last.time, first.time))
        var previous = first
        for key in fillKeys.dropFirst() {
            if age <= key.time {
                let span = key.time - previous.time
                let share = span > 0 ? (age - previous.time) / span : 1
                return MembraneColorKey(
                    color: previous.color + (key.color - previous.color) * share,
                    scale: previous.scale + (key.scale - previous.scale) * share,
                    time: age
                )
            }
            previous = key
        }
        return previous
    }

    /// The overlay one frame draws, `time` seconds after the membrane started.
    public func draw(on target: MembraneTarget, at time: Float) -> MembraneDraw {
        let key = fillKey(at: time)
        var draw = MembraneDraw(
            target: target,
            fill: key.color,
            edge: edgeColor,
            edgeFalloff: edgeFalloff
        )
        draw.colorScale = key.scale
        // The palette row is the red of the fill colour as the record stores it.
        draw.paletteRow = pow(max(key.color.x, 0), 1 / 2.2)
        draw.fillAlpha = fill.alpha(at: time)
        draw.edgeAlpha = edge.alpha(at: time)
        draw.fillTexture = fillTexture
        draw.paletteTexture = paletteTexture
        draw.paletteColor = paletteColor
        draw.paletteAlpha = paletteAlpha
        draw.uvScale = fillScale
        let offset = fillScroll * time
        draw.uvOffset = offset - offset.rounded(.down)
        draw.alphaReference = holes.reference(at: time) / 255
        draw.holesTexture = holesTexture
        draw.skinOnly = skinOnly
        draw.bloodGeometry = bloodGeometry
        return draw
    }

    private static func fillKeys(_ shader: EffectShader) -> [MembraneColorKey] {
        let members: [[EffectShaderMember]] = [
            [.fillColorKey1, .fillColorKey1Scale, .fillColorKey1Time],
            [.fillColorKey2, .fillColorKey2Scale, .fillColorKey2Time],
            [.fillColorKey3, .fillColorKey3Scale, .fillColorKey3Time]
        ]
        var keys: [MembraneColorKey] = []
        for key in members {
            guard let value = Self.color(shader, key[0]) else { break }
            keys.append(MembraneColorKey(
                color: value,
                scale: float(shader, key[1]) ?? 1,
                time: max(float(shader, key[2]) ?? 0, keys.last?.time ?? 0)
            ))
        }
        return keys
    }

    private static func envelope(_ shader: EffectShader, fill: Bool) -> MembraneAlphaEnvelope {
        var envelope = MembraneAlphaEnvelope()
        envelope.fadeIn = float(shader, fill ? .fillAlphaFadeInTime : .edgeAlphaFadeInTime) ?? 0
        envelope.full = float(shader, fill ? .fillFullAlphaTime : .edgeFullAlphaTime) ?? 0
        envelope.fadeOut = float(shader, fill ? .fillAlphaFadeOutTime : .edgeAlphaFadeOutTime) ?? 0
        envelope.fullRatio = float(shader, fill ? .fillFullAlphaRatio : .edgeFullAlphaRatio) ?? 1
        envelope.persistentRatio = float(
            shader, fill ? .fillPersistentAlphaRatio : .edgePersistentAlphaRatio
        ) ?? 0
        envelope.pulseAmplitude = float(
            shader, fill ? .fillAlphaPulseAmplitude : .edgeAlphaPulseAmplitude
        ) ?? 0
        envelope.pulseFrequency = float(
            shader, fill ? .fillAlphaPulseFrequency : .edgeAlphaPulseFrequency
        ) ?? 0
        return envelope
    }

    /// A finite, non-negative member, so a corrupt float cannot poison the curve.
    private static func float(_ shader: EffectShader, _ member: EffectShaderMember) -> Float? {
        signed(shader, member).map { max($0, 0) }
    }

    private static func signed(_ shader: EffectShader, _ member: EffectShaderMember) -> Float? {
        guard case let .float(value) = shader.value(member), value.isFinite else { return nil }
        return value
    }

    /// The record stores sRGB bytes; the overlay blends in linear space. With the edge
    /// inverse flag the colour is (c − 255) / 255, which darkens.
    private static func color(
        _ shader: EffectShader,
        _ member: EffectShaderMember,
        inverse: Bool = false
    ) -> SIMD3<Float>? {
        guard case let .color(bytes) = shader.value(member) else { return nil }
        let raw = SIMD3<Float>(Float(bytes.x), Float(bytes.y), Float(bytes.z))
        if inverse {
            return (raw - 255) / 255
        }
        let srgb = raw / 255
        return SIMD3(pow(srgb.x, 2.2), pow(srgb.y, 2.2), pow(srgb.z, 2.2))
    }
}
