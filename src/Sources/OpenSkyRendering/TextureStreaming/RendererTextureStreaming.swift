// The frame half of texture streaming. At the start of each frame it maps tiles for
// new and raised textures, copies their levels in, and unmaps levels it lowered a few
// frames ago. Draws bind a view that starts at the resident level, so the sampler never
// reads an unmapped level. See docs/opensky/rendering/texture-streaming.md.

public import Metal
import OpenSkyAssetCache
public import OpenSkyRenderResources

/// What the Texture Streaming readout shows.
nonisolated public struct TextureStreamingStats: Equatable, Sendable {
    public var streamedTextures = 0
    /// Heap memory the pool holds.
    public var reservedBytes = 0
    /// Heap memory mapped to texture levels.
    public var usedBytes = 0
    var budgetBytes = 0
    var pendingReads = 0
    /// Levels copied in and levels dropped since launch.
    var levelsLoaded = 0
    var levelsDropped = 0

    public init() {}
}

/// One streamed texture. Levels `residentLevel` and smaller are mapped.
final class StreamedTextureEntry {
    weak var texture: any MTLTexture?
    let source: TextureStreamSource
    let layout: SparseTextureLayout
    var residentLevel: Int
    /// Mapped tiles by level; the tail sits under `layout.firstLevelInTail`.
    var tiles: [Int: [SparseTile]] = [:]
    /// A view keeps its parent texture alive, so an unbound view is dropped
    /// (`releaseUnboundViews`); else the texture, and its tiles, would never die.
    var view: any MTLTexture?
    var lastBoundFrame = 0
    /// The first level of a read in flight.
    var requestedLevel: Int?
    /// Set while lowered levels wait for frames in flight before they unmap.
    var unmapAfterFrame: UInt64?
    var unmapLevels: Range<Int> = 0 ..< 0

    init(texture: any MTLTexture, source: TextureStreamSource, layout: SparseTextureLayout) {
        self.texture = texture
        self.source = source
        self.layout = layout
        residentLevel = layout.mipCount
    }

    /// The texture a draw binds: a view of the resident levels.
    func binding(for texture: any MTLTexture, frame: Int) -> any MTLTexture {
        lastBoundFrame = frame
        if let view {
            return view
        }
        guard residentLevel < layout.mipCount else { return texture }
        view = texture.makeTextureView(
            pixelFormat: texture.pixelFormat, textureType: .type2D,
            levels: residentLevel ..< layout.mipCount, slices: 0 ..< 1
        )
        return view ?? texture
    }
}

/// A copy of staged levels into a texture, encoded before the frame's passes.
struct StreamedTextureUpload {
    let texture: any MTLTexture
    let levels: TextureLevelBytes
    let copyLevels: Range<Int>
}

public struct TextureStreamingState {
    public let mailbox = TextureStreamMailbox()
    /// Reads levels again; without one, textures keep the levels they started with.
    public var reader: (any TextureLevelReading)?
    let pool: SparseTilePool
    var entries: [ObjectIdentifier: StreamedTextureEntry] = [:]
    public var budgetBytes = 512 << 20
    /// The frame target's height, for the distance rule.
    var viewHeight = 1080
    var staging: [(frame: UInt64, buffers: [any MTLBuffer])] = []
    /// Staging buffers the GPU has finished with, kept resident for the next upload.
    var freeStaging: [any MTLBuffer] = []
    /// Upload targets and replaced views, held until the frame that may use them finishes: a
    /// Metal 4 command buffer keeps no texture alive.
    var inFlight: [(frame: UInt64, textures: [any MTLTexture])] = []
    public internal(set) var stats = TextureStreamingStats()

    init(device: any MTLDevice) {
        pool = SparseTilePool(device: device, pageSize: TextureStreamingLoadSettings().pageSize)
    }

