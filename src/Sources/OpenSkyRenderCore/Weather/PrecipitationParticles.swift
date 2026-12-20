// What an `SPGD` record asks of the rain or snow box, and how much of it a weather
// change shows. Pure. See docs/skyrim/sky/precipitation.md and
// docs/skyrim/formats/environment-shading.md#precipitation-mapping.

import Foundation
public import OpenSkyFormatsESM
import simd

/// One `SPGD` record as the precipitation box reads it.
nonisolated public struct PrecipitationParticles: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case rain
        case snow
    }

    /// The box size of a record that leaves it out.
    public static let defaultBoxSize: Float = 4096

    /// The values of vanilla `RainParticles` and `SnowParticlesMed`, for a frame that has
    /// rain or snow but no record, such as an offscreen test.
    public static let fallbackRain = PrecipitationParticles(
        source: "fallback rain", kind: .rain, fallSpeed: 675, size: SIMD2(0.35, 2),
        boxSize: 1300, density: 1
    )
    public static let fallbackSnow = PrecipitationParticles(
        source: "fallback snow", kind: .snow, fallSpeed: 100, size: SIMD2(1, 1),
        boxSize: 740, density: 3, spin: (speed: 100, range: 360), centreOffset: SIMD2(50, 185)
    )

    /// The record's editor ID, else its FormID.
    public let source: String
    public let kind: Kind
    /// Units per second, downwards.
    public let fallSpeed: Float
    /// Degrees per second.
    public let spinSpeed: Float
    /// Half the quad's width and height; a rain streak's half width is `size.x`.
    public let size: SIMD2<Float>
    /// The smallest and largest distance a particle sits from its grid point.
    public let centreOffset: SIMD2<Float>
    /// Degrees; each particle starts at a random turn below it.
    public let spinRange: Float
    public let boxSize: Float
    /// Layers of the grid; a fraction fades the last layer.
    public let density: Float
    /// The `ICON` texture and its cells; nil draws the generated particle.
    public let look: PrecipitationLook?

    public init(
        source: String, kind: Kind, fallSpeed: Float, size: SIMD2<Float>, boxSize: Float,
        density: Float, spin: (speed: Float, range: Float) = (0, 0),
        centreOffset: SIMD2<Float> = .zero, look: PrecipitationLook? = nil
    ) {
        self.source = source
        self.kind = kind
        self.fallSpeed = Self.finite(fallSpeed)
        spinSpeed = Self.finite(spin.speed)
        spinRange = Self.finite(spin.range)
        self.size = SIMD2(Self.finite(size.x), Self.finite(size.y))
        self.centreOffset = SIMD2(Self.finite(centreOffset.x), Self.finite(centreOffset.y))
        self.boxSize = boxSize.isFinite && boxSize > 0 ? boxSize : Self.defaultBoxSize
        self.density = density.isFinite && density > 0 ? density : 1
        self.look = look
    }

    /// Nil for a missing record, one without `DATA`, or a type other than rain or snow.
    public init?(record: ShaderParticleGeometry?) {
        guard let record, let data = record.properties else { return nil }
        let kind: Kind
        switch data.type {
        case 0: kind = .rain
        case 1: kind = .snow
        default: return nil
        }
        self.init(
            source: record.editorID ?? "\(record.formID)",
            kind: kind,
            fallSpeed: data.gravityVelocity,
            size: data.particleSize,
            boxSize: data.boxSize.map { Float($0) } ?? Self.defaultBoxSize,
            density: data.particleDensity ?? 1,
            spin: (data.rotationVelocity, data.initialRotationRange),
            centreOffset: SIMD2(data.centerOffsetMinimum, data.centerOffsetMaximum),
            look: PrecipitationLook(texturePath: record.texturePath, grid: data.subtextureCount)
        )
    }

    private static func finite(_ value: Float) -> Float {
        value.isFinite ? value : 0
    }
}

