// Textures one library loaded away from the main thread, on their way to another. Nothing
// writes into them after their upload, so they may cross threads.

@preconcurrency @unsafe import Metal

nonisolated public struct PreparedTextures: Sendable {
    let cache: [TextureLibrary.CacheKey: any MTLTexture]
    let volumePaths: Set<String>
}