    /// New large textures stream while this is on. Off raises every streamed texture to
    /// its full size.
    public var enabled: Bool {
        get { mailbox.loadSettings.enabled }
        set { mailbox.loadSettings.enabled = newValue }
    }
}

extension Renderer {
    /// The texture a draw binds for `texture`: itself, or the view of a streamed one.
    func streamedBinding(_ texture: any MTLTexture) -> MTLResourceID {
        guard
            !textureStreaming.entries.isEmpty,
            let entry = textureStreaming.entries[ObjectIdentifier(texture)]
        else { return texture.gpuResourceID }
        return entry.binding(for: texture, frame: frameIndex).gpuResourceID
    }

    /// Runs once per frame after `beginCommandBuffer`, before any pass.
    func encodeTextureStreaming(target: MTL4RenderPassDescriptor) {
        if let height = target.colorAttachments[0].texture?.height {
            textureStreaming.viewHeight = height
        }
        releaseFinishedStaging()
        releaseFinishedTextures()
        unmapLoweredLevels()
        if frameIndex % Self.textureStreamingInterval == 0 {
            releaseUnboundViews()
        }
        dropDeadEntries()
        var uploads: [StreamedTextureUpload] = []
        for seed in textureStreaming.mailbox.drainSeeds() {
            if let upload = admit(seed) {
                uploads.append(upload)
            }
        }
        for delivery in textureStreaming.mailbox.drainDeliveries() {
            if let upload = raise(delivery.texture, with: delivery.levels) {
                uploads.append(upload)
            }
        }
        if frameIndex % Self.textureStreamingInterval == 0 {
            updateStreamedLevels()
        }
        encodeStreamingUploads(uploads)
        refreshTextureStreamingStats()
    }

    private func admit(_ seed: StreamedTextureSeed) -> StreamedTextureUpload? {
        let entry = StreamedTextureEntry(
            texture: seed.texture, source: seed.source, layout: seed.layout
        )
        let start = max(seed.levels.firstLevel, 0)
        guard mapLevels(start ..< seed.layout.mipCount, of: entry, texture: seed.texture) else {
            return nil
        }
        entry.residentLevel = start
        textureStreaming.entries[ObjectIdentifier(seed.texture)] = entry
        return StreamedTextureUpload(
            texture: seed.texture, levels: seed.levels, copyLevels: seed.levels.levels
        )
    }

    private func raise(_ texture: any MTLTexture, with levels: TextureLevelBytes)
        -> StreamedTextureUpload?
    {
        guard let entry = textureStreaming.entries[ObjectIdentifier(texture)] else { return nil }
        entry.requestedLevel = nil
        let wanted = min(levels.firstLevel, entry.residentLevel) ..< entry.residentLevel
        guard
            !wanted.isEmpty, entry.unmapAfterFrame == nil,
            mapLevels(wanted, of: entry, texture: texture)
        else { return nil }
        entry.residentLevel = wanted.lowerBound
        dropView(of: entry)
        textureStreaming.stats.levelsLoaded += wanted.count
        return StreamedTextureUpload(texture: texture, levels: levels, copyLevels: wanted)
    }

    /// Lowers `entry` to `level`. The view changes now; the tiles unmap once the frames
    /// that still use the old view finish.
    func lower(_ entry: StreamedTextureEntry, to level: Int) {
        let target = min(level, entry.layout.floorLevel)
        guard target > entry.residentLevel, entry.unmapAfterFrame == nil else { return }
        entry.unmapLevels = entry.residentLevel ..< target
        entry.unmapAfterFrame = UInt64(frameIndex)
        entry.residentLevel = target
        dropView(of: entry)
        textureStreaming.stats.levelsDropped += entry.unmapLevels.count
    }

    /// The next draw makes a view of the new levels. Frames in flight may still read this one.
    private func dropView(of entry: StreamedTextureEntry) {
        guard let view = entry.view else { return }
        textureStreaming.inFlight.append((UInt64(frameIndex), [view]))
        entry.view = nil
    }