/// One record the box draws this frame, with the density the weather change leaves it.
nonisolated public struct PrecipitationDraw: Equatable, Sendable {
    public let particles: PrecipitationParticles
    public let density: Float

    public init(particles: PrecipitationParticles, density: Float) {
        self.particles = particles
        self.density = density.isFinite ? max(density, 0) : 0
    }

    /// The records of a weather change at `progress`. The new weather's density starts
    /// once the progress passes its fade-in begin; the old one's is gone by its fade-out
    /// end. A settled weather draws its record whole.
    public static func crossFade(
        from old: (particles: PrecipitationParticles, endFadeOut: Float)?,
        to new: (particles: PrecipitationParticles, beginFadeIn: Float)?,
        progress: Float
    ) -> [PrecipitationDraw] {
        let time = progress.isFinite ? simd_clamp(progress, 0, 1) : 1
        var draws: [PrecipitationDraw] = []
        if let new {
            let begin = simd_clamp(new.beginFadeIn, 0, 1)
            let share = time >= 1 ? 1 : time > begin ? (time - begin) / (1 - begin) : 0
            draws.append(PrecipitationDraw(
                particles: new.particles, density: share * new.particles.density
            ))
        }
        if let old, time < 1 {
            let share = max(0, 1 - time / (max(old.endFadeOut, 0) + 0.001))
            draws.append(PrecipitationDraw(
                particles: old.particles, density: share * old.particles.density
            ))
        }
        return merged(draws)
    }

    /// One draw per record: a record in two draws keeps the larger density.
    public static func merged(_ draws: [PrecipitationDraw]) -> [PrecipitationDraw] {
        var result: [PrecipitationDraw] = []
        for draw in draws where draw.density > 0 {
            if let index = result.firstIndex(where: { $0.particles == draw.particles }) {
                if draw.density > result[index].density {
                    result[index] = draw
                }
            } else {
                result.append(draw)
            }
        }
        return result
    }

    /// Draws for a frame with rain and snow but no record: the fallback records, scaled
    /// by the intensities.
    public static func fallback(for state: PrecipitationState) -> [PrecipitationDraw] {
        merged([
            PrecipitationDraw(
                particles: .fallbackRain,
                density: state.rainIntensity * PrecipitationParticles.fallbackRain.density
            ),
            PrecipitationDraw(
                particles: .fallbackSnow,
                density: state.snowIntensity * PrecipitationParticles.fallbackSnow.density
            )
        ])
    }

    /// One readout line: the record, its kind, and the density drawn.
    public var readoutLine: String {
        let kind = particles.kind == .rain ? "rain" : "snow"
        let texture = particles.look?.texturePath ?? "generated"
        let densityText = unsafe String(format: "%.2f", density)
        return "\(particles.source): \(kind), density \(densityText), box "
            + "\(Int(particles.boxSize)), texture \(texture)"
    }
}

/// The texture an `SPGD` record names (`ICON`) and its grid of particle cells (`DATA`
/// subtexture count). Each particle draws one cell, picked at random.
nonisolated public struct PrecipitationLook: Equatable, Sendable {
    /// A grid larger than this per side is treated as one cell.
    public static let maximumCells: UInt32 = 16

    public let texturePath: String
    public let columns: Int
    public let rows: Int

    /// Nil without a texture.
    public init?(texturePath: String?, grid: SIMD2<UInt32>) {
        guard let texturePath, !texturePath.isEmpty else { return nil }
        self.texturePath = texturePath
        func cells(_ count: UInt32) -> Int {
            count > 0 && count <= Self.maximumCells ? Int(count) : 1
        }
        columns = cells(grid.x)
        rows = cells(grid.y)
    }

    /// `ICON` names a file below `Data\Textures\`; this is the path below `Data\`.
    public var dataPath: String {
        let lowered = texturePath.lowercased()
        return lowered.hasPrefix("textures\\") || lowered.hasPrefix("textures/")
            ? texturePath : "Textures\\" + texturePath
    }

    /// Each cell as `(u, v, width, height)`, row by row.
    public var cellRects: [SIMD4<Float>] {
        let width = 1 / Float(columns)
        let height = 1 / Float(rows)
        return (0 ..< rows).flatMap { row in
            (0 ..< columns).map { column in
                SIMD4(Float(column) * width, Float(row) * height, width, height)
            }
        }
    }
}
