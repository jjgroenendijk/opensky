// Rain and snow as the game draws them: for each `SPGD` record in the weather, a fixed
// grid of particles in layers that scrolls through a box ahead of the camera
// (docs/skyrim/sky/precipitation.md). The grid math lives in `PrecipitationGrid`.

public import Metal
import OpenSkyFormatsMesh
public import OpenSkyRenderCore
import OpenSkyRenderResources
import OpenSkyShaderTypes
import simd

nonisolated public struct PrecipitationRuntimeSnapshot: Equatable, Sendable {
    public let state: PrecipitationState
    public let roofOccluded: Bool
    /// Rain and snow particles drawn this frame, over every layer.
    public let rainLiveCount: Int
    public let snowLiveCount: Int
    /// One line per record drawn.
    public let records: [String]

    public init(
        state: PrecipitationState, roofOccluded: Bool, rainLiveCount: Int, snowLiveCount: Int,
        records: [String] = []
    ) {
        self.state = state
        self.roofOccluded = roofOccluded
        self.rainLiveCount = rainLiveCount
        self.snowLiveCount = snowLiveCount
        self.records = records
    }
}

/// True when something solid is above the point, so no rain falls there.
public typealias PrecipitationRoofCheck = (SIMD3<Float>) -> Bool

nonisolated struct PrecipitationUpdate {
    let cameraPosition: SIMD3<Float>
    let cameraForward: SIMD3<Float>
    let state: PrecipitationState
    /// The weather's records; empty draws the fallback records by `state`.
    let draws: [PrecipitationDraw]
    /// The record that aims the roof occlusion view; nil takes the first one drawn.
    var leading: PrecipitationParticles?
    let wind: WindState
    let deltaTime: Float
    let exterior: Bool
    let enabled: Bool
    /// Nil when nothing hides rain under a roof, or when the occlusion map does it per drop.
    let roofAbove: PrecipitationRoofCheck?
}

/// One record's box: its grid, its texture, and its share of the instance buffers.
nonisolated final class PrecipitationField {
    static let capacity = PrecipitationGrid.particlesPerSide
        * PrecipitationGrid.particlesPerSide * PrecipitationGrid.particlesPerSide
        * PrecipitationGrid.layerCount

    var grid: PrecipitationGrid
    var texture: any MTLTexture
    /// True once the record's own texture replaced the generated one.
    var hasRecordTexture = false
    let pool: Int
    private(set) var instances: [ParticleGPUInstance] = []

    init(grid: PrecipitationGrid, texture: any MTLTexture, pool: Int) {
        self.grid = grid
        self.texture = texture
        self.pool = pool
    }

    var particles: PrecipitationParticles {
        grid.particles
    }

    var drawsStreaks: Bool {
        particles.kind == .rain
    }

    func build(draw: PrecipitationDraw, centre: SIMD3<Float>, velocity: SIMD3<Float>) {
        let points = grid.drawnPoints(centre: centre, density: draw.density)
        let cells = particles.look?.cellRects ?? [SIMD4(0, 0, 1, 1)]
        let shade = 1 / Float(1.2)
        let size = particles.size
        let back = velocity * PrecipitationGrid.streakSeconds
        let speed = simd_length(velocity)
        let along = speed > 1e-4 ? velocity / speed : SIMD3<Float>(0, 0, -1)
        instances = points.map { point in
            let cell = cells.indices.contains(point.cell) ? cells[point.cell] : cells[0]
            let color = SIMD4(shade, shade, shade, point.alpha)
            guard drawsStreaks else {
                return ParticleGPUInstance(
                    positionSize: SIMD4(point.position, (size.x + size.y) * 0.5),
                    color: color, uvRect: cell,
                    rotation: SIMD4(cos(point.turn), sin(point.turn), 0, 0)
                )
            }
            // A cell streak: the ribbon shader reads the cell origin and height from
            // uvRect, its width from rotation.w, and one band width from positionSize.w.
            // The colour is grey, so red holds where the drop's own point lies on the streak.
            let tail = point.position - back - along * size.y
            let head = point.position + along * size.y
            let anchor = 1 - size.y / max(simd_length(back) + 2 * size.y, 1e-4)
            return ParticleGPUInstance(
                positionSize: SIMD4(tail, size.x * 2),
                color: SIMD4(anchor, shade, shade, point.alpha),
                uvRect: SIMD4(cell.x, cell.y, 3, cell.w),
                rotation: SIMD4(head, cell.z)
            )
        }
    }
}