    private func releaseFinishedTextures() {
        let drained = endFrameEvent.signaledValue
        textureStreaming.inFlight.removeAll { $0.frame <= drained }
    }

    /// Keeps the upload targets alive and resident for this frame. The scene that will own them
    /// may come later or never.
    private func holdUploadTargets(_ uploads: [StreamedTextureUpload]) {
        let targets = uploads.map(\.texture)
        textureStreaming.inFlight.append((UInt64(frameIndex), targets))
        let added = targets.filter { !residencySet.containsAllocation($0) }
        guard !added.isEmpty else { return }
        residencySet.addAllocations(added)
        residencySet.commit()
        retired.append(RetiredAllocations(lastFrameIndex: UInt64(frameIndex), allocations: added))
    }

    /// Maps tiles for `levels`; the tail counts as one level. False when the pool is out
    /// of memory, with nothing mapped. Levels the texture can drop take movable tiles; the
    /// floor levels and the tail take pinned ones.
    private func mapLevels(
        _ levels: Range<Int>, of entry: StreamedTextureEntry, texture: any MTLTexture
    ) -> Bool {
        let layout = entry.layout
        var tiled: [Int] = []
        for level in levels where level < layout.firstLevelInTail && entry.tiles[level] == nil {
            tiled.append(level)
        }
        let needsTail = levels.upperBound > layout.firstLevelInTail
            && entry.tiles[layout.firstLevelInTail] == nil && layout.tailTiles > 0
        guard let (pinned, movable) = allocateTiles(for: tiled, tail: needsTail, of: layout)
        else { return false }
        var remaining = (pinned: pinned[...], movable: movable[...])
        var operations: [(heap: Int, operation: MTL4UpdateSparseTextureMappingOperation)] = []
        for level in tiled {
            let grid = layout.tileGrid(level: level)
            let count = grid.x * grid.y
            let levelTiles: [SparseTile]
            if level < layout.floorLevel {
                levelTiles = Array(remaining.movable.prefix(count))
                remaining.movable = remaining.movable.dropFirst(count)
            } else {
                levelTiles = Array(remaining.pinned.prefix(count))
                remaining.pinned = remaining.pinned.dropFirst(count)
            }
            entry.tiles[level] = levelTiles
            for (offset, tile) in levelTiles.enumerated() {
                let region = MTLRegionMake2D(offset % grid.x, offset / grid.x, 1, 1)
                operations.append((tile.heap, .init(
                    mode: .map, textureRegion: region, textureLevel: level,
                    textureSlice: 0, heapOffset: tile.index
                )))
            }
        }
        if needsTail {
            let tailTiles = Array(remaining.pinned.prefix(layout.tailTiles))
            entry.tiles[layout.firstLevelInTail] = tailTiles
            for (offset, tile) in tailTiles.enumerated() {
                operations.append((tile.heap, .init(
                    mode: .map, textureRegion: MTLRegionMake2D(offset, 0, 1, 1),
                    textureLevel: layout.firstLevelInTail, textureSlice: 0,
                    heapOffset: tile.index
                )))
            }
        }
        for (heapID, group) in Dictionary(grouping: operations, by: \.heap) {
            commandQueue.updateMappings(
                texture: texture, heap: textureStreaming.pool.heap(heapID),
                operations: group.map(\.operation)
            )
        }
        return true
    }

