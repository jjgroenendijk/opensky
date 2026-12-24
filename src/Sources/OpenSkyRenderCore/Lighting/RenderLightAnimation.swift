// Flicker and pulse of placed lights (docs/skyrim/formats/light-animation.md).

public import OpenSkyFormatsESM
public import simd

nonisolated public struct RenderLightAnimation: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// Random steps of three phases.
        case flicker
        /// One phase that grows evenly.
        case pulse
    }

    /// The angles the light's brightness and place come from, in radians. The pulse uses `x`.
    public typealias Phases = SIMD3<Float>

    public let kind: Kind
    /// The placed reference, which keeps its own phases.
    public let reference: UInt32
    /// How fast the phases grow, 0 to 1. At 0 the light stands still.
    public let speed: Float
    public let intensityAmplitude: Float
    /// In game units, before the reference's scale.
    public let movementAmplitude: Float
    /// The light node's transform; its turn and scale turn and stretch the movement.
    public var placement = matrix_identity_float4x4

    public init(
        kind: Kind,
        reference: UInt32,
        speed: Float,
        intensityAmplitude: Float,
        movementAmplitude: Float
    ) {
        self.kind = kind
        self.reference = reference
        self.speed = speed.isFinite ? simd_clamp(speed, 0, 1) : 0
        self.intensityAmplitude = intensityAmplitude.isFinite ? intensityAmplitude : 0
        self.movementAmplitude = movementAmplitude.isFinite ? movementAmplitude : 0
    }

    /// Nil for a steady light. Flicker wins over pulse, both pulse flags give the same pulse,
    /// and the slow flicker flag does nothing.
    public init?(light: LightRecord, reference: UInt32) {
        let kind: Kind
        if light.flags.contains(.flicker) {
            kind = .flicker
        } else if !light.flags.isDisjoint(with: [.pulse, .pulseSlow]) {
            kind = .pulse
        } else {
            return nil
        }
        self.init(
            kind: kind, reference: reference, speed: light.flicker.period,
            intensityAmplitude: light.flicker.intensityAmplitude,
            movementAmplitude: light.flicker.movementAmplitude
        )
    }

    /// The phases of a light that was just created.
    public static func startPhases(radius: Float) -> Phases {
        Phases(0, 0, 16 / max(radius * radius, 1))
    }

    /// The phases after `seconds`. `draws` holds a new random number from 0 to 1 per phase.
    public func advanced(_ phases: Phases, by seconds: Float, draws: SIMD3<Float>) -> Phases {
        let steps: SIMD3<Float> = switch kind {
        case .flicker: Self.lowestSteps + (Self.highestSteps - Self.lowestSteps) * draws
        case .pulse: SIMD3(1, 0, 0)
        }
        let grown = phases + steps * (max(seconds, 0) * speed)
        let turn = 2 * Float.pi
        return grown.replacing(with: grown - turn, where: grown .> turn)
    }

    /// The factor on the light's colour, with no limits, and the offset from its place.
    public func sample(_ phases: Phases) -> (intensity: Float, offset: SIMD3<Float>) {
        let half = intensityAmplitude / 2
        let shape = kind == .flicker ? Self.flicker(phases) : Self.pulse(phases)
        let moved = placement * SIMD4(shape.move * movementAmplitude, 0)
        return (1 - half + half * shape.wave, SIMD3(moved.x, moved.y, moved.z))
    }

    private static let lowestSteps = SIMD3<Float>(1.1, 1.2, 1.3)
    private static let highestSteps = SIMD3<Float>(13.1, 13.2, 19.3)

    private static func flicker(_ phases: Phases) -> (wave: Float, move: SIMD3<Float>) {
        let slow = (sin(1.3 * phases.y + 0.65) + 1) * (sin(1.1 * phases.x + 1.87) + 1) / 12
        let wave = simd_clamp(slow + 0.2 * sin(3 * phases.z + 0.9), -1, 1)
        let sines = SIMD3(sin(phases.x + 1.7), sin(phases.y + 0.5), sin(phases.z + 0.3))
        return (wave, sines * (0.5 * sines.x * sines.y))
    }

    private static func pulse(_ phases: Phases) -> (wave: Float, move: SIMD3<Float>) {
        let (sine, cosine) = (sin(phases.x), cos(phases.x))
        return (cosine, SIMD3(cosine, sine, sine * cosine))
    }
}