nonisolated public final class PrecipitationVolume {
    /// Boxes drawn at once: rain and snow through a weather change, and a script's.
    static let poolSize = 4

    private let instanceBuffers: [any MTLBuffer]
    private let effectBuffer: any MTLBuffer
    private let generatedRain: any MTLTexture
    private let generatedSnow: any MTLTexture
    private(set) var fields: [PrecipitationField] = []
    public private(set) var snapshot = PrecipitationRuntimeSnapshot(
        state: .none, roofOccluded: false, rainLiveCount: 0, snowLiveCount: 0
    )
    /// The roof occlusion view of the leading record; nil while nothing falls.
    private(set) var occlusionView: PrecipitationOcclusionView?
    /// The weather's records this frame; set from the frame input.
    public var draws: [PrecipitationDraw] = []

    public var residencyAllocations: [any MTLAllocation] {
        instanceBuffers + [effectBuffer, generatedRain, generatedSnow]
    }

    var drawItems: [PrecipitationField] {
        fields.filter { !$0.instances.isEmpty }
    }

    public init(device: any MTLDevice) throws {
        generatedRain = try Self.makeRainTexture(device: device)
        generatedSnow = try Self.makeSnowTexture(device: device)
        let length = PrecipitationField.capacity * GPUFactory.maxFramesInFlight
            * MemoryLayout<ParticleGPUInstance>.stride
        instanceBuffers = try (0 ..< Self.poolSize).map { index in
            guard let buffer = device.makeBuffer(length: length, options: .storageModeShared)
            else { throw RendererError.bufferAllocationFailed }
            buffer.label = "Precipitation instances \(index)"
            return buffer
        }
        guard
            let effect = device.makeBuffer(
                length: ParticlePlayback.effectStride * GPUFactory.maxFramesInFlight,
                options: .storageModeShared
            )
        else { throw RendererError.bufferAllocationFailed }
        effect.label = "Precipitation effect"
        effectBuffer = effect
    }

    func update(_ update: PrecipitationUpdate) {
        guard update.exterior, update.enabled else {
            clear(state: .none)
            return
        }
        let wanted = PrecipitationDraw.merged(
            update.draws.isEmpty ? PrecipitationDraw.fallback(for: update.state) : update.draws
        )
        let roofed = !wanted.isEmpty && update.roofAbove?(update.cameraPosition) == true
        guard !roofed else {
            clear(state: update.state, roofOccluded: true)
            return
        }
        fields = place(wanted.prefix(Self.poolSize))
        var counts = (rain: 0, snow: 0)
        for (field, draw) in zip(fields, wanted) {
            let velocity = PrecipitationGrid.velocity(
                fallSpeed: field.particles.fallSpeed, wind: update.wind
            )
            field.grid.advance(deltaTime: update.deltaTime, velocity: velocity)
            let centre = field.grid.centre(
                eye: update.cameraPosition, forward: update.cameraForward
            )
            field.build(draw: draw, centre: centre, velocity: velocity)
            if field.particles.kind == .rain {
                counts.rain += field.instances.count
            } else {
                counts.snow += field.instances.count
            }
        }
        let leading = (update.leading ?? wanted.first?.particles).map {
            PrecipitationOcclusionView(
                camera: update.cameraPosition, forward: update.cameraForward,
                velocity: PrecipitationGrid.velocity(fallSpeed: $0.fallSpeed, wind: update.wind),
                side: $0.boxSize
            )
        }
        occlusionView = drawItems.isEmpty ? nil : leading
        snapshot = PrecipitationRuntimeSnapshot(
            state: update.state, roofOccluded: false, rainLiveCount: counts.rain,
            snowLiveCount: counts.snow, records: wanted.map(\.readoutLine)
        )
    }

    /// Keeps the box of a record still drawn, so its scroll goes on, and gives a new
    /// record a free pool slot.
    private func place(_ wanted: ArraySlice<PrecipitationDraw>) -> [PrecipitationField] {
        var kept = fields.filter { field in wanted.contains { $0.particles == field.particles } }
        var free = Array(0 ..< Self.poolSize)
            .filter { index in !kept.contains { $0.pool == index } }
        return wanted.map { draw in
            if let field = kept.first(where: { $0.particles == draw.particles }) {
                return field
            }
            let field = PrecipitationField(
                grid: PrecipitationGrid(
                    particles: draw.particles, seed: Self.seed(draw.particles.source)
                ),
                texture: draw.particles.kind == .rain ? generatedRain : generatedSnow,
                pool: free.removeFirst()
            )
            kept.append(field)
            return field
        }
    }

    /// FNV-1a of the record name, so a record's grid is the same every run.
    static func seed(_ source: String) -> UInt64 {
        source.utf8.reduce(0xCBF2_9CE4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }
    }

    /// Writes the field's instances into the slot's range of its pool buffer.
    func prepareBuffer(_ field: PrecipitationField, slot: Int) -> (address: UInt64, count: Int) {
        let buffer = instanceBuffers[field.pool]
        let offset = slot * PrecipitationField.capacity * MemoryLayout<ParticleGPUInstance>.stride
        let instances = field.instances.prefix(PrecipitationField.capacity)
        Array(instances).withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            unsafe buffer.contents().advanced(by: offset)
                .copyMemory(from: base, byteCount: bytes.count)
        }
        return (buffer.gpuAddress + UInt64(offset), instances.count)
    }

    /// The effect uniforms every box shares: unlit, the particle colour only, and hidden
    /// under a roof by the occlusion map.
    func prepareEffect(slot: Int) -> UInt64 {
        let effect = RenderEffectMaterial.precipitation
        var uniforms = ParticleEffectUniforms(
            flags: effect.flags, pointLightCount: 0, baseColorScale: effect.baseColorScale,
            softDepth: effect.softDepth, baseColor: effect.baseColor, falloff: effect.falloff,
            lighting: SIMD4(0, 0, 0, 0), emittance: SIMD4(0, 0, 0, 0)
        )
        let offset = slot * ParticlePlayback.effectStride
        unsafe effectBuffer.contents().advanced(by: offset)
            .copyMemory(from: &uniforms, byteCount: MemoryLayout<ParticleEffectUniforms>.size)
        return effectBuffer.gpuAddress + UInt64(offset)
    }

    private func clear(state: PrecipitationState, roofOccluded: Bool = false) {
        occlusionView = nil
        for field in fields {
            field.build(
                draw: PrecipitationDraw(particles: field.particles, density: 0),
                centre: .zero,
                velocity: .zero
            )
        }
        snapshot = PrecipitationRuntimeSnapshot(
            state: roofOccluded ? state : .none, roofOccluded: roofOccluded,
            rainLiveCount: 0, snowLiveCount: 0
        )
    }
}