    /// The tiles for `tiled` and the tail: movable for the levels the texture can drop,
    /// pinned for the floor levels and the tail. Nil when the pool is out of memory.
    private func allocateTiles(
        for tiled: [Int], tail: Bool, of layout: SparseTextureLayout
    ) -> (pinned: [SparseTile], movable: [SparseTile])? {
        var counts = (pinned: tail ? layout.tailTiles : 0, movable: 0)
        for level in tiled {
            if level < layout.floorLevel {
                counts.movable += layout.tiles(level: level)
            } else {
                counts.pinned += layout.tiles(level: level)
            }
        }
        let pool = textureStreaming.pool
        let addHeap: (any MTLHeap) -> Void = { heap in
            self.residencySet.addAllocation(heap)
            self.residencySet.commit()
        }
        guard let pinned = pool.allocate(counts.pinned, kind: .pinned, added: addHeap) else {
            return nil
        }
        guard let movable = pool.allocate(counts.movable, kind: .movable, added: addHeap) else {
            retireAllocations(pool.free(pinned))
            return nil
        }
        return (pinned, movable)
    }

    private func unmapLoweredLevels() {
        let drained = endFrameEvent.signaledValue
        for entry in textureStreaming.entries.values {
            guard let frame = entry.unmapAfterFrame, frame <= drained else { continue }
            entry.unmapAfterFrame = nil
            let levels = entry.unmapLevels.filter { $0 < entry.layout.firstLevelInTail }
            if let texture = entry.texture {
                let operations = levels.map { level in
                    let grid = entry.layout.tileGrid(level: level)
                    return MTL4UpdateSparseTextureMappingOperation(
                        mode: .unmap, textureRegion: MTLRegionMake2D(0, 0, grid.x, grid.y),
                        textureLevel: level, textureSlice: 0, heapOffset: 0
                    )
                }
                if !operations.isEmpty {
                    commandQueue.updateMappings(texture: texture, heap: nil, operations: operations)
                }
            }
            freeTiles(levels.flatMap { entry.tiles.removeValue(forKey: $0) ?? [] })
        }
    }

    /// Drops the views whose last frame the GPU finished. Runs before this frame binds
    /// any, so no work in flight reads them. A texture only its view held then dies,
    /// and `dropDeadEntries` frees its tiles.
    private func releaseUnboundViews() {
        let drained = Int(endFrameEvent.signaledValue)
        for entry in textureStreaming.entries.values
            where entry.view != nil && entry.lastBoundFrame <= drained
        {
            entry.view = nil
        }
    }

    /// A texture nobody holds can no longer be sampled, so its tiles return to the pool.
    private func dropDeadEntries() {
        var dead: [ObjectIdentifier] = []
        for (key, entry) in textureStreaming.entries where entry.texture == nil {
            dead.append(key)
        }
        for key in dead {
            guard let entry = textureStreaming.entries.removeValue(forKey: key) else { continue }
            freeTiles(entry.tiles.values.flatMap(\.self))
        }
    }

    private func freeTiles(_ tiles: [SparseTile]) {
        guard !tiles.isEmpty else { return }
        let emptied = textureStreaming.pool.free(tiles)
        retireAllocations(emptied)
    }

    /// The smallest staging buffer, and the most free staging memory kept for reuse.
    static let minimumStagingBytes = 64 << 10
    static let stagingPoolBytes = 64 << 20

    private func encodeStreamingUploads(_ uploads: [StreamedTextureUpload]) {
        guard !uploads.isEmpty, let encoder = commandBuffer.makeComputeCommandEncoder() else {
            return
        }
        encoder.label = "Texture Streaming"
        holdUploadTargets(uploads)
        encoder.barrier(
            afterQueueStages: .resourceState, beforeStages: .blit, visibilityOptions: .device
        )
        var buffers: [any MTLBuffer] = []
        var created: [any MTLBuffer] = []
        for upload in uploads {
            guard let staged = stagingBuffer(upload.levels) else { continue }
            buffers.append(staged.buffer)
            if staged.isNew {
                created.append(staged.buffer)
            }
            copy(upload, from: staged.buffer, encoder: encoder)
        }
        encoder.barrier(
            afterStages: .blit, beforeQueueStages: [.vertex, .fragment, .dispatch],
            visibilityOptions: .device
        )
        encoder.endEncoding()
        if !created.isEmpty {
            residencySet.addAllocations(created)
            residencySet.commit()
        }
        textureStreaming.staging.append((UInt64(frameIndex), buffers))
    }