nonisolated extension PrecipitationVolume {
    fileprivate static func makeRainTexture(device: any MTLDevice) throws -> any MTLTexture {
        let width = 8
        let height = 32
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0 ..< height {
            for x in 2 ... 5 {
                let edge: Float = x == 2 || x == 5 ? 0.35 : 1
                let taper = sin(Float(y + 1) / Float(height + 1) * .pi)
                let offset = (y * width + x) * 4
                pixels[offset] = 210
                pixels[offset + 1] = 228
                pixels[offset + 2] = 255
                pixels[offset + 3] = UInt8(255 * edge * taper)
            }
        }
        return try makeTexture(
            device: device, size: (width, height), pixels: pixels, label: "Rain streak"
        )
    }

    /// A soft round spot, standing in for the game's soft smoke texture.
    fileprivate static func makeSnowTexture(device: any MTLDevice) throws -> any MTLTexture {
        let size = 16
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        let center = Float(size - 1) * 0.5
        for y in 0 ..< size {
            for x in 0 ..< size {
                let distance = simd_length(SIMD2(Float(x) - center, Float(y) - center)) / center
                let offset = (y * size + x) * 4
                pixels[offset] = 255
                pixels[offset + 1] = 255
                pixels[offset + 2] = 255
                pixels[offset + 3] = UInt8(255 * simd_clamp(1 - distance, 0, 1))
            }
        }
        return try makeTexture(
            device: device, size: (size, size), pixels: pixels, label: "Snow flake"
        )
    }

    fileprivate static func makeTexture(
        device: any MTLDevice, size: (width: Int, height: Int), pixels: [UInt8], label: String
    ) throws -> any MTLTexture {
        let (width, height) = size
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false
        )
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            throw RendererError.textureAllocationFailed
        }
        texture.label = label
        pixels.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            unsafe texture.replace(
                region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0,
                withBytes: base, bytesPerRow: width * 4
            )
        }
        return texture
    }
}