    /// The smallest free staging buffer that fits, or a new one sized to a power of two
    /// so later uploads can reuse it. Only a new buffer changes the residency set.
    private func stagingBuffer(_ levels: TextureLevelBytes)
        -> (buffer: any MTLBuffer, isNew: Bool)?
    {
        unsafe levels.ready.bytes.withUnsafeBytes { bytes -> (
            buffer: any MTLBuffer,
            isNew: Bool
        )? in
            guard let source = bytes.baseAddress else { return nil }
            let fitting = textureStreaming.freeStaging.indices
                .filter { textureStreaming.freeStaging[$0].length >= bytes.count }
                .min {
                    textureStreaming.freeStaging[$0].length < textureStreaming.freeStaging[$1]
                        .length
                }
            if let fitting {
                let buffer = textureStreaming.freeStaging.remove(at: fitting)
                unsafe buffer.contents().copyMemory(from: source, byteCount: bytes.count)
                return (buffer, false)
            }
            let length = max(Self.minimumStagingBytes, Self.powerOfTwo(atLeast: bytes.count))
            guard let buffer = device.makeBuffer(length: length, options: .storageModeShared) else {
                return nil
            }
            unsafe buffer.contents().copyMemory(from: source, byteCount: bytes.count)
            return (buffer, true)
        }
    }

    private static func powerOfTwo(atLeast count: Int) -> Int {
        count <= 1 ? 1 : 1 << (Int.bitWidth - (count - 1).leadingZeroBitCount)
    }

    private func copy(
        _ upload: StreamedTextureUpload, from buffer: any MTLBuffer,
        encoder: any MTL4ComputeCommandEncoder
    ) {
        let ready = upload.levels.ready
        for level in upload.copyLevels where upload.levels.levels.contains(level) {
            let local = level - upload.levels.firstLevel
            let range = ready.levelRange(local)
            encoder.copy(
                sourceBuffer: buffer, sourceOffset: range.lowerBound,
                sourceBytesPerRow: ready.bytesPerRow(level: local),
                sourceBytesPerImage: range.count,
                sourceSize: MTLSize(
                    width: ready.width(level: local), height: ready.height(level: local), depth: 1
                ),
                destinationTexture: upload.texture, destinationSlice: 0,
                destinationLevel: level, destinationOrigin: MTLOrigin()
            )
        }
    }

    private func releaseFinishedStaging() {
        let drained = endFrameEvent.signaledValue
        let finished = textureStreaming.staging.filter { $0.frame <= drained }
        guard !finished.isEmpty else { return }
        textureStreaming.staging.removeAll { $0.frame <= drained }
        var pool = textureStreaming.freeStaging + finished.flatMap(\.buffers)
        pool.sort { $0.length < $1.length }
        var pooledBytes = pool.reduce(0) { $0 + $1.length }
        var dropped = false
        while pooledBytes > Self.stagingPoolBytes, let largest = pool.popLast() {
            pooledBytes -= largest.length
            residencySet.removeAllocation(largest)
            dropped = true
        }
        textureStreaming.freeStaging = pool
        if dropped {
            residencySet.commit()
        }
    }

    private func refreshTextureStreamingStats() {
        var stats = textureStreaming.stats
        stats.streamedTextures = textureStreaming.entries.count
        stats.reservedBytes = textureStreaming.pool.reservedBytes
        stats.usedBytes = textureStreaming.pool.usedTiles * textureStreaming.pool.tileBytes
        stats.budgetBytes = textureStreaming.budgetBytes
        var pending = 0
        for entry in textureStreaming.entries.values where entry.requestedLevel != nil {
            pending += 1
        }
        stats.pendingReads = pending
        textureStreaming.stats = stats
    }
}
